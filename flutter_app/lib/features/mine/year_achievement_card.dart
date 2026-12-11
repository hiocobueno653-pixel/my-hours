import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/motion.dart';
import '../../core/theme_tokens.dart';
import '../../data/dates.dart';
import '../../platform/export_service.dart';
import '../../state/app_controller.dart';
import '../../ui/widgets.dart';

/// 材质等级：按当年累计工时自动解锁。
enum AchievementTier { titanium, cobalt, champagne, obsidian }

AchievementTier tierOf(int index) =>
    AchievementTier.values[index.clamp(0, AchievementTier.values.length - 1)];

String tierLabel(AchievementTier tier) => switch (tier) {
  AchievementTier.titanium => '雾面钛银',
  AchievementTier.cobalt => '阳极钴蓝',
  AchievementTier.champagne => '拉丝香槟金',
  AchievementTier.obsidian => '黑曜石黑金',
};

String tierThresholdLabel(AchievementTier tier) => switch (tier) {
  AchievementTier.titanium => '< 100',
  AchievementTier.cobalt => '100 – 499',
  AchievementTier.champagne => '500 – 999',
  AchievementTier.obsidian => '≥ 1000',
};

const Map<String, String> _titleNotes = {
  '时间建筑师': '你把日子砌成了墙，每一天都落在该落的位置。',
  '星夜赶路人': '很晚的灯，也是一种准时。',
  '稳步耕耘者': '不慌不忙，时间自会给你答案。',
  '时间学徒': '刚刚开始，已经很好。',
  '初入时页': '第一笔记录，就是最好的开始。',
};

/// 一套材质色：底材渐变、字阶、倒角亮边与纹理类型。
class _TierPalette {
  const _TierPalette({
    required this.stops,
    required this.ink,
    required this.ink2,
    required this.bevel,
    required this.etch,
    required this.hatch,
  });

  final List<Color> stops;
  final Color ink;
  final Color ink2;
  final Color bevel;
  final Color etch;
  final bool hatch;
}

_TierPalette _paletteOf(AchievementTier tier, AppColors colors) {
  switch (tier) {
    case AchievementTier.titanium:
      return const _TierPalette(
        stops: [
          Color(0xFFE6EAF1),
          Color(0xFFBCC3CF),
          Color(0xFFD7DCE5),
          Color(0xFF9FA7B6),
        ],
        ink: Color(0xFF1B2230),
        ink2: Color(0xFF4A5568),
        bevel: Color(0xFFFFFFFF),
        etch: Color(0xFF1B2230),
        hatch: false,
      );
    case AchievementTier.cobalt:
      final base = colors.primary;
      return _TierPalette(
        stops: [
          Color.lerp(base, Colors.white, 0.34)!,
          base,
          Color.lerp(base, Colors.black, 0.30)!,
        ],
        ink: const Color(0xFFF5F8FC),
        ink2: const Color(0xCCDDE6F2),
        bevel: const Color(0xFFFFFFFF),
        etch: const Color(0xFFFFFFFF),
        hatch: false,
      );
    case AchievementTier.champagne:
      return const _TierPalette(
        stops: [
          Color(0xFFF1E3C8),
          Color(0xFFCDB188),
          Color(0xFFE8D5B0),
          Color(0xFFB89A6C),
        ],
        ink: Color(0xFF3F2F1A),
        ink2: Color(0xFF6B5638),
        bevel: Color(0xFFFFF8EA),
        etch: Color(0xFF3F2F1A),
        hatch: false,
      );
    case AchievementTier.obsidian:
      return const _TierPalette(
        stops: [
          Color(0xFF2A2A31),
          Color(0xFF101014),
          Color(0xFF1E1E24),
          Color(0xFF08080A),
        ],
        ink: Color(0xFFE5C690),
        ink2: Color(0xFFB79B6B),
        bevel: Color(0xFFE5C690),
        etch: Color(0xFFE5C690),
        hatch: true,
      );
  }
}

