/// 首页 Hero 工作台核心视觉与交互组件：
/// - [FocusEdgeGlow]：专注态边缘微光呼吸层（独立 RepaintBoundary，暂停转沉静琥珀）；
/// - [FocusTimerHeroReadout]：专注态中央超大号实时计时器 + 轻点可藏/显的实时收益；
/// - [PunchInTrack]：招牌「物理打卡滑轨」（轻点弹射 / 右滑 75% 磁吸落锁，进入专注态后形变为双控玻璃条）。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../core/formatters.dart';
import '../../core/motion.dart';
import '../../core/theme_tokens.dart';
import '../../data/constants.dart';
import '../../core/calendar.dart';
import '../../data/records.dart';
import '../../state/timer_controller.dart';
import '../../ui/prism_widgets.dart';

// 从后台恢复时，新建组件可能已经错过上一条生命周期通知。
bool get _initiallyResumed {
  final state = WidgetsBinding.instance.lifecycleState;
  return state == null || state == AppLifecycleState.resumed;
}

/// 状态指示点：计时运行时带柔和脉冲光晕，隐藏页签或开启减少动效时自动静止。
class LiveStatusDot extends StatefulWidget {
  const LiveStatusDot({super.key, required this.color, required this.pulsing});

  final Color color;
  final bool pulsing;

  @override
  State<LiveStatusDot> createState() => _LiveStatusDotState();
}

class _LiveStatusDotState extends State<LiveStatusDot>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: Timings.toast * 4,
  );
  bool _tickerEnabled = true;
  bool _disableAnimations = false;
  bool _appResumed = _initiallyResumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    _syncPulse();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant LiveStatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pulsing != widget.pulsing) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    final shouldRun =
        widget.pulsing && _tickerEnabled && !_disableAnimations && _appResumed;
    if (shouldRun) {
      if (!_pulse.isAnimating) {
        unawaited(_pulse.repeat());
      }
    } else {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.pulsing || _disableAnimations) {
      return Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      );
    }
    return RepaintBoundary(
      child: SizedBox(
        width: 14,
        height: 14,
        child: CustomPaint(
          painter: _LiveDotPainter(animation: _pulse, color: widget.color),
        ),
      ),
    );
  }
}

class _LiveDotPainter extends CustomPainter {
  _LiveDotPainter({required this.animation, required this.color})
    : super(repaint: animation);

  final Animation<double> animation;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final t = Curves2.out.transform(animation.value);
    final alpha = ((1.0 - t) * 0.56).clamp(0.0, 1.0);
    if (alpha > 0.01) {
      final radius = 4.0 * (0.7 + 0.9 * t);
      canvas.drawCircle(
        center,
        radius,
        Paint()..color = color.withValues(alpha: alpha),
      );
    }
    canvas.drawCircle(center, 3.0, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LiveDotPainter old) =>
      old.color != color || old.animation != animation;
}

/// 专注态卡片边缘微光呼吸层：独立 RepaintBoundary，暂停时静止为沉静琥珀微光。
class FocusEdgeGlow extends StatefulWidget {
  const FocusEdgeGlow({
    super.key,
    required this.active,
    required this.running,
    required this.color,
    required this.shape,
  });

  final bool active;
  final bool running;
  final Color color;
  final ShapeBorder shape;

  @override
  State<FocusEdgeGlow> createState() => _FocusEdgeGlowState();
}

class _FocusEdgeGlowState extends State<FocusEdgeGlow>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: Timings.toast * 6,
  );
  bool _tickerEnabled = true;
  bool _disableAnimations = false;
  bool _appResumed = _initiallyResumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    _syncBreath();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncBreath();
  }

  @override
  void didUpdateWidget(covariant FocusEdgeGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.running != widget.running) {
      _syncBreath();
    }
  }

  void _syncBreath() {
    final shouldRun =
        widget.active &&
        widget.running &&
        _tickerEnabled &&
        !_disableAnimations &&
        _appResumed;
    if (shouldRun) {
      if (!_breath.isAnimating) {
        unawaited(_breath.repeat(reverse: true));
      }
    } else {
      _breath
        ..stop()
        ..value = widget.active ? 0.35 : 0.0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return const SizedBox.shrink();
    return RepaintBoundary(
      child: IgnorePointer(
        child: CustomPaint(
          painter: _FocusEdgeGlowPainter(
            animation: _breath,
            color: widget.color,
            shape: widget.shape,
            paused: !widget.running,
            staticMode: _disableAnimations,
          ),
        ),
      ),
    );
  }
}

