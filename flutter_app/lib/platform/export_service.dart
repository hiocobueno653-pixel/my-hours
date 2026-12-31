/// 文件导出 / 导入的平台适配。
///
/// 导出走「写临时文件 + 系统分享」，导入走系统文件选择器。
/// 两者都不依赖存储权限（应用私有目录 + SAF），对齐旧版 `exportService.ts`。
///
/// 平台层保持业务无关：大小上限由调用方传入，失败以 [PickFileException] 的
/// 原因枚举返回，文案与业务含义（备份 JSON、UTF-8 等）由上层决定，
/// 因此本文件不依赖 data / state / ui 任何一层。
///
/// 导入的防护顺序很重要：**先看文件大小，再读字节，最后解码**。
/// 反过来的话，一个 500 MB 的文件在 `utf8.decode` 阶段就已经把内存吃掉了，
/// 后面再检查大小没有任何意义。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// 选中的文本文件：文本 + 真实 UTF-8 字节数。
///
/// 字节数单独带出来，是因为 `String.length` 是 UTF-16 code unit，
/// 中文/emoji 会显著低估实际体积，不能用来做上限判断。
class PickedTextFile {
  const PickedTextFile({required this.text, required this.byteLength});

  final String text;
  final int byteLength;
}

/// 选择文件失败的通用原因。
enum PickFileFailure {
  /// 文件大小超过调用方给定的上限（选中元数据或实际字节数任一超限）。
  tooLarge,

  /// 无法取得文件路径（例如平台未返回 path）或文件不可读。
  unreadable,

  /// 文件字节不是合法的 UTF-8。
  invalidEncoding,
}

/// 选择文本文件失败；调用方按 [failure] 自行映射提示文案。
class FilePickException implements Exception {
  const FilePickException(this.failure);

  final PickFileFailure failure;

  @override
  String toString() => 'FilePickException($failure)';
}

class ExportService {
  ExportService._();

  /// 写入临时目录并返回文件。
  static Future<File> writeText(String content, String fileName) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(content, flush: true);
    return file;
  }

  /// 写入二进制临时文件（成就卡高清 PNG 等）。
  static Future<File> writeBytes(Uint8List bytes, String fileName) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// 分享文件（系统面板）。
  static Future<void> share(File file, {String? subject}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: _mimeOf(file.path))],
        subject: subject,
      ),
    );
  }

  static String _mimeOf(String path) {
    if (path.endsWith('.json')) return 'application/json';
    if (path.endsWith('.csv')) return 'text/csv';
    if (path.endsWith('.png')) return 'image/png';
    return 'application/octet-stream';
  }

  /// 选择文本文件并返回文本 + 真实字节数；用户取消返回 null。
  ///
  /// 超过 [maxBytes] 或不是合法 UTF-8 时抛 [FilePickException]。
  static Future<PickedTextFile?> pickTextFile({
    required int maxBytes,
    List<String> allowedExtensions = const ['json'],
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
      // 不要 withData：它会把整个文件读进内存，大文件在选中的瞬间就崩
      withData: false,
    );
    if (result == null || result.files.isEmpty) return null;
    final picked = result.files.single;

    // 元数据预检：这一步还没读取文件内容
    if (picked.size > maxBytes) {
      throw const FilePickException(PickFileFailure.tooLarge);
    }

    final path = picked.path;
    if (path == null) {
      throw const FilePickException(PickFileFailure.unreadable);
    }
    final Uint8List bytes;
    try {
      bytes = await File(path).readAsBytes();
    } on FileSystemException {
      throw const FilePickException(PickFileFailure.unreadable);
    }
    if (bytes.length > maxBytes) {
      throw const FilePickException(PickFileFailure.tooLarge);
    }

    try {
      // 严格解码：损坏的字节必须报错，不能被替换成 U+FFFD 后继续导入
      return PickedTextFile(text: utf8.decode(bytes), byteLength: bytes.length);
    } on FormatException {
      throw const FilePickException(PickFileFailure.invalidEncoding);
    }
  }

  /// 生成带日期的文件名。
  static String stampedName(String prefix, String ext) {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
    return '$prefix-$stamp.$ext';
  }
}
