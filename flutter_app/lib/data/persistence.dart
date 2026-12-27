/// 本地存储：单 JSON 文档 + 原子写 + 三代轮转。
///
/// 见 docs/adr/0001-storage-format.md。核心不变量：
/// - 存储格式 == 备份 v4 格式（迁移即复制文件，导出即同一份字节）；
/// - 写入先落临时文件再 rename，避免半截文件；
/// - 读取按 主 → .bak → .bak.1 回退，三代都坏时返回 null（由首启向导处理，
///   绝不当成「空数据」静默覆盖）。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'ledger.dart';
import 'models.dart';
import 'profiles.dart';
import 'records.dart';

/// 内存中的完整数据文档（与备份 v4 同构）。
class StoreDocument {
  const StoreDocument({
    required this.records,
    required this.entries,
    required this.customCategories,
    required this.workProfiles,
    required this.budgetTargets,
    this.exportedAt,
  });

  final List<WorkDayRecord> records;
  final List<LedgerEntry> entries;
  final List<CustomLedgerCategory> customCategories;
  final List<WorkProfile> workProfiles;
  final BudgetTargets budgetTargets;
  final String? exportedAt;

  StoreDocument copyWith({
    List<WorkDayRecord>? records,
    List<LedgerEntry>? entries,
    List<CustomLedgerCategory>? customCategories,
    List<WorkProfile>? workProfiles,
    BudgetTargets? budgetTargets,
    String? exportedAt,
  }) {
    return StoreDocument(
      records: records ?? this.records,
      entries: entries ?? this.entries,
      customCategories: customCategories ?? this.customCategories,
      workProfiles: workProfiles ?? this.workProfiles,
      budgetTargets: budgetTargets ?? this.budgetTargets,
      exportedAt: exportedAt ?? this.exportedAt,
    );
  }

  Map<String, Object?> toJson() => BackupFile(
    exportedAt: exportedAt ?? DateTime.now().toUtc().toIso8601String(),
    records: records,
    entries: entries,
    customCategories: customCategories,
    workProfiles: workProfiles,
    budgetTargets: budgetTargets,
  ).toJson();

  static StoreDocument fromParsed(ParsedBackupData data, {String? exportedAt}) {
    return StoreDocument(
      records: data.records,
      entries: data.entries,
      customCategories: data.customCategories,
      workProfiles: data.workProfiles,
      budgetTargets: data.budgetTargets,
      exportedAt: exportedAt,
    );
  }
}

/// 读取结果：区分「文件不存在」与「文件存在但全坏」。
enum LoadStatus { ok, missing, corrupted }

// ---- 路径约定：同步与后台 isolate 共用同一套拼装规则 ----

String _mainPathOf(String directory) => '$directory/my-hours.json';
String _bakPathOf(String directory) => '$directory/my-hours.json.bak';
String _bak1PathOf(String directory) => '$directory/my-hours.json.bak.1';
String _tmpPathOf(String directory) => '$directory/my-hours.json.tmp';

Map<String, Object?>? _readJsonMapOf(File file) {
  try {
    final raw = file.readAsStringSync();
    if (raw.trim().isEmpty) return null;
    final decoded = jsonDecode(raw);
    return decoded is Map<String, Object?> ? decoded : null;
  } on Object {
    return null;
  }
}

/// 后台 isolate 的写入请求：只带纯数据，不带任何闭包或句柄。
class _SaveRequest {
  const _SaveRequest({
    required this.directoryPath,
    required this.document,
    required this.loadSource,
    required this.lastFingerprint,
    required this.epoch,
  });

  final String directoryPath;
  final StoreDocument document;
  final String? loadSource;
  final String? lastFingerprint;

  /// 入队时主 isolate 的写入代次。同步覆盖写入会递增它；在途 isolate
  /// 落盘前发现磁盘上的代次已变化，就说明自己已被取代。
  final int epoch;
}

/// 同步与异步写入共享的代次标记文件名。
String _epochMarkerPathOf(String directoryPath) =>
    '$directoryPath${Platform.pathSeparator}my-hours.epoch';

int? _readEpochMarker(String directoryPath) {
  try {
    final file = File(_epochMarkerPathOf(directoryPath));
    if (!file.existsSync()) return null;
    return int.tryParse(file.readAsStringSync().trim());
  } on Object {
    return null;
  }
}