class _FocusEdgeGlowPainter extends CustomPainter {
  _FocusEdgeGlowPainter({
    required this.animation,
    required this.color,
    required this.shape,
    required this.paused,
    required this.staticMode,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Color color;
  final ShapeBorder shape;
  final bool paused;
  final bool staticMode;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final phase = (paused || staticMode) ? 0.35 : animation.value;
    final eased = Curves2.soft.transform(phase.clamp(0.0, 1.0));
    final intensity = paused ? 0.23 : (0.15 + 0.17 * eased);

    final path = shape.getOuterPath(rect.deflate(0.6));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: intensity),
            color.withValues(alpha: intensity * 0.25),
            color.withValues(alpha: intensity * 0.65),
          ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_FocusEdgeGlowPainter old) =>
      old.color != color ||
      old.shape != shape ||
      old.paused != paused ||
      old.staticMode != staticMode ||
      old.animation != animation;
}

/// 专注态视觉主角：中央超大号实时计时器 `00:14:28` + 柔和伴随的实时收益（轻点显隐）。
class FocusTimerHeroReadout extends StatefulWidget {
  const FocusTimerHeroReadout({
    super.key,
    required this.timer,
    required this.activeRate,
    required this.crossDay,
    required this.hero,
    this.whisper,
  });

  final ActiveTimer timer;
  final double activeRate;
  final bool crossDay;
  final HeroSurface hero;
  final String? whisper;

  @override
  State<FocusTimerHeroReadout> createState() => _FocusTimerHeroReadoutState();
}