/// 统计页「全年工时 3D 质感成就实体卡」。
class YearAchievementCard extends ConsumerStatefulWidget {
  const YearAchievementCard({super.key, required this.year});

  final int year;

  @override
  ConsumerState<YearAchievementCard> createState() =>
      _YearAchievementCardState();
}

class _YearAchievementCardState extends ConsumerState<YearAchievementCard>
    with TickerProviderStateMixin {
  late final AnimationController _tiltX = AnimationController.unbounded(
    vsync: this,
  );
  late final AnimationController _tiltY = AnimationController.unbounded(
    vsync: this,
  );
  late final ValueNotifier<Offset> _tilt = ValueNotifier(Offset.zero);
  bool _disableAnimations = false;

  @override
  void initState() {
    super.initState();
    // 监听只在挂载时挂一次；过去每拖一次都 addListener 且从不移除，
    // 拖 N 次后每帧要跑 N 倍回调。
    _tiltX.addListener(_syncTilt);
    _tiltY.addListener(_syncTilt);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  @override
  void dispose() {
    _tiltX.removeListener(_syncTilt);
    _tiltY.removeListener(_syncTilt);
    _tiltX.dispose();
    _tiltY.dispose();
    _tilt.dispose();
    super.dispose();
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_disableAnimations) return;
    // 回弹途中再次按下滑动：立刻停住仿真，手势无缝接管。
    _tiltX.stop();
    _tiltY.stop();
    _tiltX.value = (_tiltX.value + details.delta.dy / 90).clamp(-1.0, 1.0);
    _tiltY.value = (_tiltY.value + details.delta.dx / 90).clamp(-1.0, 1.0);
    _tilt.value = Offset(_tiltY.value, _tiltX.value);
  }

  void _onPanEnd(DragEndDetails details) {
    if (_disableAnimations) return;
    final vx = details.velocity.pixelsPerSecond.dx / 90;
    final vy = details.velocity.pixelsPerSecond.dy / 90;
    _tiltX.animateWith(
      SpringSimulation(LiquidSprings.fluid, _tiltX.value, 0, vy),
    );
    _tiltY.animateWith(
      SpringSimulation(LiquidSprings.fluid, _tiltY.value, 0, vx),
    );
  }

  void _syncTilt() => _tilt.value = Offset(_tiltY.value, _tiltX.value);

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(yearAchievementProvider(widget.year));
    final colors = context.colors;
    final palette = _paletteOf(tierOf(data.tier), colors);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: _onPanUpdate,
      onPanEnd: _onPanEnd,
      onTap: () => showAchievementFullscreen(context, data: data),
      child: ValueListenableBuilder<Offset>(
        valueListenable: _tilt,
        builder: (context, tilt, child) {
          return Transform(
            alignment: Alignment.center,
            transform: _tiltMatrix(tilt),
            child: child,
          );
        },
        child: RepaintBoundary(
          child: SizedBox(
            height: 208,
            child: _AchievementCardSurface(
              data: data,
              palette: palette,
              tilt: _tilt,
              front: true,
              hideAmount: false,
            ),
          ),
        ),
      ),
    );
  }
}

/// 透视倾斜矩阵：±14° 限幅的跟手倾斜。
Matrix4 _tiltMatrix(Offset tilt) {
  const maxAngle = 14 * math.pi / 180;
  return Matrix4.identity()
    ..setEntry(3, 2, 0.0012)
    ..rotateX((-tilt.dy).clamp(-1.0, 1.0) * maxAngle)
    ..rotateY(tilt.dx.clamp(-1.0, 1.0) * maxAngle);
}

/// 卡面：底材 + 动态光学 + 时间指纹 + 正/反面内容。
class _AchievementCardSurface extends StatelessWidget {
  const _AchievementCardSurface({
    required this.data,
    required this.palette,
    required this.tilt,
    required this.front,
    required this.hideAmount,
    this.onToggleAmount,
    this.onStampLongPress,
    this.stampScale = 1.0,
  });