/// 在独立 isolate 中执行写入。闭包只捕获 [request]，不捕获调用方的 Completer
/// 等不可发送对象。
Future<_SaveOutcome> _saveInIsolate(_SaveRequest request) =>
    Isolate.run(() => _performSave(request));

class _SaveOutcome {
  const _SaveOutcome({
    required this.ok,
    this.loadSource,
    this.fingerprint,
    this.superseded = false,
  });

  final bool ok;
  final String? loadSource;
  final String? fingerprint;

  /// 排队/执行期间已有更新的同步写入落盘，本次写入主动放弃。
  final bool superseded;
}

/// 在后台 isolate 里完成「编码 + 落盘 + 轮转」整套原子写入。
///
/// 失败语义与同步 [LocalStore.save] 完全一致：隔离态拒绝写入、main 不可信时不轮转、
/// rename 失败绝不截断式覆盖。
_SaveOutcome _performSave(_SaveRequest request) {
  final mainPath = _mainPathOf(request.directoryPath);
  final bakPath = _bakPathOf(request.directoryPath);
  final bak1Path = _bak1PathOf(request.directoryPath);
  final tmpPath = _tmpPathOf(request.directoryPath);
  bool superseded() =>
      (_readEpochMarker(request.directoryPath) ?? 0) != request.epoch;
  try {
    if (superseded()) {
      return const _SaveOutcome(ok: true, superseded: true);
    }
    Directory(request.directoryPath).createSync(recursive: true);
    final outgoing = request.document.toJson();
    final fingerprint = LocalStore._contentFingerprint(outgoing);
    final unchanged =
        request.loadSource == 'main' &&
        fingerprint != null &&
        (fingerprint == request.lastFingerprint ||
            (request.lastFingerprint == null &&
                fingerprint ==
                    LocalStore._contentFingerprint(
                      _readJsonMapOf(File(mainPath)),
                    )));
    if (unchanged) {
      return _SaveOutcome(
        ok: true,
        loadSource: request.loadSource,
        fingerprint: request.lastFingerprint,
      );
    }

    final text = const JsonEncoder.withIndent(null).convert(outgoing);
    final tmp = File(tmpPath);
    tmp.writeAsStringSync(text, flush: true);

    final main = File(mainPath);
    final bak = File(bakPath);
    final mainTrusted =
        request.loadSource == 'main' || request.loadSource == null;
    if (main.existsSync() && mainTrusted) {
      if (bak.existsSync()) {
        try {
          bak.copySync(bak1Path);
        } on FileSystemException {
          // 旧备份轮转失败不阻断主写入
        }
      }
      try {
        main.copySync(bakPath);
      } on FileSystemException {
        // 备份失败不阻断主写入
      }
    }

    // 改名前一瞬再确认一次代次：编码/轮转期间若发生了同步覆盖写入，
    // 放弃这次改名，避免把旧文档写回主文件。
    if (superseded()) {
      return const _SaveOutcome(ok: true, superseded: true);
    }
    try {
      // tmp 与主文件同目录，直接原子替换，避免先删后改名留下空档。
      tmp.renameSync(mainPath);
    } on FileSystemException {
      return const _SaveOutcome(ok: false);
    }
    return _SaveOutcome(ok: true, loadSource: 'main', fingerprint: fingerprint);
  } on Object {
    return const _SaveOutcome(ok: false);
  }
}

class LoadResult {
  const LoadResult(
    this.status,
    this.document, {
    this.source,
    this.droppedItems = 0,
  });

  final LoadStatus status;
  final StoreDocument? document;

  /// 命中的文件：`main` / `bak` / `bak1`。
  final String? source;

  /// 本地存档中被逐条跳过的不合法记录数量；备份导入仍走严格校验。
  final int droppedItems;
}

class _ParsedStore {
  const _ParsedStore(this.document, this.droppedItems);

  final StoreDocument document;
  final int droppedItems;
}

/// 本机自动快照。每天最多保留一份，供「数据与备份」手动恢复。
class LocalSnapshot {
  const LocalSnapshot({
    required this.file,
    required this.takenAt,
    required this.bytes,
  });

  final File file;
  final DateTime takenAt;
  final int bytes;
}

/// 启动是否为「主文件不可读、从备份回退」。
///
/// 回退本身正确，但必须让用户知道最近一次改动可能不在。
bool recoveredFromBackup(LoadResult result) =>
    result.status == LoadStatus.ok &&
    result.source != null &&
    result.source != 'main';

