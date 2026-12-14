/// 首页 Hero 工作台核心视觉与交互组件：
/// - [PrecisionProgressRing]：12 刻度精密圆弧进度环（满 100% 微光 + 达标香槟扫光）；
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
import '../../data/dates.dart';
import '../../data/records.dart';
import '../../state/timer_controller.dart';
import '../../ui/widgets.dart';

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
    final intensity = paused ? 0.22 : (0.18 + 0.22 * eased);

    final path = shape.getOuterPath(rect.deflate(0.6));
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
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

    // 底部柔和环境夜光，在专注态衬托滑轨双控条。
    final glowRect = Rect.fromLTWH(
      size.width * 0.12,
      size.height * 0.55,
      size.width * 0.76,
      size.height * 0.60,
    );
    canvas.drawOval(
      glowRect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: paused ? 0.08 : (0.07 + 0.07 * eased)),
            color.withValues(alpha: 0),
          ],
        ).createShader(glowRect),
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

/// 12 刻度精密圆弧进度环：满 100% 时呈现柔和微光晕，跨越日标时触发香槟金扫光。
class PrecisionProgressRing extends StatelessWidget {
  const PrecisionProgressRing({
    super.key,
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.label,
    required this.labelColor,
    this.celebrate,
  });

  final double progress;
  final Color color;
  final Color trackColor;
  final String label;
  final Color labelColor;
  final Animation<double>? celebrate;

  static const double size = 60;

  @override
  Widget build(BuildContext context) {
    final full = progress >= 1.0;
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: const Size.square(size),
              painter: _PrecisionRingPainter(
                progress: progress,
                color: color,
                trackColor: trackColor,
                glowFull: full,
                celebrate: celebrate,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(13),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: labelColor,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrecisionRingPainter extends CustomPainter {
  _PrecisionRingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.glowFull,
    this.celebrate,
  }) : super(repaint: celebrate);

  static const double _stroke = 4.0;
  static const Color _champagne = Color(0xFFE8C98A);

  final double progress;
  final Color color;
  final Color trackColor;
  final bool glowFull;
  final Animation<double>? celebrate;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - _stroke - 4) / 2;