  final YearAchievementData data;
  final _TierPalette palette;
  final ValueListenable<Offset> tilt;
  final bool front;
  final bool hideAmount;
  final VoidCallback? onToggleAmount;
  final VoidCallback? onStampLongPress;
  final double stampScale;

  @override
  Widget build(BuildContext context) {
    final shape = Radii.shape(Radii.xxl);
    return ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: ValueListenableBuilder<Offset>(
              valueListenable: tilt,
              builder: (context, value, _) => CustomPaint(
                painter: _AchievementPainter(
                  palette: palette,
                  monthlyHours: data.monthlyHours,
                  tilt: value,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: front
                ? _CardFront(
                    data: data,
                    palette: palette,
                    hideAmount: hideAmount,
                    onToggleAmount: onToggleAmount,
                  )
                : _CardBack(
                    data: data,
                    palette: palette,
                    onStampLongPress: onStampLongPress,
                    stampScale: stampScale,
                  ),
          ),
        ],
      ),
    );
  }
}

class _CardFront extends StatelessWidget {
  const _CardFront({
    required this.data,
    required this.palette,
    required this.hideAmount,
    this.onToggleAmount,
  });

  final YearAchievementData data;
  final _TierPalette palette;
  final bool hideAmount;
  final VoidCallback? onToggleAmount;