/// 文件系统存储。`directory` 由 `path_provider` 提供（应用私有目录）。
class LocalStore {
  LocalStore(this.directory)
    : _writeEpoch = _readEpochMarker(directory.path) ?? 0;

  final Directory directory;

  /// 写入代次：同步覆盖写入（导入 / 清空）会递增并写入标记文件，
  /// 让仍在途的异步 isolate 写入在改名之前发现已被取代。
  int _writeEpoch;

  void _publishEpoch() {
    try {
      Directory(directory.path).createSync(recursive: true);
      File(
        _epochMarkerPathOf(directory.path),
      ).writeAsStringSync('$_writeEpoch', flush: true);
    } on Object {
      // 标记写不出时退化为旧行为：不阻断本次保存。
    }
  }

  String get _mainPath => _mainPathOf(directory.path);
  String get _bakPath => _bakPathOf(directory.path);
  String get _bak1Path => _bak1PathOf(directory.path);
  String get _tmpPath => _tmpPathOf(directory.path);

  File get mainFile => File(_mainPath);
  File get backupFile => File(_bakPath);
  File get oldBackupFile => File(_bak1Path);

  String get _snapshotsPath => '${directory.path}/snapshots';

  /// 本次会话 load() 命中的文件（`main` / `bak` / `bak1`）。
  ///
  /// 用它判断主文件是否可信：从后备回退说明 main 已损坏，
  /// 此时保存绝不能把坏 main 轮转成 .bak——那会把唯一的好备份挤掉。
  ///
  /// 三代全坏时置为 [quarantine]：现场必须原样保留，任何写入都拒绝，
  /// 否则第一次保存就会把同一份坏字节刷进 `.bak` / `.bak.1`，
  /// 「原文件没有被删除」这句承诺在用户下一次点保存时就失效。
  static const String quarantine = 'quarantine';

  String? _loadSource;
  String? get loadSource => _loadSource;

  /// 上一次成功写入的内容指纹。正常保存路径只对传入文档编码一次，
  /// 不再为了判断「内容没变」反复读取主文件。
  String? _lastSavedFingerprint;

  /// 存档处于隔离态：主文件与两代备份都不可读，禁止写入。
  bool get isQuarantined => _loadSource == quarantine;

  static String _dayStamp(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${date.year}${two(date.month)}${two(date.day)}';
  }

  List<File> _autoSnapshotFiles() {
    final folder = Directory(_snapshotsPath);
    final files = <File>[];
    final List<FileSystemEntity> entities;
    try {
      entities = folder.listSync();
    } on FileSystemException {
      return files;
    }
    for (final entity in entities) {
      if (entity is! File) continue;
      final name = entity.path.split(Platform.pathSeparator).last;
      if (!name.startsWith('auto-') ||
          !name.endsWith('.json') ||
          name.length != 18) {
        continue;
      }
      files.add(entity);
    }
    return files;
  }

  /// 每天首次打开或保存时留一份可手动恢复的本机快照。
  ///
  /// 空数据不生成快照；快照不参与启动回退，只能在备份页显式恢复。
  String? createDailySnapshot({DateTime? now, int keep = 7}) {
    if (isQuarantined) return null;
    final folder = Directory(_snapshotsPath);
    try {
      folder.createSync(recursive: true);
    } on FileSystemException {
      // 快照目录不可写时，已经成功保存的主文档仍然有效。
      return null;
    }
    final target = File(
      '${folder.path}/auto-${_dayStamp(now ?? DateTime.now())}.json',
    );
    // 今天的快照已经存在时直接返回：不要为了判断而先解析整个主文档。
    if (target.existsSync()) return target.path;

    final main = File(_mainPath);
    if (!main.existsSync()) return null;
    final parsed = _tryParseDetailed(main);
    if (parsed == null) return null;
    final document = parsed.document;
    if (document.records.isEmpty &&
        document.entries.isEmpty &&
        document.customCategories.isEmpty) {
      return null;
    }

    final tmp = File('${target.path}.tmp');
    try {
      if (tmp.existsSync()) tmp.deleteSync();
      main.copySync(tmp.path);
      try {
        // Android/Linux 上 rename 覆盖是同一文件系统内的原子替换。
        tmp.renameSync(target.path);
      } on FileSystemException {
        // Windows 测试环境不允许 rename 覆盖既有文件，退化为删除后替换。
        if (target.existsSync()) target.deleteSync();
        tmp.renameSync(target.path);
      }
    } on FileSystemException {
      return null;
    }
    _pruneAutoSnapshots(keep);
    return target.path;
  }

