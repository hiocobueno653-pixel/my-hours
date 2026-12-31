import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/calendar.dart';
import '../core/settings.dart';
import '../data/records.dart';
import 'app_controller.dart';

/// 正在进行的计时。
///
/// 只记「从什么时候开始」和「此前累计了多久」，当前已用时长由
/// [elapsed] 现算。这样进程被杀、手机重启都不会让计时漂移——恢复时
/// 用 `DateTime.now() - startedAt` 就能对上，不需要每秒写盘。
class ActiveTimer {
  const ActiveTimer({
    required this.date,
    this.workId,
    this.startedAt,
    this.accumulatedMs = 0,
  });

  /// 归属日期（开始计时那天），跨零点不拆。
  final String date;

  /// 关联的工作；null 表示默认工作。
  final String? workId;

  /// 本轮开始时刻；null 表示已暂停。
  final DateTime? startedAt;

  /// 暂停之前累计的毫秒数。
  final int accumulatedMs;

  bool get running => startedAt != null;

  /// 已用时长。
  Duration get elapsed {
    final base = Duration(milliseconds: accumulatedMs);
    final start = startedAt;
    if (start == null) return base;
    final delta = DateTime.now().difference(start);
    // 系统时间被往回调时不倒扣：负数按 0 处理。
    return base + (delta.isNegative ? Duration.zero : delta);
  }

  /// 折合小时，两位小数——与 `WorkDayRecord.hours` 同口径。
  double get hours {
    final value = elapsed.inMilliseconds / 3600000;
    return roundMoney(value);
  }

  ActiveTimer copyWith({
    String? date,
    Object? workId = _sentinel,
    Object? startedAt = _sentinel,
    int? accumulatedMs,
  }) {
    return ActiveTimer(
      date: date ?? this.date,
      workId: workId == _sentinel ? this.workId : workId as String?,
      startedAt: startedAt == _sentinel
          ? this.startedAt
          : startedAt as DateTime?,
      accumulatedMs: accumulatedMs ?? this.accumulatedMs,
    );
  }

  Map<String, Object?> toJson() => {
    'date': date,
    'workId': workId,
    'startedAt': startedAt?.toIso8601String(),
    'accumulatedMs': accumulatedMs,
  };

  static ActiveTimer? fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final date = map['date'];
      if (date is! String || !isValidDateISO(date)) return null;
      final workIdRaw = map['workId'];
      final startedRaw = map['startedAt'];
      final accumulatedRaw = map['accumulatedMs'];
      final accumulated = accumulatedRaw is num
          ? accumulatedRaw.toInt()
          : int.tryParse('$accumulatedRaw') ?? 0;
      return ActiveTimer(
        date: date,
        workId: workIdRaw is String && workIdRaw.isNotEmpty ? workIdRaw : null,
        startedAt: startedRaw is String ? DateTime.tryParse(startedRaw) : null,
        accumulatedMs: accumulated < 0 ? 0 : accumulated,
      );
    } on Object {
      return null;
    }
  }

  bool get isIdle => !running && accumulatedMs == 0;
}

const Object _sentinel = Object();

/// 收工写入意图：跨工时 JSON 与计时快照两个存储位置的幂等凭据。
///
/// 收工前先落盘这份意图，再写入工时；工时确认落盘后才清掉计时快照。
/// - 若写入后、清理前进程被杀：重启时发现当天工时已达到 [targetHours]，
///   判定为已完成，清理残留计时快照，不会重复记工；
/// - 若工时尚未写入：重启时保留原计时快照、丢弃过期意图，用户可再次收工。
class TimerFinishIntent {
  const TimerFinishIntent({
    required this.date,
    required this.baseHours,
    required this.targetHours,
  });

  /// 归属日期。
  final String date;

  /// 收工前的原有小时数（用于诊断与恢复判断）。
  final double baseHours;

  /// 收工后当天应达到的总小时数。
  final double targetHours;

  bool matchesHours(double hours) => (hours - targetHours).abs() <= 0.005;

  String toJsonString() => jsonEncode({
    'date': date,
    'baseHours': baseHours,
    'targetHours': targetHours,
  });

  static TimerFinishIntent? fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final date = map['date'];
      if (date is! String || !isValidDateISO(date)) return null;
      final base = map['baseHours'];
      final target = map['targetHours'];
      final baseHours = base is num
          ? base.toDouble()
          : double.tryParse('$base');
      final targetHours = target is num
          ? target.toDouble()
          : double.tryParse('$target');
      if (baseHours == null ||
          targetHours == null ||
          !baseHours.isFinite ||
          !targetHours.isFinite ||
          baseHours < 0 ||
          targetHours < 0) {
        return null;
      }
      return TimerFinishIntent(
        date: date,
        baseHours: baseHours,
        targetHours: targetHours,
      );
    } on Object {
      return null;
    }
  }
}

/// 计时状态。
///
/// 每次开始 / 暂停 / 停止才落盘，秒级刷新只在内存里算。
/// 所有 SharedPreferences 写入按调用顺序串行执行，避免快速开始/暂停时
/// 旧快照后完成而覆盖新状态。
class TimerController extends Notifier<ActiveTimer?> {
  TimerFinishIntent? _finishIntent;
  Future<void> _writeTail = Future<void>.value();

  TimerFinishIntent? get finishIntent => _finishIntent;

  AppSettings? _settingsOrNull() {
    try {
      return ref.read(settingsProvider);
    } on Object {
      return null;
    }
  }