    // 满 100% 时环体呈现柔和微光。
    if (glowFull) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = color.withValues(alpha: 0.16)
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke + 5
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }

    // 底层细轨道。
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke,
    );

    // 12 刻度精密表盘微刻痕（12/3/6/9 点主刻度略长）。
    final innerBase = radius - _stroke * 0.5 - 2.2;
    for (var i = 0; i < 12; i++) {
      final angle = -math.pi / 2 + i * (math.pi * 2 / 12);
      final major = i % 3 == 0;
      final tickLen = major ? 3.8 : 2.3;
      final lit = progress > 0 && (i / 12.0) <= progress;
      final tickPaint = Paint()
        ..color = lit
            ? color.withValues(alpha: major ? 0.65 : 0.42)
            : trackColor.withValues(alpha: major ? 0.92 : 0.65)
        ..strokeWidth = major ? 1.25 : 0.9
        ..strokeCap = StrokeCap.round;
      final p1 = Offset(
        center.dx + math.cos(angle) * innerBase,
        center.dy + math.sin(angle) * innerBase,
      );
      final p2 = Offset(
        center.dx + math.cos(angle) * (innerBase - tickLen),
        center.dy + math.sin(angle) * (innerBase - tickLen),
      );
      canvas.drawLine(p1, p2, tickPaint);
    }

    final sweep = progress.clamp(0.0, 1.0);
    if (sweep > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * sweep,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke
          ..strokeCap = StrokeCap.round,
      );
    }

    final sweepAnimation = celebrate;
    if (sweepAnimation != null &&
        sweepAnimation.value > 0 &&
        sweepAnimation.value < 1) {
      final t = sweepAnimation.value;
      final head = -math.pi / 2 + 2 * math.pi * t;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        head - math.pi * 0.45,
        math.pi * 0.45,
        false,
        Paint()
          ..shader = SweepGradient(
            startAngle: head - math.pi * 0.45,
            endAngle: head,
            colors: [
              _champagne.withValues(alpha: 0),
              _champagne.withValues(alpha: 0.92 * (1 - t)),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius))
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke + 1.5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_PrecisionRingPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.trackColor != trackColor ||
      old.glowFull != glowFull ||
      old.celebrate != celebrate;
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
                        fontSize: 40,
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
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _togglePay,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3.5,
                              ),
                              decoration: ShapeDecoration(
                                color: Colors.white.withValues(alpha: 0.09),
                                shape: Radii.pillShape.copyWith(
                                  side: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.12),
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
                                      color: running
                                          ? const Color(0xFF7BE3AC)
                                          : hero.accent,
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
              const SizedBox(height: 6),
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
  static const double _trackHeight = 46.0;
  static const double _puckInset = 3.5;
  static const double _puckSize = _trackHeight - _puckInset * 2;
  static const double _lockThreshold = 0.75;

  late final AnimationController _slide = AnimationController.unbounded(
    vsync: this,
    value: 0.0,
  );
  late final AnimationController _mode = AnimationController(
    vsync: this,
    duration: Timings.slow,
    value: widget.active ? 1.0 : 0.0,
  );
  late final CurvedAnimation _modeCurved = CurvedAnimation(
    parent: _mode,
    curve: Curves2.out,
  );
  late final AnimationController _chevron = AnimationController(
    vsync: this,
    duration: Timings.toast * 3,
  )..addStatusListener(_onChevronStatus);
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
  bool get _interactive =>
      _visible && !_mode.isAnimating && _actionGuard == null;
  bool get _canStart =>
      _interactive &&
      !widget.active &&
      !widget.disabled &&
      widget.onStart != null;

  // 缓存最近一次激活态按钮外观：收工退场动画期间保持原「暂停 + 完成」造型，
  // 杜绝 timer 置空瞬间闪现红色「× 放弃」与「▶ 继续」按钮的穿帮。
  late bool _cachedRunning = widget.running;
  late String _cachedFinishLabel = widget.finishLabel;
  late bool _cachedFinishPositive = widget.finishPositive;
  Timer? _chevronPause;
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
    _syncChevron();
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
      if (!_animate) {
        _mode.value = widget.active ? 1.0 : 0.0;
      } else if (widget.active) {
        unawaited(_mode.forward());
      } else {
        unawaited(_mode.reverse());
      }
    }
    if (!widget.active &&
        (oldWidget.active || widget.disabled || widget.onStart == null)) {
      _slide.value = 0;
    }
    if (oldWidget.active != widget.active ||
        oldWidget.disabled != widget.disabled ||
        (oldWidget.onStart == null) != (widget.onStart == null)) {
      _syncChevron();
    }
    if (oldWidget.timer != widget.timer ||
        oldWidget.active != widget.active ||
        oldWidget.running != widget.running) {
      if (!widget.running) _celebrate.reset();
      _syncHourWatch();
    }
  }

  bool get _shouldAnimateChevron =>
      _animate && !widget.active && !widget.disabled && widget.onStart != null;

  void _onChevronStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _chevronPause?.cancel();
    _chevronPause = null;
    if (!mounted || !_shouldAnimateChevron) return;
    _chevronPause = Timer(Timings.sheet * 11, () {
      _chevronPause = null;
      if (mounted && _shouldAnimateChevron) {
        unawaited(_chevron.forward(from: 0));
      }
    });
  }

  void _syncChevron() {
    if (_shouldAnimateChevron) {
      if (!_chevron.isAnimating && _chevronPause == null) {
        unawaited(_chevron.forward(from: 0));
      }
    } else {
      _chevronPause?.cancel();
      _chevronPause = null;
      _chevron
        ..stop()
        ..value = 0.0;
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
            velocity,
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
    if (!_interactive || !widget.active || widget.onTogglePause == null) return;
    _guardAction();
    HapticFeedback.selectionClick();
    widget.onTogglePause!();
  }

  void _finish() {
    if (!_interactive || !widget.active || widget.onFinish == null) return;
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
    _chevronPause?.cancel();
    _chevronPause = null;
    _hourWatch?.cancel();
    _hapticTimer?.cancel();
    _chevron.removeStatusListener(_onChevronStatus);
    _slide.dispose();
    _modeCurved.dispose();
    _mode.dispose();
    _chevron.dispose();
    _celebrate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return RepaintBoundary(
      child: SizedBox(
        key: const ValueKey('chronograph-pill'),
        height: _trackHeight,
        child: AnimatedBuilder(
          animation: _modeCurved,
          builder: (context, _) {
            final t = _modeCurved.value.clamp(0.0, 1.0);
            final showIdle = !widget.active || t < 0.99;
            final showActive = widget.active || t > 0.01;
            final idleOpacity = (1.0 - t * 2.1).clamp(0.0, 1.0);
            final activeOpacity = ((t - 0.35) / 0.65).clamp(0.0, 1.0);
            return Stack(
              fit: StackFit.expand,
              children: [
                if (showIdle)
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
                if (showActive)
                  ExcludeSemantics(
                    excluding: !widget.active,
                    child: IgnorePointer(
                      ignoring: !widget.active || !_interactive,
                      child: Opacity(
                        opacity: activeOpacity,
                        child: _buildActiveControls(colors),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildIdleTrack(AppColors colors) {
    final disabled = widget.disabled || widget.onStart == null;
    final isDark = colors.isDark;
    final primary = colors.primary;
    final trackBg = disabled
        ? colors.block
        : (isDark
              ? Colors.white.withValues(alpha: 0.065)
              : Color.lerp(colors.block, primary, 0.085)!);
    final innerShadowTop = isDark
        ? Colors.black.withValues(alpha: 0.30)
        : const Color(0xFF0F172A).withValues(alpha: 0.045);
    final rimColor = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.85);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final travel = math.max(0.0, width - _puckInset * 2 - _puckSize);
        final guideWidth = MediaQuery.textScalerOf(context).scale(13) * 7;
        final showArrows = !disabled && width >= guideWidth + 94;
        return Semantics(
          container: true,
          button: true,
          enabled: _canStart,
          label: widget.idleSemanticsLabel,
          hint: disabled ? widget.disabledLabel : null,
          onTap: _canStart ? _launch : null,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onTap: disabled ? null : _launch,
            onHorizontalDragStart: disabled ? null : _onDragStart,
            onHorizontalDragUpdate: disabled
                ? null
                : (d) => _onDragUpdate(d, travel),
            onHorizontalDragEnd: disabled ? null : (d) => _onDragEnd(d, travel),
            onHorizontalDragCancel: disabled ? null : _onDragCancel,
            child: ClipPath(
              clipper: const ShapeBorderClipper(shape: Radii.pillShape),
              child: AnimatedBuilder(
                animation: _slide,
                builder: (context, _) {
                  final progress = _slide.value.clamp(0.0, 1.0);
                  final puckLeft = _puckInset + travel * progress;
                  final guideAlpha = (1.0 - progress * 2.4).clamp(0.0, 1.0);
                  final puckGradStart = disabled
                      ? colors.inset
                      : Color.lerp(primary, Colors.white, 0.16)!;
                  final puckGradEnd = disabled
                      ? colors.inset
                      : Color.lerp(primary, Colors.black, 0.14)!;

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      // 微凹浅槽底材与内阴影边。
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color.lerp(
                                trackBg,
                                Colors.black,
                                isDark ? 0.16 : 0.03,
                              )!,
                              trackBg,
                            ],
                          ),
                        ),
                      ),
                      // 滑块拖过时铺开的同心内缩胶囊轨迹（与 44dp 拨块严丝合缝）。
                      if (!disabled && progress > 0.005)
                        Positioned(
                          left: _puckInset,
                          top: _puckInset,
                          bottom: _puckInset,
                          width: (puckLeft + _puckSize - _puckInset).clamp(
                            _puckSize,
                            math.max(_puckSize, width - _puckInset * 2),
                          ),
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              shape: Radii.pillShape,
                              gradient: LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                colors: [
                                  primary.withValues(
                                    alpha: isDark ? 0.22 : 0.14,
                                  ),
                                  primary.withValues(
                                    alpha:
                                        (isDark ? 0.42 : 0.28) +
                                        progress * 0.16,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      // 内凹槽细边框。
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _TrackGrooveRimPainter(
                              topShadow: innerShadowTop,
                              bottomHighlight: rimColor,
                            ),
                          ),
                        ),
                      ),
                      // 中央流动微光引导箭与提示文案。
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.only(
                            left: _trackHeight + 2,
                            right: 14,
                          ),
                          child: Opacity(
                            opacity: guideAlpha,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      disabled
                                          ? widget.disabledLabel
                                          : '轻点或右滑开工',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.15,
                                        color: disabled
                                            ? colors.text3
                                            : colors.text2,
                                      ),
                                    ),
                                  ),
                                ),
                                if (showArrows) ...[
                                  const SizedBox(width: 8),
                                  RepaintBoundary(
                                    child: SizedBox(
                                      width: 24,
                                      height: 14,
                                      child: CustomPaint(
                                        painter: _ShimmerChevronPainter(
                                          animation: _chevron,
                                          color: primary,
                                          staticMode: _disableAnimations,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      // 左侧立体圆形拨块（金属/瓷白微高光 + Play 图标）。
                      Positioned(
                        left: puckLeft,
                        top: _puckInset,
                        width: _puckSize,
                        height: _puckSize,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [puckGradStart, puckGradEnd],
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(
                                alpha: disabled ? 0.16 : 0.42,
                              ),
                              width: 0.9,
                            ),
                            boxShadow: disabled
                                ? null
                                : [
                                    BoxShadow(
                                      color: primary.withValues(
                                        alpha: isDark ? 0.42 : 0.30,
                                      ),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: isDark ? 0.34 : 0.08,
                                      ),
                                      blurRadius: 3,
                                      offset: const Offset(0, 1),
                                    ),
                                  ],
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              // 拨块顶部瓷白反光弧。
                              if (!disabled)
                                Positioned(
                                  top: 3,
                                  left: 9,
                                  right: 9,
                                  height: 12,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.white.withValues(alpha: 0.38),
                                          Colors.white.withValues(alpha: 0),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              Icon(
                                disabled
                                    ? Icons.lock_outline_rounded
                                    : Icons.play_arrow_rounded,
                                size: disabled ? 16 : 20,
                                color: disabled
                                    ? colors.text3
                                    : colors.onPrimary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildActiveControls(AppColors colors) {
    final running = widget.active ? widget.running : _cachedRunning;
    final canToggle =
        _interactive && widget.active && widget.onTogglePause != null;
    final canFinish = _interactive && widget.active && widget.onFinish != null;
    final finishLabel = widget.active ? widget.finishLabel : _cachedFinishLabel;
    final finishPositive = widget.active
        ? widget.finishPositive
        : _cachedFinishPositive;
    final paused = !running;
    final hero = widget.hero;
    final primaryFinishStart = finishPositive
        ? Color.lerp(colors.primary, Colors.white, 0.12)!
        : colors.expense;
    final primaryFinishEnd = finishPositive
        ? Color.lerp(colors.primary, Colors.black, 0.14)!
        : Color.lerp(colors.expense, Colors.black, 0.16)!;
    final finishFg = finishPositive ? colors.onPrimary : Colors.white;

    return ClipPath(
      clipper: const ShapeBorderClipper(shape: Radii.pillShape),
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: ShapeDecoration(
              color: Colors.white.withValues(alpha: 0.07),
              shape: Radii.pillShape.copyWith(
                side: BorderSide(
                  color: Colors.white.withValues(alpha: 0.13),
                  width: 0.75,
                ),
              ),
            ),
          ),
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
                              ? const Color(0xFFF0B45A).withValues(alpha: 0.18)
                              : Colors.white.withValues(alpha: 0.10),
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
                                    ? const Color(0xFFF5C97B)
                                    : hero.foreground,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                running ? '暂停' : '继续',
                                maxLines: 1,
                                style: TextStyle(
                                  color: paused
                                      ? const Color(0xFFF5C97B)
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
                const SizedBox(width: 6),
                Expanded(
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 滑轨微凹槽内阴影描边。
class _TrackGrooveRimPainter extends CustomPainter {
  const _TrackGrooveRimPainter({
    required this.topShadow,
    required this.bottomHighlight,
  });

  final Color topShadow;
  final Color bottomHighlight;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(size.height / 2),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [topShadow, bottomHighlight],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_TrackGrooveRimPainter old) =>
      old.topShadow != topShadow || old.bottomHighlight != bottomHighlight;
}

/// 滑轨中央三枚向右流动的微光引导箭（reduceMotion 下静止）。
class _ShimmerChevronPainter extends CustomPainter {
  _ShimmerChevronPainter({
    required this.animation,
    required this.color,
    required this.staticMode,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Color color;
  final bool staticMode;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    const count = 3;
    const spacing = 7.0;
    final phase = animation.value;
    final sweeping = !staticMode && phase > 0.0 && phase < 1.0;
    final center = -0.5 + phase * 2.0;
    for (var i = 0; i < count; i++) {
      final base = 0.24 + i * 0.11;
      var alpha = base;
      if (sweeping) {
        final pos = i / (count - 1);
        final raw = (1.0 - (pos - center).abs() / 0.48).clamp(0.0, 1.0);
        final smooth = raw * raw * (3.0 - 2.0 * raw);
        alpha = base + 0.52 * smooth;
      }
      final x = 4.0 + i * spacing;
      final path = Path()
        ..moveTo(x - 2.6, midY - 3.6)
        ..lineTo(x + 1.4, midY)
        ..lineTo(x - 2.6, midY + 3.6);
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: alpha.clamp(0.0, 0.90))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(_ShimmerChevronPainter old) =>
      old.color != color ||
      old.staticMode != staticMode ||
      old.animation != animation;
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