  /// 按文件名日期倒序，保留最近 [keep] 天。
  void _pruneAutoSnapshots(int keep) {
    final files = _autoSnapshotFiles()
      ..sort((a, b) => b.path.compareTo(a.path));
    for (var index = keep; index < files.length; index++) {
      try {
        files[index].deleteSync();
      } on FileSystemException {
        // 单个旧快照清理失败不阻断新快照
      }
    }
  }

  /// 供备份页读取：最新快照在前。
  List<LocalSnapshot> listAutoSnapshots() {
    final result = <LocalSnapshot>[];
    for (final file in _autoSnapshotFiles()) {
      try {
        final stat = file.statSync();
        if (stat.size <= 0) continue;
        final name = file.path.split(Platform.pathSeparator).last;
        final stamp = name.substring(5, name.length - 5);
        final year = int.tryParse(stamp.substring(0, 4));
        final month = int.tryParse(stamp.substring(4, 6));
        final day = int.tryParse(stamp.substring(6, 8));
        final takenAt = year != null && month != null && day != null
            ? DateTime(
                year,
                month,
                day,
                stat.modified.hour,
                stat.modified.minute,
                stat.modified.second,
              )
            : stat.modified;
        result.add(
          LocalSnapshot(file: file, takenAt: takenAt, bytes: stat.size),
        );
      } on FileSystemException {
        // 已被其他操作删除的快照忽略
      }
    }
    result.sort((a, b) => b.takenAt.compareTo(a.takenAt));
    return result;
  }

  /// 读取：主 → bak → bak1。
  LoadResult load() {
    _lastSavedFingerprint = null;
    final candidates = <String, String>{
      'main': _mainPath,
      'bak': _bakPath,
      'bak1': _bak1Path,
    };
    var anyExists = false;
    for (final entry in candidates.entries) {
      final file = File(entry.value);
      if (!file.existsSync()) continue;
      anyExists = true;
      final parsed = _tryParseDetailed(file);
      if (parsed != null) {
        _loadSource = entry.key;
        return LoadResult(
          LoadStatus.ok,
          parsed.document,
          source: entry.key,
          droppedItems: parsed.droppedItems,
        );
      }
    }
    _loadSource = anyExists ? quarantine : null;
    return LoadResult(
      anyExists ? LoadStatus.corrupted : LoadStatus.missing,
      null,
    );
  }

  _ParsedStore? _tryParseDetailed(File file) {
    try {
      final raw = file.readAsStringSync();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if (decoded['app'] != 'my-hours') return null;
      final version = decoded['version'];
      if (version is! num || version.toInt() != 4) return null;

      var dropped = 0;
      final records = <WorkDayRecord>[];
      final recordsRaw = decoded['records'];
      if (recordsRaw is List) {
        for (final item in recordsRaw) {
          final record = _recordFromJson(item);
          if (record == null) {
            dropped++;
            continue;
          }
          records.add(record);
        }
      } else {
        dropped++;
      }

      final entries = <LedgerEntry>[];
      final entriesRaw = decoded['entries'];
      if (entriesRaw is List) {
        for (final item in entriesRaw) {
          final entry = _entryFromJson(item);
          if (entry == null) {
            dropped++;
            continue;
          }
          entries.add(entry);
        }
      } else {
        dropped++;
      }

      final categories = <CustomLedgerCategory>[];
      final categoriesRaw = decoded['customCategories'];
      if (categoriesRaw is List) {
        for (final item in categoriesRaw) {
          final category = _categoryFromJson(item);
          if (category == null) {
            dropped++;
            continue;
          }
          categories.add(category);
        }
      }

      final profiles = <WorkProfile>[];
      final profilesRaw = decoded['workProfiles'];
      if (profilesRaw is List) {
        for (final item in profilesRaw) {
          final profile = _profileFromJson(item);
          if (profile == null) {
            dropped++;
            continue;
          }
          profiles.add(profile);
        }
      }

      return _ParsedStore(
        StoreDocument(
          records: dedupeRecords(records),
          entries: dedupeLedgerEntries(entries),
          customCategories: dedupeLedgerCategories(categories),
          workProfiles: ensureDefaultWorkProfile(dedupeWorkProfiles(profiles)),
          budgetTargets: _budgetFromJson(decoded['budgetTargets']),
          exportedAt: decoded['exportedAt'] is String
              ? decoded['exportedAt'] as String
              : null,
        ),
        dropped,
      );
    } on Object {
      return null;
    }
  }