  Future<void> _enqueueWrite(Future<void> Function() action) {
    final next = _writeTail.then((_) => action()).catchError((Object _) {});
    _writeTail = next;
    return next;
  }

  @override
  ActiveTimer? build() {
    // 单元测试只 override 了 storeProvider，没有 settingsProvider。
    // 计时是可选能力，取不到就当「没在计时」，不要让整页崩掉。
    try {
      final settings = ref.read(settingsProvider);
      final timer = ActiveTimer.fromJson(settings.timerSnapshot);
      final intent = TimerFinishIntent.fromJson(settings.timerFinishSnapshot);
      if (intent == null) return timer;

      var persisted = false;
      try {
        final appState = ref.read(appControllerProvider);
        final record = getRecordByDate(appState.records, intent.date);
        persisted = record != null && intent.matchesHours(record.hours);
      } on Object {
        persisted = false;
      }
      _finishIntent = null;
      if (persisted) {
        // 工时已写入磁盘（甚至可能计时的清理没来得及做）：清掉残留计时快照。
        unawaited(
          _enqueueWrite(() async {
            await settings.setTimerSnapshot(null);
            await settings.setTimerFinishSnapshot(null);
          }),
        );
        return null;
      }
      // 工时未写入：保留计时快照以便用户重新收工，只丢弃过期意图。
      unawaited(_enqueueWrite(() => settings.setTimerFinishSnapshot(null)));
      return timer;
    } on Object {
      return null;
    }
  }

  /// 和 Android 前台服务同步「是否在计时」。
  ///
  /// 开始时传累计时长；原生服务每秒重发通知，保证 Chronometer 与
  /// 流体云/焦点通知读取的短文本都持续走时。
  static const _channel = MethodChannel('com.myhours.app/timer');

  Future<void> _syncNotification(ActiveTimer? timer) async {
    try {
      if (timer == null) {
        await _channel.invokeMethod<void>('stop');
      } else {
        await _channel.invokeMethod<void>('start', {
          'elapsedMs': timer.elapsed.inMilliseconds,
          'label': timer.running ? '正在计时' : '已暂停',
          'running': timer.running,
        });
      }
    } on MissingPluginException {
      // 非 Android 平台（或未注册）时静默跳过。
    } on PlatformException {
      // 通知发不出去不影响计时本身，界面上的读数仍然正确。
    }
  }

  /// App 重启或系统回收服务后重新挂上通知；没有计时则清掉残留服务。
  Future<void> syncNotification() => _syncNotification(state);

  void _persist(ActiveTimer? timer, {bool clearIntent = false}) {
    final settings = _settingsOrNull();
    if (clearIntent) _finishIntent = null;
    state = timer;
    if (settings != null) {
      final raw = timer?.toJsonString();
      unawaited(
        _enqueueWrite(() async {
          await settings.setTimerSnapshot(raw);
          if (clearIntent) await settings.setTimerFinishSnapshot(null);
        }),
      );
    }
    unawaited(_syncNotification(timer));
  }

  /// 开始新计时。已有计时时不会静默覆盖，而是继续原计时。
  void start({required String date, String? workId}) {
    final current = state;
    if (current != null) {
      resume();
      return;
    }
    _persist(
      ActiveTimer(date: date, workId: workId, startedAt: DateTime.now()),
    );
  }

  /// 继续暂停中的计时；保留开始时的归属日期。
  void resume() {
    final current = state;
    if (current == null) return;
    if (current.running) return;
    _persist(current.copyWith(startedAt: DateTime.now()));
  }

  /// 暂停：把当前这轮时长并入累计。
  void pause() {
    final current = state;
    if (current == null || !current.running) return;
    _persist(
      current.copyWith(
        accumulatedMs: current.elapsed.inMilliseconds,
        startedAt: null,
      ),
    );
  }

  /// 状态栏用的短文本：`1:23:45` / `12:34`。
  String get shortText {
    final timer = state;
    if (timer == null) return '';
    final total = timer.elapsed.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  /// 收工前登记意图，确保「工时写入」与「清理计时」之间有可恢复凭据。
  Future<void> markFinishing(TimerFinishIntent intent) async {
    _finishIntent = intent;
    final settings = _settingsOrNull();
    if (settings == null) return;
    final timerRaw = state?.toJsonString();
    await _enqueueWrite(() async {
      await settings.setTimerSnapshot(timerRaw);
      await settings.setTimerFinishSnapshot(intent.toJsonString());
    });
  }

  /// 工时已确认落盘：清理计时快照与收工意图。
  Future<void> completeFinish() async {
    _finishIntent = null;
    final settings = _settingsOrNull();
    state = null;
    if (settings != null) {
      await _enqueueWrite(() async {
        await settings.setTimerSnapshot(null);
        await settings.setTimerFinishSnapshot(null);
      });
    }
    unawaited(_syncNotification(null));
  }

  /// 停止并返回折合小时（供调用方写入当天记录），随后清空状态。
  double stopAndClear() {
    final timer = state;
    if (timer == null) return 0;
    final hours = timer.hours;
    _persist(null, clearIntent: true);
    return hours;
  }

  /// 放弃本轮，不写入。
  void discard() => _persist(null, clearIntent: true);
}

extension on ActiveTimer {
  String toJsonString() => jsonEncode(toJson());
}

final timerProvider = NotifierProvider<TimerController, ActiveTimer?>(
  TimerController.new,
);