class _FocusTimerHeroReadoutState extends State<FocusTimerHeroReadout>
    with WidgetsBindingObserver {
  Timer? _ticker;
  bool _tickerEnabled = false;
  bool _appResumed = _initiallyResumed;
  bool _hidePay = false;
  late final ValueNotifier<Duration> _elapsed = ValueNotifier(
    widget.timer.elapsed,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    _appResumed = resumed;
    if (resumed) {
      _elapsed.value = widget.timer.elapsed;
    }
    _syncTicker();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (_tickerEnabled == enabled) return;
    _tickerEnabled = enabled;
    if (enabled) {
      _elapsed.value = widget.timer.elapsed;
    }
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant FocusTimerHeroReadout oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 卡片颜色插值每帧都会更新父级，读数只跟计时快照和秒钟走。
    if (widget.timer == oldWidget.timer) return;
    _elapsed.value = widget.timer.elapsed;
    _syncTicker();
  }

  void _syncTicker() {
    final needed = widget.timer.running && _tickerEnabled && _appResumed;
    if (needed && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        _elapsed.value = widget.timer.elapsed;
      });
    } else if (!needed) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _elapsed.dispose();
    super.dispose();
  }

  static String _formatClock(Duration d) {
    final total = math.max(0, d.inSeconds);
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(h)}:${two(m)}:${two(s)}';
  }

  void _togglePay() {
    HapticFeedback.selectionClick();
    setState(() => _hidePay = !_hidePay);
  }

  @override
  Widget build(BuildContext context) {
    final hero = widget.hero;
    final running = widget.timer.running;
    final showPay = !kHoursOnly && widget.activeRate > 0;

    return RepaintBoundary(
      child: ValueListenableBuilder<Duration>(
        valueListenable: _elapsed,
        builder: (context, duration, _) {
          final livePay = showPay && !_hidePay
              ? roundMoney(
                  (duration.inMilliseconds / 3600000) * widget.activeRate,
                )
              : 0.0;
          final payStr = _hidePay
              ? '+¥•••'
              : '+${formatAmount(livePay, withSymbol: true)}';
          final colors = context.colors;
          final darkInk = hero.onSaturated;
          final payInk = running
              ? (darkInk ? const Color(0xFF7BE3AC) : colors.income)
              : hero.accent;
          final payAction = _hidePay ? '显示实时收益' : '隐藏实时收益';
          final subText = widget.crossDay
              ? '归属 ${formatDateLabel(widget.timer.date)} · ${running ? '计时中' : '已暂停'}'
              : (running ? widget.whisper ?? '专注计时中' : '计时已暂停');

          return Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // 主读数优先；长金额或大字号时收益独占一行，避免把时钟挤没。
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 6,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _formatClock(duration),
                      maxLines: 1,
                      style: TextStyle(
                        color: hero.foreground,
                        fontSize: 34,
                        height: 1.0,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                  if (showPay)
                    Semantics(
                      container: true,
                      button: true,
                      label: payAction,
                      value: _hidePay ? null : payStr,
                      onTap: _togglePay,
                      excludeSemantics: true,
                      child: Tooltip(
                        message: payAction,
                        child: Pressable(
                          onTap: _togglePay,
                          shape: Radii.pillShape,
                          pressedScale: 0.94,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3.5,
                              ),
                              decoration: ShapeDecoration(
                                color: darkInk
                                    ? Colors.white.withValues(alpha: 0.09)
                                    : colors.primary.withValues(alpha: 0.08),
                                shape: Radii.pillShape.copyWith(
                                  side: BorderSide(
                                    color: darkInk
                                        ? Colors.white.withValues(alpha: 0.12)
                                        : colors.primary.withValues(alpha: 0.14),
                                    width: 0.6,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    payStr,
                                    style: TextStyle(
                                      color: payInk,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: tabularFigures,
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  Icon(
                                    _hidePay
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    size: 12,
                                    color: hero.foreground3,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                subText,
                textAlign: TextAlign.center,
                maxLines: widget.crossDay ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: hero.foreground3,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  fontFeatures: tabularFigures,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 招牌交互按钮：「物理打卡滑轨（Punch-in Track · 可轻点也可右滑）」。
///
/// * 待机态：微凹浅槽轨道 + 左侧动态主题色立体圆形 Play 拨块 + 流动微光引导箭；
///   直接轻点或右滑超过 75% 阈值触发磁吸落锁与机械震动，切入专注态。
/// * 运行态：平滑形变为通透双控操作条——左侧「暂停 / 继续」质感胶囊 +
///   右侧高对比「完成 / 放弃」主控键，保持完全一致的几何外框与 `chronograph-pill` 标识。
class PunchInTrack extends StatefulWidget {
  const PunchInTrack({
    super.key,
    required this.active,
    required this.running,
    required this.disabled,
    required this.idleSemanticsLabel,
    required this.disabledLabel,
    required this.timer,
    required this.hero,
    required this.onStart,
    required this.onTogglePause,
    required this.onFinish,
    required this.finishLabel,
    required this.finishPositive,
  });

  final bool active;
  final bool running;
  final bool disabled;
  final String idleSemanticsLabel;
  final String disabledLabel;
  final ActiveTimer? timer;
  final HeroSurface hero;
  final VoidCallback? onStart;
  final VoidCallback? onTogglePause;
  final VoidCallback? onFinish;
  final String finishLabel;
  final bool finishPositive;

  @override
  State<PunchInTrack> createState() => _PunchInTrackState();
}

class _PunchInTrackState extends State<PunchInTrack>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const double _trackHeight = 38.0;
  static const double _puckInset = 3.5;
  static const double _puckSize = _trackHeight - _puckInset * 2;
  static const double _lockThreshold = 0.75;

  late final AnimationController _slide = AnimationController.unbounded(
    vsync: this,
    value: 0.0,
  );
  late final AnimationController _mode = AnimationController.unbounded(
    vsync: this,
    value: widget.active ? 1.0 : 0.0,
  );
  late final AnimationController _celebrate = AnimationController(
    vsync: this,
    duration: Timings.sheet + Timings.fast,
  );

  bool _dragging = false;
  bool _midHapticFired = false;
  bool _tickerEnabled = true;
  bool _disableAnimations = false;
  bool _appResumed = _initiallyResumed;
  Timer? _actionGuard;

  bool get _visible => _tickerEnabled && _appResumed;
  bool get _animate => _visible && !_disableAnimations;
  bool get _interactive => _visible && _actionGuard == null;
  bool get _canControl => _interactive && widget.active && _mode.value >= 0.60;
  bool get _canStart =>
      _interactive &&
      _mode.value <= 0.30 &&
      !widget.active &&
      !widget.disabled &&
      widget.onStart != null;

  // 缓存最近一次激活态按钮外观：收工退场动画期间保持原「暂停 + 完成」造型，
  // 杜绝 timer 置空瞬间闪现红色「× 放弃」与「▶ 继续」按钮的穿帮。
  late bool _cachedRunning = widget.running;
  late String _cachedFinishLabel = widget.finishLabel;
  late bool _cachedFinishPositive = widget.finishPositive;
  Timer? _hourWatch;
  Timer? _hapticTimer;
  int _lastWholeHours = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_appResumed == resumed) return;
    setState(() => _appResumed = resumed);
    _syncVisibility();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncVisibility();
  }

  void _syncVisibility() {
    if (!_visible) {
      _actionGuard?.cancel();
      _actionGuard = null;
      _dragging = false;
    }
    if (!_animate) {
      _mode.value = widget.active ? 1 : 0;
      if (!_dragging) _slide.value = 0;
      _celebrate.reset();
      _hapticTimer?.cancel();
    }
    _syncHourWatch();
  }

  @override
  void didUpdateWidget(covariant PunchInTrack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active) {
      _cachedRunning = widget.running;
      _cachedFinishLabel = widget.finishLabel;
      _cachedFinishPositive = widget.finishPositive;
    }
    if (widget.disabled || widget.onStart == null || widget.active) {
      _dragging = false;
    }
    if (oldWidget.active != widget.active) {
      final target = widget.active ? 1.0 : 0.0;
      if (!_animate) {
        _mode.value = target;
      } else {
        unawaited(
          _mode.animateWith(
            SpringSimulation(
              LiquidSprings.chronograph,
              _mode.value,
              target,
              _mode.velocity,
              snapToEnd: true,
            ),
          ),
        );
      }
    }
    if (!widget.active &&
        (oldWidget.active || widget.disabled || widget.onStart == null)) {
      _slide.value = 0;
    }
    if (oldWidget.timer != widget.timer ||
        oldWidget.active != widget.active ||
        oldWidget.running != widget.running) {
      if (!widget.running) _celebrate.reset();
      _syncHourWatch();
    }
  }

  void _syncHourWatch() {
    _hourWatch?.cancel();
    _hourWatch = null;
    final timer = widget.timer;
    if (!_animate || !widget.active || !widget.running || timer == null) return;
    final elapsedMs = timer.elapsed.inMilliseconds;
    _lastWholeHours = elapsedMs ~/ 3600000;
    final remainingMs = ((_lastWholeHours + 1) * 3600000 - elapsedMs).clamp(
      1000,
      3600000,
    );
    _hourWatch = Timer(Duration(milliseconds: remainingMs), () {
      _hourWatch = null;
      if (!mounted) return;
      final active = widget.timer;
      if (active == null || !widget.active || !widget.running || !_animate) {
        return;
      }
      final nextWhole = active.elapsed.inMilliseconds ~/ 3600000;
      if (nextWhole > _lastWholeHours) {
        _lastWholeHours = nextWhole;
        _celebrateHour();
      }
      _syncHourWatch();
    });
  }

  void _celebrateHour() {
    if (_disableAnimations) return;
    _doubleLightHaptic();
    unawaited(_celebrate.forward(from: 0));
  }

  void _doubleLightHaptic() {
    HapticFeedback.lightImpact();
    _hapticTimer?.cancel();
    if (!_animate) return;
    _hapticTimer = Timer(Timings.micro, () {
      if (mounted && _animate) HapticFeedback.lightImpact();
    });
  }

  // 触控、滑动与读屏动作共用同一把锁。跨越父级切态的一小段时间，
  // 避免第二下点到刚出现的「完成」。若父级未启动计时，拨块也能复位重试。
  void _guardAction() {
    _dragging = false;
    setState(() {
      _actionGuard = Timer(Timings.slow, () {
        if (!mounted) return;
        setState(() => _actionGuard = null);
        if (!widget.active) _slide.value = 0;
      });
    });
  }

  void _settleSlide(double target, double velocity) {
    if (!_animate) {
      _slide.value = target;
    } else {
      unawaited(
        _slide.animateWith(
          SpringSimulation(
            LiquidSprings.snappy,
            _slide.value,
            target,
            velocity.clamp(-12.0, 12.0),
            snapToEnd: true,
          ),
        ),
      );
    }
  }

  void _launch({double? dragVelocity}) {
    if (!_canStart || (_dragging && dragVelocity == null)) return;
    _guardAction();
    if (dragVelocity == null) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.heavyImpact();
    }
    _settleSlide(1, dragVelocity ?? 2.4);
    widget.onStart!();
  }

  void _togglePause() {
    if (!_canControl || widget.onTogglePause == null) return;
    _guardAction();
    HapticFeedback.selectionClick();
    widget.onTogglePause!();
  }

  void _finish() {
    if (!_canControl || widget.onFinish == null) return;
    _guardAction();
    _doubleLightHaptic();
    widget.onFinish!();
  }

  void _onDragStart(DragStartDetails details) {
    if (!_canStart) return;
    _slide.stop();
    _dragging = true;
    _midHapticFired = false;
    HapticFeedback.selectionClick();
  }

  void _onDragUpdate(DragUpdateDetails details, double travel) {
    if (!_dragging || !_canStart || travel <= 1) return;
    final next = (_slide.value + details.delta.dx / travel).clamp(0.0, 1.0);
    _slide.value = next;
    if (!_midHapticFired && next >= 0.45) {
      _midHapticFired = true;
      HapticFeedback.mediumImpact();
    }
    if (next >= _lockThreshold) {
      _launch(dragVelocity: 2.2);
    }
  }

  void _onDragEnd(DragEndDetails details, double travel) {
    if (!_dragging) return;
    _dragging = false;
    final velocity = travel > 1
        ? details.velocity.pixelsPerSecond.dx / travel
        : 0.0;
    if (_slide.value >= _lockThreshold ||
        (_slide.value >= 0.52 && velocity > 2.2)) {
      _launch(dragVelocity: velocity);
      return;
    }
    _settleSlide(0, velocity);
  }

  void _onDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _settleSlide(0, 0);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _actionGuard?.cancel();
    _hourWatch?.cancel();
    _hapticTimer?.cancel();
    _slide.dispose();
    _mode.dispose();
    _celebrate.dispose();
    super.dispose();
  }

  Color _idleTrackFill(AppColors colors) {
    if (widget.disabled || widget.onStart == null) return colors.block;
    return Color.lerp(colors.inset, colors.primaryContainer, 0.40)!;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final highContrast = MediaQuery.highContrastOf(context);
    return RepaintBoundary(
      child: SizedBox(
        key: const ValueKey('chronograph-pill'),
        height: _trackHeight,
        child: AnimatedBuilder(
          animation: _mode,
          builder: (context, _) {
            final t = _mode.value.clamp(0.0, 1.0);
            final idleOpacity =
                1 - Curves2.out.transform((t / 0.44).clamp(0.0, 1.0));
            final activeOpacity = Curves2.out.transform(
              ((t - 0.44) / 0.56).clamp(0.0, 1.0),
            );
            final fill = Color.lerp(
              _idleTrackFill(colors),
              Color.alphaBlend(
                const Color(0x19FFFFFF),
                widget.hero.gradient.last,
              ),
              t,
            )!;
            final topLight = Color.lerp(
              Colors.white.withValues(alpha: colors.isDark ? 0.17 : 0.82),
              const Color(0x36FFFFFF),
              t,
            )!;
            return ClipPath(
              clipper: const ShapeBorderClipper(shape: Radii.pillShape),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: highContrast
                      ? Radii.pillShape.copyWith(
                          side: BorderSide(
                            color: widget.hero.foreground2,
                            width: 1.1,
                          ),
                        )
                      : Radii.pillShape.copyWith(
                          side: BorderSide(
                            color: topLight.withValues(alpha: 0.55),
                            width: 0.8,
                          ),
                        ),
                  color: fill,
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!widget.active || idleOpacity > 0)
                      ExcludeSemantics(
                        excluding: widget.active,
                        child: IgnorePointer(
                          ignoring: !_canStart,
                          child: Opacity(
                            opacity: idleOpacity,
                            child: _buildIdleTrack(colors),
                          ),
                        ),
                      ),
                    if (widget.active || activeOpacity > 0)
                      ExcludeSemantics(
                        excluding: !widget.active,
                        child: IgnorePointer(
                          ignoring: !_canControl,
                          child: Opacity(
                            opacity: activeOpacity,
                            child: _buildActiveControls(colors, t),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildIdleTrack(AppColors colors) {
    final disabled = widget.disabled || widget.onStart == null;
    final primary = colors.primary;
    final ink = disabled ? colors.text2 : colors.text;
    final thumbFace = Color.lerp(
      colors.card,
      primary,
      colors.isDark ? 0.26 : 0.035,
    )!;
    final thumb = BoxDecoration(
      borderRadius: BorderRadius.circular(Radii.pill),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: disabled
            ? [colors.inset, colors.block]
            : [
                Color.lerp(
                  thumbFace,
                  Colors.white,
                  colors.isDark ? 0.10 : 0.52,
                )!,
                Color.lerp(thumbFace, colors.inset, 0.24)!,
              ],
      ),
      border: Border.all(
        color: Colors.white.withValues(
          alpha: disabled ? 0.13 : (colors.isDark ? 0.31 : 0.90),
        ),
        width: 0.7,
      ),
      boxShadow: disabled
          ? null
          : [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: colors.isDark ? 0.38 : 0.16,
                ),
                offset: const Offset(0, 2),
                blurRadius: 5,
              ),
            ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final travel = math.max(0.0, width - _puckInset * 2 - _puckSize);
        final guideWidth = MediaQuery.textScalerOf(context).scale(14) * 6;
        final showArrow = !disabled && width >= guideWidth + 108;
        return Semantics(
          container: true,
          button: true,
          enabled: _canStart,
          label: widget.idleSemanticsLabel,
          hint: disabled ? widget.disabledLabel : '也可向右滑动开始',
          onTap: _canStart ? _launch : null,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onTap: disabled ? null : _launch,
            onHorizontalDragStart: disabled ? null : _onDragStart,
            onHorizontalDragUpdate: disabled
                ? null
                : (details) => _onDragUpdate(details, travel),
            onHorizontalDragEnd: disabled
                ? null
                : (details) => _onDragEnd(details, travel),
            onHorizontalDragCancel: disabled ? null : _onDragCancel,
            child: AnimatedBuilder(
              animation: _slide,
              builder: (context, _) {
                final progress = _slide.value.clamp(0.0, 1.0);
                final puckLeft = _puckInset + travel * progress;
                final stretch = disabled || !_animate
                    ? 0.0
                    : 0.21 * math.sin(math.pi * _slide.value.clamp(-0.12, 1.0));
                final puckWidth = _puckSize * (1 + stretch);
                final puckHeight = _puckSize * (1 - stretch * 0.54);
                final guideAlpha = (1.0 - progress * 2.4).clamp(0.0, 1.0);

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!disabled && progress > 0.005)
                      Positioned(
                        left: _puckInset,
                        top: _puckInset,
                        bottom: _puckInset,
                        width: travel * progress + _puckSize,
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: Radii.pillShape,
                            color: primary.withValues(alpha: 0.24),
                          ),
                        ),
                      ),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: _trackHeight,
                        ),
                        child: Opacity(
                          opacity: guideAlpha,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              disabled
                                  ? widget.disabledLabel
                                  : widget.idleSemanticsLabel,
                              maxLines: 1,
                              style: TextStyle(
                                color: ink,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (showArrow)
                      Positioned(
                        right: 15,
                        top: 0,
                        bottom: 0,
                        child: Opacity(
                          opacity: guideAlpha,
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            color: ink.withValues(alpha: 0.53),
                            size: 16,
                          ),
                        ),
                      ),
                    // 拨块沿拖动轴伸展，回弹时在原点短暂反向压缩。
                    Positioned(
                      left: puckLeft + (_puckSize - puckWidth) / 2,
                      top: _puckInset + (_puckSize - puckHeight) / 2,
                      width: puckWidth,
                      height: puckHeight,
                      child: DecoratedBox(
                        decoration: thumb,
                        child: Icon(
                          disabled
                              ? Icons.lock_outline_rounded
                              : Icons.play_arrow_rounded,
                          size: disabled ? 16 : 20,
                          color: disabled
                              ? colors.text3
                              : colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildActiveControls(AppColors colors, double phase) {
    final running = widget.active ? widget.running : _cachedRunning;
    final canToggle = _canControl && widget.onTogglePause != null;
    final canFinish = _canControl && widget.onFinish != null;
    final travel = 14 * (1 - phase);
    final finishLabel = widget.active ? widget.finishLabel : _cachedFinishLabel;
    final finishPositive = widget.active
        ? widget.finishPositive
        : _cachedFinishPositive;
    final paused = !running;
    final hero = widget.hero;
    final primaryFinishStart = finishPositive
        ? Color.lerp(colors.primary, Colors.white, 0.045)!
        : colors.expense;
    final primaryFinishEnd = finishPositive
        ? Color.lerp(colors.primary, Colors.black, 0.085)!
        : Color.lerp(colors.expense, Colors.black, 0.16)!;
    final finishFg = finishPositive ? colors.onPrimary : Colors.white;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (!_disableAnimations)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _TrackChampagneSweepPainter(animation: _celebrate),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(3.5),
          child: Row(
            children: [
              Expanded(
                child: Transform.translate(
                  offset: Offset(travel, 0),
                  transformHitTests: false,
                  child: Semantics(
                    container: true,
                    button: true,
                    label: running ? '暂停计时' : '继续计时',
                    enabled: canToggle,
                    onTap: canToggle ? _togglePause : null,
                    excludeSemantics: true,
                    child: Pressable(
                      onTap: canToggle ? _togglePause : null,
                      haptic: false,
                      shape: Radii.pillShape,
                      pressedScale: 0.96,
                      child: Container(
                        height: double.infinity,
                        decoration: ShapeDecoration(
                          color: paused
                              ? const Color(0xFFF0B45A).withValues(
                                  alpha: hero.onSaturated ? 0.18 : 0.26,
                                )
                              : hero.onSaturated
                              ? Colors.white.withValues(alpha: 0.10)
                              : colors.primary.withValues(alpha: 0.09),
                          shape: Radii.pillShape.copyWith(
                            side: BorderSide(
                              color: paused
                                  ? const Color(0xFFF0B45A)
                                        .withValues(alpha: 0.34)
                                  : Colors.white.withValues(alpha: 0.12),
                              width: 0.7,
                            ),
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                running
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 18,
                                color: paused
                                    ? (hero.onSaturated
                                          ? const Color(0xFFF5C97B)
                                          : const Color(0xFF9A5B00))
                                    : hero.foreground,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                running ? '暂停' : '继续',
                                maxLines: 1,
                                style: TextStyle(
                                  color: paused
                                      ? (hero.onSaturated
                                            ? const Color(0xFFF5C97B)
                                            : const Color(0xFF9A5B00))
                                      : hero.foreground,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Transform.translate(
                  offset: Offset(-travel, 0),
                  transformHitTests: false,
                  child: Semantics(
                    container: true,
                    button: true,
                    label: finishPositive ? '收工完成' : finishLabel,
                    enabled: canFinish,
                    onTap: canFinish ? _finish : null,
                    excludeSemantics: true,
                    child: Pressable(
                      onTap: canFinish ? _finish : null,
                      haptic: false,
                      shape: Radii.pillShape,
                      pressedScale: 0.96,
                      child: Container(
                        height: double.infinity,
                        decoration: ShapeDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [primaryFinishStart, primaryFinishEnd],
                          ),
                          shape: Radii.pillShape.copyWith(
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.24),
                              width: 0.75,
                            ),
                          ),
                          shadows: [
                            BoxShadow(
                              color: primaryFinishStart.withValues(alpha: 0.28),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                finishPositive
                                    ? Icons.check_rounded
                                    : Icons.close_rounded,
                                size: 17,
                                color: finishFg,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                finishLabel,
                                maxLines: 1,
                                style: TextStyle(
                                  color: finishFg,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 整小时里程碑香槟金扫光。
class _TrackChampagneSweepPainter extends CustomPainter {
  _TrackChampagneSweepPainter({required this.animation})
    : super(repaint: animation);

  static const Color _champagne = Color(0xFFE8C98A);

  final Animation<double> animation;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t <= 0 || t >= 1) return;
    final bandWidth = size.width * 0.42;
    final left = -bandWidth + (size.width + bandWidth * 2) * t;
    final band = Rect.fromLTWH(left, 0, bandWidth, size.height);
    canvas.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            _champagne.withValues(alpha: 0),
            _champagne.withValues(alpha: 0.42),
            _champagne.withValues(alpha: 0),
          ],
        ).createShader(band),
    );
  }

  @override
  bool shouldRepaint(_TrackChampagneSweepPainter old) =>
      old.animation != animation;
}