  /// 原子写入：tmp → 轮转 → rename。
  ///
  /// 三条失败路径都刻意保留现场：
  /// - 隔离态（三代全坏）直接拒绝，不写、不轮转；
  /// - 主文件不可信（从 `.bak` 回退）时不轮转；
  /// - rename 失败不做截断式覆盖，宁可失败也不留半截主文件。
  /// 规范化内容（剔除每次都会变的时间戳）用于「数据是否真的变了」判断。
  ///
  /// 不剔除的话每次保存的字节都不同，三代备份会退化成「最近三次保存」：
  /// 误删一个月后随手点两次保存，三代全是删后状态。
  static String? _contentFingerprint(Map<String, Object?>? json) {
    if (json == null) return null;
    final copy = Map<String, Object?>.of(json)..remove('exportedAt');
    return jsonEncode(copy);
  }

  Map<String, Object?>? _readJsonMap(File file) {
    return _readJsonMapOf(file);
  }

  /// 串行写队列：连续写入按入队顺序依次落到磁盘，绝不交叉。
  Future<void> _writeQueue = Future<void>.value();

  /// 异步原子写入：JSON 编码 + 落盘 + 轮转整体放到后台 isolate，
  /// UI 线程只负责入队与接收结果，避免连续点按掉帧。
  Future<bool> saveAsync(
    StoreDocument document, {
    bool overrideQuarantine = false,
  }) {
    if (isQuarantined && !overrideQuarantine) return Future<bool>.value(false);
    // 同目录可能有另一个实例写过同步覆盖（如测试里的双实例）：入队前
    // 对齐磁盘上最新的代次，避免把自己误判成被取代。
    final markerEpoch = _readEpochMarker(directory.path) ?? 0;
    if (markerEpoch > _writeEpoch) _writeEpoch = markerEpoch;
    final epoch = _writeEpoch;
    final write = _writeQueue.then<bool>((_) async {
      if (isQuarantined && !overrideQuarantine) return false;
      try {
        // 请求在真正执行时才快照可信状态，避免排队期间的陈旧判断。
        final request = _SaveRequest(
          directoryPath: directory.path,
          document: document,
          loadSource: _loadSource,
          lastFingerprint: _lastSavedFingerprint,
          epoch: epoch,
        );
        final outcome = await _saveInIsolate(request);
        if (outcome.ok) {
          if (!outcome.superseded) {
            _loadSource = outcome.loadSource;
            _lastSavedFingerprint = outcome.fingerprint;
          }
          return true;
        }
      } on Object {
        // isolate 启动或通信异常由当前请求承担，不能让当前等待者卡住或吞掉下一笔。
      }
      _lastSavedFingerprint = null;
      return false;
    });
    _writeQueue = write.then<void>((_) {});
    return write;
  }