  @override
  Widget build(BuildContext context) {
    final tier = tierOf(data.tier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '${data.year}',
              style: TextStyle(
                color: palette.ink,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.6,
                fontFeatures: tabularFigures,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
              decoration: ShapeDecoration(
                color: palette.ink.withValues(alpha: 0.12),
                shape: Radii.pillShape,
              ),
              child: Text(
                tierLabel(tier),
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Spacer(),
            Text(
              'NO.${data.year}-TP',
              style: TextStyle(
                color: palette.ink2,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                fontFeatures: tabularFigures,
              ),
            ),
          ],
        ),
        const Spacer(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: AnimatedNumericText(
                  value: data.totalHours,
                  formatter: (v) => formatHoursValue(v.toDouble()),
                  style: TextStyle(
                    color: palette.ink,
                    fontSize: 46,
                    height: 0.96,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              context.unit.name,
              style: TextStyle(
                color: palette.ink2,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '出勤 ${data.workDays} 天 · 日均 ${formatHoursValue(data.dailyAverage)}${context.unit.short}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.ink2,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            fontFeatures: tabularFigures,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                kHoursOnly
                    ? '最长单日 ${formatHoursValue(data.maxDailyHours)}${context.unit.short}'
                    : '累计收入 ${hideAmount ? '****' : formatAmount(data.totalPay, withSymbol: true)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFeatures: tabularFigures,
                ),
              ),
            ),
            if (!kHoursOnly && onToggleAmount != null)
              GestureDetector(
                onTap: onToggleAmount,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(
                    hideAmount
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 16,
                    color: palette.ink2,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _CardBack extends StatelessWidget {
  const _CardBack({
    required this.data,
    required this.palette,
    this.onStampLongPress,
    this.stampScale = 1.0,
  });

  final YearAchievementData data;
  final _TierPalette palette;
  final VoidCallback? onStampLongPress;
  final double stampScale;

  @override
  Widget build(BuildContext context) {
    final next = data.nextTierHours;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '年度档案',
              style: TextStyle(
                color: palette.ink,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
            const Spacer(),
            GestureDetector(
              onLongPress: onStampLongPress,
              child: Transform.scale(
                scale: stampScale,
                child: Transform.rotate(
                  angle: -12 * math.pi / 180,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: ShapeDecoration(
                      shape: Radii.pillShape.copyWith(
                        side: BorderSide(
                          color: palette.ink.withValues(alpha: 0.55),
                          width: 1.2,
                        ),
                      ),
                    ),
                    child: Text(
                      data.title,
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _BackStat(
          label: '最长单日',
          value:
              '${formatHoursValue(data.maxDailyHours)}${context.unit.short}'
              '${data.maxDailyDate.isEmpty ? '' : ' · ${formatDateLabel(data.maxDailyDate)}'}',
          palette: palette,
        ),
        const SizedBox(height: 8),
        _BackStat(
          label: '最勤奋月份',
          value: data.bestMonth.isEmpty
              ? '暂无'
              : '${formatMonthLabel(data.bestMonth)} · ${formatHoursValue(data.bestMonthHours)}${context.unit.short}',
          palette: palette,
        ),
        const SizedBox(height: 8),
        _BackStat(
          label: '最长连续记录',
          value: '${data.longestStreak} 天',
          palette: palette,
        ),
        const Spacer(),
        Text(
          next == null
              ? '已达最高材质：${tierLabel(tierOf(data.tier))}'
              : '距${tierLabel(tierOf(data.tier + 1))}还差 ${formatHoursValue(next - data.totalHours)}${context.unit.short}',
          style: TextStyle(
            color: palette.ink2,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            fontFeatures: tabularFigures,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: 5,
          decoration: ShapeDecoration(
            color: palette.ink.withValues(alpha: 0.16),
            shape: Radii.pillShape,
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: data.tierProgress,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: palette.ink.withValues(alpha: 0.78),
                shape: Radii.pillShape,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BackStat extends StatelessWidget {
  const _BackStat({
    required this.label,
    required this.value,
    required this.palette,
  });

  final String label;
  final String value;
  final _TierPalette palette;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          label,
          style: TextStyle(
            color: palette.ink2,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: palette.ink,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              fontFeatures: tabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}

/// 多层光学卡面：底材金属渐变 + 拉丝 / 暗斜纹 + 时间指纹视差 + 镜面高光带 + 倒角亮边。
class _AchievementPainter extends CustomPainter {
  const _AchievementPainter({
    required this.palette,
    required this.monthlyHours,
    required this.tilt,
  });

  final _TierPalette palette;
  final List<double> monthlyHours;
  final Offset tilt;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(-1 - tilt.dx * 0.4, -1 - tilt.dy * 0.4),
          end: Alignment(1 - tilt.dx * 0.4, 1 - tilt.dy * 0.4),
          colors: palette.stops,
        ).createShader(rect),
    );

    final linePaint = Paint()..strokeWidth = 0.6;
    if (palette.hatch) {
      linePaint.color = palette.etch.withValues(alpha: 0.05);
      for (var x = -size.height; x < size.width; x += 7) {
        canvas.drawLine(
          Offset(x, 0),
          Offset(x + size.height, size.height),
          linePaint,
        );
      }
    } else {
      for (var i = 0; i < 46; i++) {
        linePaint.color = palette.etch.withValues(
          alpha: 0.012 + (i % 5) * 0.004,
        );
        final y = size.height * (i + 0.5) / 46;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
      }
    }

    // 时间指纹：当年 12 个月真实工时的蚀刻微缩柱阵，随倾斜产生 2–4px 视差。
    final peak = monthlyHours.fold<double>(0, (m, v) => v > m ? v : m);
    if (peak > 0) {
      final parallax = Offset(tilt.dx * 3.2, tilt.dy * 2.4);
      final slot = size.width / 12;
      final maxBar = size.height * 0.30;
      final baseY = size.height - 14 + parallax.dy;
      final barPaint = Paint()
        ..color = palette.etch.withValues(alpha: 0.10)
        ..style = PaintingStyle.fill;
      for (var i = 0; i < 12; i++) {
        final ratio = (monthlyHours[i] / peak).clamp(0.0, 1.0);
        final barHeight = math.max(3.0, maxBar * ratio);
        final left = slot * i + slot * 0.28 + parallax.dx;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, baseY - barHeight, slot * 0.44, barHeight),
            const Radius.circular(3),
          ),
          barPaint,
        );
      }
    }

    // 镜面高光带：位置随倾斜实时位移。
    final bandCenter = size.width * (0.5 + tilt.dx * 0.85);
    final bandRect = Rect.fromLTWH(
      bandCenter - size.width * 0.28,
      -size.height * 0.2,
      size.width * 0.56,
      size.height * 1.4,
    );
    canvas.save();
    canvas.skew(-0.32, 0);
    canvas.drawRect(
      bandRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(bandRect),
    );
    canvas.restore();

    // 倒角亮边：围绕超椭圆边缘的 1.2px 动态金属边。
    final shape = Radii.shape(Radii.xxl).getOuterPath(rect.deflate(0.6));
    canvas.drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment(-1 + tilt.dx, -1 + tilt.dy),
          end: Alignment(1 + tilt.dx, 1 + tilt.dy),
          colors: [
            palette.bevel.withValues(alpha: 0.78),
            palette.bevel.withValues(alpha: 0.10),
            palette.bevel.withValues(alpha: 0.36),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_AchievementPainter old) =>
      old.palette != palette ||
      old.tilt != tilt ||
      !listEquals(old.monthlyHours, monthlyHours);
}

/// 暗色聚焦全屏赏玩模式：翻转、材质预览、脱敏与高清导出。
Future<void> showAchievementFullscreen(
  BuildContext context, {
  required YearAchievementData data,
}) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: true,
      barrierColor: Colors.black,
      transitionDuration: Timings.panel,
      reverseTransitionDuration: Timings.fast,
      pageBuilder: (context, animation, secondaryAnimation) =>
          _AchievementFullscreen(data: data),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

class _AchievementFullscreen extends StatefulWidget {
  const _AchievementFullscreen({required this.data});

  final YearAchievementData data;

  @override
  State<_AchievementFullscreen> createState() => _AchievementFullscreenState();
}

class _AchievementFullscreenState extends State<_AchievementFullscreen>
    with TickerProviderStateMixin {
  final GlobalKey _captureKey = GlobalKey();
  late final AnimationController _flip = AnimationController(
    vsync: this,
    duration: Timings.slow,
  );
  late final AnimationController _stamp = AnimationController.unbounded(
    vsync: this,
    value: 1.0,
  );
  final ValueNotifier<Offset> _tilt = ValueNotifier(Offset.zero);
  late AchievementTier _tier;
  bool _hideAmount = false;
  bool _exporting = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    _tier = tierOf(widget.data.tier);
  }

  @override
  void dispose() {
    _flip.dispose();
    _stamp.dispose();
    _tilt.dispose();
    super.dispose();
  }

  void _onPanUpdate(DragUpdateDetails details) {
    _tilt.value = Offset(
      (_tilt.value.dx + details.delta.dx / 90).clamp(-1.0, 1.0),
      (_tilt.value.dy + details.delta.dy / 90).clamp(-1.0, 1.0),
    );
  }

  void _onPanEnd(DragEndDetails details) {
    _tilt.value = Offset.zero;
  }

  void _onStampLongPress() {
    HapticFeedback.heavyImpact();
    _stamp
        .animateWith(SpringSimulation(LiquidSprings.bouncy, 1.0, 0.9, 0))
        .whenComplete(() {
          if (!mounted) return;
          _stamp.animateWith(
            SpringSimulation(LiquidSprings.snappy, _stamp.value, 1.0, 0),
          );
        });
    setState(() => _note = _titleNotes[widget.data.title]);
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (mounted) setState(() => _note = null);
    });
  }

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final boundary =
          _captureKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final file = await ExportService.writeBytes(
        byteData.buffer.asUint8List(),
        ExportService.stampedName('时页-年度成就卡-${widget.data.year}', 'png'),
      );
      await ExportService.share(file, subject: '时页 年度成就卡');
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('导出失败，请稍后重试'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final palette = _paletteOf(_tier, colors);
    final data = widget.data;
    return Scaffold(
      backgroundColor: const Color(0xFF050506),
      body: SafeArea(
        child: Column(
          children: [
            Row(
              children: [
                const SizedBox(width: Gaps.sm),
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  tooltip: '关闭',
                ),
                const Spacer(),
                Text(
                  '${data.year} 年度成就卡',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                const SizedBox(width: 48),
              ],
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
                  child: GestureDetector(
                    onPanUpdate: _onPanUpdate,
                    onPanEnd: _onPanEnd,
                    child: ValueListenableBuilder<Offset>(
                      valueListenable: _tilt,
                      builder: (context, tilt, child) => Transform(
                        alignment: Alignment.center,
                        transform: _tiltMatrix(tilt),
                        child: child,
                      ),
                      child: AnimatedBuilder(
                        animation: _flip,
                        builder: (context, _) {
                          final angle = _flip.value * math.pi;
                          final showBack = angle > math.pi / 2;
                          return Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.identity()
                              ..setEntry(3, 2, 0.0012)
                              ..rotateY(angle),
                            child: Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.identity()
                                ..rotateY(showBack ? math.pi : 0),
                              child: RepaintBoundary(
                                key: _captureKey,
                                child: AspectRatio(
                                  aspectRatio: 1.62,
                                  child: AnimatedBuilder(
                                    animation: _stamp,
                                    builder: (context, _) =>
                                        _AchievementCardSurface(
                                          data: data,
                                          palette: palette,
                                          tilt: _tilt,
                                          front: !showBack,
                                          hideAmount: _hideAmount,
                                          onToggleAmount: () => setState(
                                            () => _hideAmount = !_hideAmount,
                                          ),
                                          onStampLongPress: _onStampLongPress,
                                          stampScale: _stamp.value,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (_note != null)
              Padding(
                padding: const EdgeInsets.only(bottom: Gaps.md),
                child: Text(
                  _note!,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ),
            Wrap(
              spacing: Gaps.sm,
              runSpacing: Gaps.sm,
              alignment: WrapAlignment.center,
              children: [
                for (var i = 0; i <= data.tier; i++)
                  _TierChip(
                    label: tierLabel(tierOf(i)),
                    selected: _tier == tierOf(i),
                    onTap: () => setState(() => _tier = tierOf(i)),
                  ),
              ],
            ),
            const SizedBox(height: Gaps.md),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _FullscreenAction(
                  icon: Icons.flip_camera_android_rounded,
                  label: '翻面',
                  onTap: () {
                    HapticFeedback.selectionClick();
                    if (_flip.value < 0.5) {
                      _flip.forward();
                    } else {
                      _flip.reverse();
                    }
                  },
                ),
                const SizedBox(width: Gaps.md),
                _FullscreenAction(
                  icon: _hideAmount
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  label: _hideAmount ? '显示金额' : '隐藏金额',
                  onTap: () => setState(() => _hideAmount = !_hideAmount),
                ),
                const SizedBox(width: Gaps.md),
                _FullscreenAction(
                  icon: Icons.download_rounded,
                  label: _exporting ? '导出中…' : '保存高清卡片',
                  onTap: _exporting ? null : _export,
                ),
              ],
            ),
            const SizedBox(height: Gaps.lg),
          ],
        ),
      ),
    );
  }
}

class _TierChip extends StatelessWidget {
  const _TierChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      shape: Radii.pillShape,
      pressedScale: 0.96,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: ShapeDecoration(
          color: selected
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.06),
          shape: Radii.pillShape,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : Colors.white70,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _FullscreenAction extends StatelessWidget {
  const _FullscreenAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      shape: Radii.pillShape,
      pressedScale: 0.96,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: ShapeDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          shape: Radii.pillShape,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: Colors.white),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