  bool save(StoreDocument document, {bool overrideQuarantine = false}) {
    // 三代全坏：任何写入都会把同一份坏字节刷进 .bak / .bak.1，
    // 把最后的取证副本也毁掉。
    // 唯一例外是「导入一份校验通过的备份」——那是恢复通道，写的是全新内容。
    if (isQuarantined && !overrideQuarantine) return false;
    // 同步覆盖写入（导入 / 清空）：先递增代次并落标记，任何仍在途的
    // 异步写入都会在改名落盘前发现被取代而放弃。
    _writeEpoch += 1;
    _publishEpoch();
    try {
      directory.createSync(recursive: true);
      final outgoing = document.toJson();

      // 内容与磁盘上完全一致时不做任何事：既省一次 IO，也不白烧一代备份。
      // 只对「从 main 读到的会话」生效——从 .bak 回退时即使内容相同，
      // 也要写一次把损坏的主文件修回来（此路径不轮转）。
      final fingerprint = _contentFingerprint(outgoing);
      final unchanged =
          _loadSource == 'main' &&
          fingerprint != null &&
          (fingerprint == _lastSavedFingerprint ||
              (_lastSavedFingerprint == null &&
                  fingerprint ==
                      _contentFingerprint(_readJsonMap(File(_mainPath)))));
      if (unchanged) return true;

      final text = const JsonEncoder.withIndent(null).convert(outgoing);
      final tmp = File(_tmpPath);
      tmp.writeAsStringSync(text, flush: true);

      final main = File(_mainPath);
      final bak = File(_bakPath);

      // 只有「本次会话从 main 成功读到」或「还没有任何存档」时才轮转。
      // 从 .bak 回退（main 已损坏）时轮转，会把坏 main 复制成 .bak，
      // 好备份被挤到 .bak.1，再写一次就三代全坏。
      final mainTrusted = _loadSource == 'main' || _loadSource == null;
      if (main.existsSync() && mainTrusted) {
        if (bak.existsSync()) {
          try {
            bak.copySync(_bak1Path);
          } on FileSystemException {
            // 旧备份轮转失败不阻断主写入
          }
        }
        try {
          main.copySync(_bakPath);
        } on FileSystemException {
          // 备份失败不阻断主写入
        }
      }

      // 与异步路径一致：改名失败保留原件，不截断或预删主文件。
      tmp.renameSync(_mainPath);
      // 本次写入成功后 main 就是最新可信副本，后续轮转恢复正常。
      _loadSource = 'main';
      _lastSavedFingerprint = fingerprint;
      return true;
    } on Object {
      // 保留隔离/备份回退标记，失败后重试也不得轮转损坏的主文档。
      _lastSavedFingerprint = null;
      return false;
    }
  }

  /// 覆盖全部数据前先留一份现场（导入备份、隔离态恢复都走这里）。
  ///
  /// 每条覆盖都是不可逆操作：几十 KB 换一次「还能翻回上一份」的机会。
  /// 不轮转、不清理，文件名带时间戳，返回实际写出的路径。
  List<String> preserveSnapshot(String stamp) {
    final saved = <String>[];
    for (final pair in {
      'main': _mainPath,
      'bak': _bakPath,
      'bak1': _bak1Path,
    }.entries) {
      final source = File(pair.value);
      if (!source.existsSync()) continue;
      final target = '${directory.path}/my-hours.${pair.key}.$stamp.json';
      try {
        source.copySync(target);
        saved.add(target);
      } on FileSystemException {
        // 单份保留失败不阻断导入流程
      }
    }
    return saved;
  }

  /// 删除全部本地数据（含备份）。
  void clear() {
    for (final path in [
      _mainPath,
      _bakPath,
      _bak1Path,
      _tmpPath,
      _epochMarkerPathOf(directory.path),
    ]) {
      final file = File(path);
      if (file.existsSync()) {
        try {
          file.deleteSync();
        } on FileSystemException {
          // 忽略单个文件删除失败
        }
      }
    }
    // 「清空全部数据」必须连导入/恢复前留下的现场和每日快照一起清掉，
    // 否则用户以为数据已经删除，下一次打开仍能从本机快照恢复出来。
    final folder = Directory(_snapshotsPath);
    if (folder.existsSync()) {
      try {
        folder.deleteSync(recursive: true);
      } on FileSystemException {
        // 快照目录清理失败不阻断主文档清理
      }
    }
    try {
      for (final entity in directory.listSync()) {
        if (entity is! File) continue;
        final name = entity.path.split(Platform.pathSeparator).last;
        if (name.startsWith('my-hours.') && name.endsWith('.json')) {
          entity.deleteSync();
        }
      }
    } on FileSystemException {
      // 现场副本清理失败不阻断主文档清理
    }
    _loadSource = null;
    _lastSavedFingerprint = null;
  }
}

// ---- 解析辅助：严格解析，任何字段不合法即返回 null（由上层判定整份损坏） ----

WorkDayRecord? _recordFromJson(Object? raw) {
  return normalizeRecord(raw);
}

LedgerEntry? _entryFromJson(Object? raw) {
  return normalizeLedgerEntry(raw);
}

CustomLedgerCategory? _categoryFromJson(Object? raw) {
  return normalizeLedgerCategory(raw);
}

WorkProfile? _profileFromJson(Object? raw) {
  return normalizeWorkProfile(raw);
}

BudgetTargets _budgetFromJson(Object? raw) {
  return normalizeBudgetTargets(raw);
}
