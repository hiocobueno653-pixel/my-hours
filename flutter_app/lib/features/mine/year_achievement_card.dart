import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/motion.dart';
import '../../core/theme_tokens.dart';
import '../../data/dates.dart';
import '../../platform/export_service.dart';
import '../../state/app_controller.dart';
import '../../ui/toast.dart';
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

String tierShortLabel(AchievementTier tier) => switch (tier) {
  AchievementTier.titanium => '钛银',
  AchievementTier.cobalt => '钴蓝',
  AchievementTier.champagne => '香槟金',
  AchievementTier.obsidian => '黑曜金',
};

String tierThresholdLabel(AchievementTier tier) => switch (tier) {
  AchievementTier.titanium => '起点',
  AchievementTier.cobalt => '100h',
  AchievementTier.champagne => '500h',
  AchievementTier.obsidian => '1000h',
};

const Map<String, String> _titleNotes = {
  '时间建筑师': '你把日子砌成了墙，每一天都落在该落的位置。',
  '星夜赶路人': '很晚的灯，也是一种准时。',
  '稳步耕耘者': '不慌不忙，时间自会给你答案。',
  '时间学徒': '刚刚开始，已经很好。',
  '初入时页': '第一笔记录，就是最好的开始。',
};

/// 真金属材质色谱：多段底材渐变、字阶、倒角高光、内暗槽、冷暖折射与全屏舞台氛围晕。
class _TierPalette {
  const _TierPalette({
    required this.stops,
    required this.ink,
    required this.ink2,
    required this.bevelLight,
    required this.bevelDark,
    required this.etch,
    required this.refractCool,
    required this.refractWarm,
    required this.stageGlow,
    required this.stageGlowAlpha,
    required this.darkMetal,
    required this.hatch,
  });

  final List<Color> stops;
  final Color ink;
  final Color ink2;
  final Color bevelLight;
  final Color bevelDark;
  final Color etch;
  final Color refractCool;
  final Color refractWarm;
  final Color stageGlow;
  final double stageGlowAlpha;
  final bool darkMetal;
  final bool hatch;
}

_TierPalette _paletteOf(AchievementTier tier, AppColors colors) {
  switch (tier) {
    case AchievementTier.titanium:
      return const _TierPalette(
        stops: [
          Color(0xFFEDF1F7),
          Color(0xFFC8D0DC),
          Color(0xFFE0E5EE),
          Color(0xFFACB6C6),
          Color(0xFFC5CDD9),
        ],
        ink: Color(0xFF171E2B),
        ink2: Color(0xFF475469),
        bevelLight: Color(0xFFFFFFFF),
        bevelDark: Color(0xFF5D6A80),
        etch: Color(0xFF1B2332),
        refractCool: Color(0xFFB8D6FF),
        refractWarm: Color(0xFFFCE8CA),
        stageGlow: Color(0xFFD8E4F5),
        stageGlowAlpha: 0.16,
        darkMetal: false,
        hatch: false,
      );
    case AchievementTier.cobalt:
      final base = colors.primary;
      return _TierPalette(
        stops: [
          Color.lerp(base, const Color(0xFFBFD7FF), 0.30)!,
          Color.lerp(base, const Color(0xFF0A1D42), 0.12)!,
          Color.lerp(base, const Color(0xFF7EA9F8), 0.16)!,
          Color.lerp(base, const Color(0xFF050E24), 0.42)!,
          Color.lerp(base, const Color(0xFF10244D), 0.24)!,
        ],
        ink: const Color(0xFFF6F9FF),
        ink2: const Color(0xD2DCE7F8),
        bevelLight: const Color(0xFFEAF3FF),
        bevelDark: const Color(0xFF06112B),
        etch: const Color(0xFFFFFFFF),
        refractCool: const Color(0xFF8BE2FF),
        refractWarm: const Color(0xFFFFD8A8),
        stageGlow: Color.lerp(base, const Color(0xFF2858B8), 0.35)!,
        stageGlowAlpha: 0.24,
        darkMetal: true,
        hatch: false,
      );
    case AchievementTier.champagne:
      return const _TierPalette(
        stops: [
          Color(0xFFF6EAD2),
          Color(0xFFD2B585),
          Color(0xFFEEDCC0),
          Color(0xFFB3925F),
          Color(0xFFD8BE92),
        ],
        ink: Color(0xFF332412),
        ink2: Color(0xFF634D30),
        bevelLight: Color(0xFFFFFBF0),
        bevelDark: Color(0xFF6E532C),
        etch: Color(0xFF382714),
        refractCool: Color(0xFFE7F0FF),
        refractWarm: Color(0xFFFFE19C),
        stageGlow: Color(0xFFE5C484),
        stageGlowAlpha: 0.20,
        darkMetal: false,
        hatch: false,
      );
    case AchievementTier.obsidian:
      return const _TierPalette(
        stops: [
          Color(0xFF30323B),
          Color(0xFF14151B),
          Color(0xFF24262F),
          Color(0xFF0A0B0E),
          Color(0xFF1C1E26),
        ],
        ink: Color(0xFFEAD09E),
        ink2: Color(0xFFC2A674),
        bevelLight: Color(0xFFF2D8A6),
        bevelDark: Color(0xFF000000),
        etch: Color(0xFFE5C690),
        refractCool: Color(0xFFA7B8D9),
        refractWarm: Color(0xFFF5C97B),
        stageGlow: Color(0xFFC9A258),
        stageGlowAlpha: 0.17,
        darkMetal: true,
        hatch: true,
      );
  }
}

/// 统计页「全年工时 3D 真金属实体成就卡」。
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
          child: Container(
            height: 212,
            decoration: ShapeDecoration(
              shape: Radii.shape(Radii.xxl),
              shadows: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: colors.isDark ? 0.42 : 0.14,
                  ),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                ),
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: colors.isDark ? 0.24 : 0.06,
                  ),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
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

/// 真金属卡面：多层光学金属底材 + CNC 双层倒角 + 蚀刻徽章 + 时间指纹 + 正/反面排版。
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
                  front: front,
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
    final hasPay = data.totalPay > 0;
    final bottomSummary = kHoursOnly
        ? '最长单日 ${formatHoursValue(data.maxDailyHours)}${context.unit.short}'
        : !hasPay
        ? (data.workDays > 0
              ? '已点亮 ${data.workDays} 个工作日'
              : '等待点亮第一个工作日')
        : '累计收入 ${hideAmount ? '****' : formatAmount(data.totalPay, withSymbol: true)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '${data.year}',
              style: TextStyle(
                color: palette.ink,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.8,
                fontFeatures: tabularFigures,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 2.5),
              decoration: ShapeDecoration(
                color: palette.ink.withValues(alpha: 0.11),
                shape: Radii.pillShape.copyWith(
                  side: BorderSide(
                    color: palette.bevelLight.withValues(alpha: 0.35),
                    width: 0.5,
                  ),
                ),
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
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.0,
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
                bottomSummary,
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
            if (!kHoursOnly && hasPay && onToggleAmount != null)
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
                  angle: -10 * math.pi / 180,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3.5,
                    ),
                    decoration: ShapeDecoration(
                      color: palette.ink.withValues(alpha: 0.06),
                      shape: Radii.pillShape.copyWith(
                        side: BorderSide(
                          color: palette.ink.withValues(alpha: 0.52),
                          width: 1.1,
                        ),
                      ),
                    ),
                    child: Text(
                      data.title,
                      style: TextStyle(
                        color: palette.ink,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.3,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _BackStat(
          label: '最长单日',
          value:
              '${formatHoursValue(data.maxDailyHours)}${context.unit.short}'
              '${data.maxDailyDate.isEmpty ? '' : ' · ${formatDateLabel(data.maxDailyDate)}'}',
          palette: palette,
        ),
        const SizedBox(height: 6),
        _BackStat(
          label: '最勤奋月份',
          value: data.bestMonth.isEmpty
              ? '暂无'
              : '${formatMonthLabel(data.bestMonth)} · ${formatHoursValue(data.bestMonthHours)}${context.unit.short}',
          palette: palette,
        ),
        const SizedBox(height: 6),
        _BackStat(
          label: '最长连续记录',
          value: '${data.longestStreak} 天',
          palette: palette,
        ),
        const Spacer(),
        // 四档材质锻造阶梯提示。
        Text(
          next == null
              ? '已锻造至最高材质 · ${tierLabel(tierOf(data.tier))}'
              : '再记录 ${formatHoursValue((next - data.totalHours).clamp(0, 99999))}${context.unit.short} 即可解锁「${tierLabel(tierOf(data.tier + 1))}」',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.ink2,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            fontFeatures: tabularFigures,
          ),
        ),
        const SizedBox(height: 7),
        _MaterialForgeLadder(
          currentTier: data.tier,
          tierProgress: data.tierProgress,
          palette: palette,
        ),
      ],
    );
  }
}

/// 四档材质锻造阶梯条：雾面钛银 → 100h 阳极钴蓝 → 500h 拉丝香槟金 → 1000h 黑曜黑金。
class _MaterialForgeLadder extends StatelessWidget {
  const _MaterialForgeLadder({
    required this.currentTier,
    required this.tierProgress,
    required this.palette,
  });

  final int currentTier;
  final double tierProgress;
  final _TierPalette palette;

  @override
  Widget build(BuildContext context) {
    final tiers = AchievementTier.values;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (var i = 0; i < tiers.length; i++) ...[
              _LadderNode(
                reached: i <= currentTier,
                current: i == currentTier,
                palette: palette,
              ),
              if (i < tiers.length - 1)
                Expanded(
                  child: Container(
                    height: 3,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: palette.ink.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: i < currentTier
                          ? 1.0
                          : (i == currentTier ? tierProgress : 0.0),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.ink.withValues(alpha: 0.80),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < tiers.length; i++)
              Text(
                i == 0 ? tierShortLabel(tiers[i]) : tierThresholdLabel(tiers[i]),
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: i == currentTier ? FontWeight.w700 : FontWeight.w500,
                  color: i <= currentTier
                      ? palette.ink
                      : palette.ink2.withValues(alpha: 0.65),
                  fontFeatures: tabularFigures,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _LadderNode extends StatelessWidget {
  const _LadderNode({
    required this.reached,
    required this.current,
    required this.palette,
  });

  final bool reached;
  final bool current;
  final _TierPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: current ? 10 : 7,
      height: current ? 10 : 7,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: reached ? palette.ink : palette.ink.withValues(alpha: 0.18),
        border: current
            ? Border.all(
                color: palette.bevelLight.withValues(alpha: 0.85),
                width: 1.5,
              )
            : null,
      ),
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
            fontSize: 11.5,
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
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              fontFeatures: tabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}

/// 真金属多层光学渲染器：
/// 1) 随倾角流转的多段金属基色；
/// 2) 3%–6% 细腻横向拉丝 + 径向太阳纹拉丝 + 暗纹微粒；
/// 3) 精密日内瓦/太阳纹金属蚀刻几何徽章；
/// 4) 浮雕感 12 月工时指纹柱阵（含亮边/暗底与视差）；
/// 5) 动态多段镜面高光带与克制冷暖折射光泽；
/// 6) CNC 双层倒角亮边（外 1.5px 随倾角旋转金属亮边 + 内缩 1.5px 暗槽线）。
class _AchievementPainter extends CustomPainter {
  const _AchievementPainter({
    required this.palette,
    required this.monthlyHours,
    required this.tilt,
    required this.front,
  });

  final _TierPalette palette;
  final List<double> monthlyHours;
  final Offset tilt;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // 1. 多段真金属底材渐变（随倾角轻幅移动入射角）。
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(-1.1 - tilt.dx * 0.45, -1.0 - tilt.dy * 0.45),
          end: Alignment(1.1 - tilt.dx * 0.45, 1.0 - tilt.dy * 0.45),
          colors: palette.stops,
          stops: const [0.0, 0.28, 0.54, 0.80, 1.0],
        ).createShader(rect),
    );

    // 2. 细腻拉丝纹理（3%–6% 透明度随机感节奏）+ 蚀刻微暗纹。
    final brushPaint = Paint()..strokeWidth = 0.55;
    if (palette.hatch) {
      // 黑曜石黑金：极细双向斜纹日内瓦波纹 + 横向拉丝。
      brushPaint.color = palette.etch.withValues(alpha: 0.055);
      for (var x = -size.height; x < size.width; x += 6.5) {
        canvas.drawLine(
          Offset(x, 0),
          Offset(x + size.height, size.height),
          brushPaint,
        );
      }
      for (var i = 0; i < 64; i++) {
        final hash = ((i * 37 + 13) % 11) / 10.0;
        brushPaint.color = palette.bevelLight.withValues(
          alpha: 0.022 + hash * 0.026,
        );
        final y = size.height * (i + 0.5) / 64;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), brushPaint);
      }
    } else {
      // 钛银 / 钴蓝 / 香槟金：高密度横向拉丝（3%–6%）+ 微弱冷暗颗粒线条。
      for (var i = 0; i < 76; i++) {
        final h = ((i * 53 + 17) % 13) / 12.0;
        final isBright = i % 3 == 0;
        brushPaint.color = (isBright ? palette.bevelLight : palette.etch)
            .withValues(alpha: 0.028 + h * 0.030);
        final y = size.height * (i + 0.5) / 76;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), brushPaint);
      }
      // 极轻径向拉丝高光扇面，打破平面单调。
      final radialCenter = Alignment(0.58 + tilt.dx * 0.16, -0.35 + tilt.dy * 0.16);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: radialCenter,
            radius: 0.95,
            colors: [
              palette.bevelLight.withValues(alpha: palette.darkMetal ? 0.12 : 0.22),
              palette.bevelLight.withValues(alpha: 0.0),
              palette.bevelDark.withValues(alpha: 0.08),
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(rect),
      );
    }

    // 3. 精密金属蚀刻几何徽章（微型太阳纹表盘 / 日内瓦印记感），随倾斜微视差。
    _paintEtchedEmblem(canvas, size);

    // 4. 正面 12 月真实工时指纹柱阵（金属浮雕效果：暗底凹槽 + 主体 + 顶缘微亮边）。
    final peak = monthlyHours.fold<double>(0, (m, v) => v > m ? v : m);
    if (peak > 0 && front) {
      final parallax = Offset(tilt.dx * 3.0, tilt.dy * 2.2);
      final padX = 18.0;
      final usableW = size.width - padX * 2;
      final slot = usableW / 12;
      final maxBar = size.height * 0.29;
      final baseY = size.height - 14 + parallax.dy;
      final barW = math.max(4.0, slot * 0.48);

      final fillPaint = Paint()
        ..color = palette.etch.withValues(alpha: palette.darkMetal ? 0.16 : 0.12)
        ..style = PaintingStyle.fill;
      final bevelTopPaint = Paint()
        ..color = palette.bevelLight.withValues(
          alpha: palette.darkMetal ? 0.24 : 0.42,
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7;
      final shadowPaint = Paint()
        ..color = palette.bevelDark.withValues(alpha: 0.18)
        ..style = PaintingStyle.fill;

      for (var i = 0; i < 12; i++) {
        final ratio = (monthlyHours[i] / peak).clamp(0.0, 1.0);
        final barHeight = math.max(3.5, maxBar * ratio);
        final left = padX + slot * i + (slot - barW) * 0.5 + parallax.dx;
        final barRect = Rect.fromLTWH(left, baseY - barHeight, barW, barHeight);
        final rrect = RRect.fromRectAndRadius(barRect, const Radius.circular(3));
        canvas.drawRRect(rrect.shift(const Offset(0.6, 0.9)), shadowPaint);
        canvas.drawRRect(rrect, fillPaint);
        canvas.drawRRect(rrect, bevelTopPaint);
      }
    }

    // 5. 多段动态镜面高光带 + 克制冷暖折射光泽（随 tilt 实时位移）。
    final bandCenter = size.width * (0.48 + tilt.dx * 0.88);
    final bandRect = Rect.fromLTWH(
      bandCenter - size.width * 0.34,
      -size.height * 0.25,
      size.width * 0.68,
      size.height * 1.5,
    );
    canvas.save();
    canvas.skew(-0.34, 0);
    canvas.drawRect(
      bandRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.white.withValues(alpha: 0),
            palette.refractCool.withValues(alpha: palette.darkMetal ? 0.08 : 0.10),
            Colors.white.withValues(alpha: palette.darkMetal ? 0.16 : 0.28),
            palette.refractWarm.withValues(alpha: palette.darkMetal ? 0.09 : 0.11),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.28, 0.50, 0.72, 1.0],
        ).createShader(bandRect),
    );
    // 副镜面细高光线，模拟金属二次漫反射。
    final subCenter = size.width * (0.18 - tilt.dx * 0.55);
    final subRect = Rect.fromLTWH(
      subCenter - size.width * 0.12,
      -size.height * 0.25,
      size.width * 0.24,
      size.height * 1.5,
    );
    canvas.drawRect(
      subRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.white.withValues(alpha: 0),
            palette.bevelLight.withValues(alpha: palette.darkMetal ? 0.08 : 0.15),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(subRect),
    );
    canvas.restore();

    // 6. CNC 双层倒角亮边：外圈 24px 超椭圆 1.5px 随倾角旋转金属亮边 + 内缩 1.5px 极细暗槽线。
    final angle = math.atan2(tilt.dy + 0.35, tilt.dx + 0.45);
    final outerPath = Radii.shape(Radii.xxl).getOuterPath(rect.deflate(0.75));
    canvas.drawPath(
      outerPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = SweepGradient(
          center: Alignment.center,
          startAngle: angle,
          endAngle: angle + math.pi * 2,
          colors: [
            palette.bevelLight.withValues(alpha: 0.90),
            palette.bevelLight.withValues(alpha: 0.18),
            palette.bevelDark.withValues(alpha: 0.35),
            palette.bevelLight.withValues(alpha: 0.55),
            palette.bevelLight.withValues(alpha: 0.14),
            palette.bevelLight.withValues(alpha: 0.90),
          ],
          stops: const [0.0, 0.22, 0.46, 0.68, 0.85, 1.0],
        ).createShader(rect),
    );

    final innerGroovePath = Radii.shape(Radii.xxl - 1.5).getOuterPath(
      rect.deflate(2.25),
    );
    canvas.drawPath(
      innerGroovePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65
        ..color = palette.bevelDark.withValues(
          alpha: palette.darkMetal ? 0.42 : 0.18,
        ),
    );
  }

  /// 极简金属蚀刻几何徽章（太阳纹表盘 / 日内瓦印记感）。
  void _paintEtchedEmblem(Canvas canvas, Size size) {
    final cx = size.width - 54 + tilt.dx * 2.0;
    final cy = (front ? size.height * 0.44 : size.height * 0.52) + tilt.dy * 1.6;
    final center = Offset(cx, cy);
    const outerR = 24.0;
    const innerR = 14.5;

    final etchStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75
      ..color = palette.etch.withValues(alpha: palette.darkMetal ? 0.16 : 0.11);
    final highlightStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = palette.bevelLight.withValues(
        alpha: palette.darkMetal ? 0.14 : 0.28,
      );

    canvas.drawCircle(center.translate(0.5, 0.6), outerR, highlightStroke);
    canvas.drawCircle(center, outerR, etchStroke);
    canvas.drawCircle(center, innerR, etchStroke);

    // 12 道太阳纹放射刻线。
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6;
      final r1 = i % 3 == 0 ? innerR - 3.5 : innerR;
      final r2 = outerR - 1.5;
      final p1 = Offset(cx + math.cos(a) * r1, cy + math.sin(a) * r1);
      final p2 = Offset(cx + math.cos(a) * r2, cy + math.sin(a) * r2);
      canvas.drawLine(p1, p2, etchStroke);
    }

    // 中心菱形精密刻度印记。
    final diamond = Path()
      ..moveTo(cx, cy - 4.5)
      ..lineTo(cx + 3.5, cy)
      ..lineTo(cx, cy + 4.5)
      ..lineTo(cx - 3.5, cy)
      ..close();
    canvas.drawPath(diamond, etchStroke);
  }

  @override
  bool shouldRepaint(_AchievementPainter old) =>
      old.palette != palette ||
      old.tilt != tilt ||
      old.front != front ||
      !listEquals(old.monthlyHours, monthlyHours);
}

/// 全屏沉浸赏玩模式：
/// - 修复退出叠影穿帮：使用 `opaque: false` + 独立暗幕淡出与卡片缩放平滑收起（240ms easeOutCubic），
///   退场时卡片率先在暗幕内干净收束，杜绝双层透明鬼影叠穿。
Future<void> showAchievementFullscreen(
  BuildContext context, {
  required YearAchievementData data,
}) {
  final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      transitionDuration: motionDuration(
        Timings.base,
        disableAnimations: disable,
      ),
      reverseTransitionDuration: motionDuration(
        const Duration(milliseconds: 240),
        disableAnimations: disable,
      ),
      pageBuilder: (context, animation, secondaryAnimation) =>
          _AchievementFullscreen(
            data: data,
            routeAnimation: animation,
            disableAnimations: disable,
          ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          child,
    ),
  );
}

class _AchievementFullscreen extends StatefulWidget {
  const _AchievementFullscreen({
    required this.data,
    required this.routeAnimation,
    required this.disableAnimations,
  });

  final YearAchievementData data;
  final Animation<double> routeAnimation;
  final bool disableAnimations;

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
  late final AnimationController _tiltX = AnimationController.unbounded(
    vsync: this,
  );
  late final AnimationController _tiltY = AnimationController.unbounded(
    vsync: this,
  );
  late final CurvedAnimation _stageCurve = CurvedAnimation(
    parent: widget.routeAnimation,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeOutCubic,
  );
  final ValueNotifier<Offset> _tilt = ValueNotifier(Offset.zero);
  late AchievementTier _tier;
  bool _hideAmount = false;
  bool _exporting = false;
  String? _note;
  Timer? _noteTimer;

  @override
  void initState() {
    super.initState();
    _tier = tierOf(widget.data.tier);
    _tiltX.addListener(_syncTilt);
    _tiltY.addListener(_syncTilt);
  }

  @override
  void dispose() {
    _noteTimer?.cancel();
    _tiltX.removeListener(_syncTilt);
    _tiltY.removeListener(_syncTilt);
    _tiltX.dispose();
    _tiltY.dispose();
    _stageCurve.dispose();
    _flip.dispose();
    _stamp.dispose();
    _tilt.dispose();
    super.dispose();
  }

  void _syncTilt() => _tilt.value = Offset(_tiltY.value, _tiltX.value);

  void _onPanUpdate(DragUpdateDetails details) {
    if (widget.disableAnimations) return;
    _tiltX.stop();
    _tiltY.stop();
    _tiltX.value = (_tiltX.value + details.delta.dy / 90).clamp(-1.0, 1.0);
    _tiltY.value = (_tiltY.value + details.delta.dx / 90).clamp(-1.0, 1.0);
    _tilt.value = Offset(_tiltY.value, _tiltX.value);
  }

  void _onPanEnd(DragEndDetails details) {
    if (widget.disableAnimations) return;
    final vx = details.velocity.pixelsPerSecond.dx / 90;
    final vy = details.velocity.pixelsPerSecond.dy / 90;
    _tiltX.animateWith(
      SpringSimulation(LiquidSprings.fluid, _tiltX.value, 0, vy),
    );
    _tiltY.animateWith(
      SpringSimulation(LiquidSprings.fluid, _tiltY.value, 0, vx),
    );
  }

  void _onStampLongPress() {
    HapticFeedback.heavyImpact();
    if (!widget.disableAnimations) {
      _stamp
          .animateWith(SpringSimulation(LiquidSprings.bouncy, 1.0, 0.9, 0))
          .whenComplete(() {
            if (!mounted) return;
            _stamp.animateWith(
              SpringSimulation(LiquidSprings.snappy, _stamp.value, 1.0, 0),
            );
          });
    }
    setState(() => _note = _titleNotes[widget.data.title]);
    _noteTimer?.cancel();
    _noteTimer = Timer(const Duration(seconds: 4), () {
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
        AppToast.show(context, '导出失败，请稍后重试', tone: AppToastTone.warning);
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
    final disable = widget.disableAnimations;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: AnimatedBuilder(
        animation: _stageCurve,
        builder: (context, child) {
          final t = disable ? 1.0 : _stageCurve.value.clamp(0.0, 1.0);
          // 退出时卡片与控件比暗幕稍早收净（0.25..1.0），确保底层行内卡现身前无任何双影叠穿。
          final contentOpacity = disable
              ? 1.0
              : ((t - 0.18) / 0.82).clamp(0.0, 1.0);
          final cardScale = disable ? 1.0 : (0.91 + 0.09 * t);

          return Material(
            type: MaterialType.transparency,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 沉浸式暗色舞台底幕 + 随当前材质联动的低饱和径向氛围微光晕。
                Opacity(
                  opacity: t,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(color: Color(0xFF090B10)),
                    child: AnimatedContainer(
                      duration: motionDuration(
                        Timings.slow,
                        disableAnimations: disable,
                      ),
                      curve: Curves2.out,
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0, -0.06),
                          radius: 0.82,
                          colors: [
                            palette.stageGlow.withValues(
                              alpha: palette.stageGlowAlpha,
                            ),
                            palette.stageGlow.withValues(
                              alpha: palette.stageGlowAlpha * 0.28,
                            ),
                            const Color(0x00090B10),
                          ],
                          stops: const [0.0, 0.45, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
                Opacity(
                  opacity: contentOpacity,
                  child: Transform.scale(scale: cardScale, child: child),
                ),
              ],
            ),
          );
        },
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gaps.md),
                child: Row(
                  children: [
                    _FrostedStageIconButton(
                      icon: Icons.close_rounded,
                      tooltip: '关闭',
                      disableBlur: disable,
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    const Spacer(),
                    Text(
                      '${data.year} 年度成就卡',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const Spacer(),
                    const SizedBox(width: 40),
                  ],
                ),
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
                                    child: Container(
                                      decoration: ShapeDecoration(
                                        shape: Radii.shape(Radii.xxl),
                                        shadows: [
                                          BoxShadow(
                                            color: palette.stageGlow.withValues(
                                              alpha: 0.16,
                                            ),
                                            blurRadius: 36,
                                            spreadRadius: -4,
                                          ),
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.52,
                                            ),
                                            blurRadius: 28,
                                            offset: const Offset(0, 16),
                                          ),
                                        ],
                                      ),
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
                                                () =>
                                                    _hideAmount = !_hideAmount,
                                              ),
                                              onStampLongPress:
                                                  _onStampLongPress,
                                              stampScale: _stamp.value,
                                            ),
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
                  padding: const EdgeInsets.fromLTRB(
                    Gaps.xl,
                    0,
                    Gaps.xl,
                    Gaps.md,
                  ),
                  child: Text(
                    _note!,
                    textAlign: TextAlign.center,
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
                      disableBlur: disable,
                      onTap: () => setState(() => _tier = tierOf(i)),
                    ),
                ],
              ),
              const SizedBox(height: Gaps.md),
              // 底部磨砂半透明精致胶囊操作组。
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
                child: _FrostedActionDock(
                  disableBlur: disable,
                  children: [
                    _FullscreenAction(
                      icon: Icons.flip_camera_android_rounded,
                      label: '翻面',
                      onTap: () {
                        HapticFeedback.selectionClick();
                        if (disable) {
                          _flip.value = _flip.value < 0.5 ? 1.0 : 0.0;
                        } else if (_flip.value < 0.5) {
                          unawaited(_flip.forward());
                        } else {
                          unawaited(_flip.reverse());
                        }
                      },
                    ),
                    if (!kHoursOnly && data.totalPay > 0) ...[
                      _DockSeparator(),
                      _FullscreenAction(
                        icon: _hideAmount
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        label: _hideAmount ? '显示金额' : '隐藏金额',
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _hideAmount = !_hideAmount);
                        },
                      ),
                    ],
                    _DockSeparator(),
                    _FullscreenAction(
                      icon: Icons.download_rounded,
                      label: _exporting ? '导出中…' : '保存卡片',
                      onTap: _exporting ? null : _export,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gaps.lg),
            ],
          ),
        ),
      ),
    );
  }
}

class _FrostedStageIconButton extends StatelessWidget {
  const _FrostedStageIconButton({
    required this.icon,
    required this.tooltip,
    required this.disableBlur,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool disableBlur;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inner = Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        shape: const CircleBorder(
          side: BorderSide(color: Color(0x2EFFFFFF), width: 0.75),
        ),
      ),
      child: Icon(icon, size: 20, color: Colors.white.withValues(alpha: 0.90)),
    );
    return Tooltip(
      message: tooltip,
      child: Pressable(
        onTap: onTap,
        shape: const CircleBorder(),
        pressedScale: 0.92,
        child: ClipOval(
          child: disableBlur
              ? inner
              : BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: inner,
                ),
        ),
      ),
    );
  }
}

class _FrostedActionDock extends StatelessWidget {
  const _FrostedActionDock({
    required this.children,
    required this.disableBlur,
  });

  final List<Widget> children;
  final bool disableBlur;

  @override
  Widget build(BuildContext context) {
    final surface = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: ShapeDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        shape: Radii.pillShape.copyWith(
          side: const BorderSide(color: Color(0x30FFFFFF), width: 0.75),
        ),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
    return ClipPath(
      clipper: const ShapeBorderClipper(shape: Radii.pillShape),
      child: disableBlur
          ? surface
          : BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: surface,
            ),
    );
  }
}

class _DockSeparator extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    width: 0.7,
    height: 18,
    margin: const EdgeInsets.symmetric(horizontal: 2),
    color: Colors.white.withValues(alpha: 0.18),
  );
}

class _TierChip extends StatelessWidget {
  const _TierChip({
    required this.label,
    required this.selected,
    required this.disableBlur,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool disableBlur;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inner = Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6.5),
      decoration: ShapeDecoration(
        color: selected
            ? Colors.white.withValues(alpha: 0.20)
            : Colors.white.withValues(alpha: 0.08),
        shape: Radii.pillShape.copyWith(
          side: BorderSide(
            color: selected
                ? Colors.white.withValues(alpha: 0.42)
                : Colors.white.withValues(alpha: 0.14),
            width: 0.75,
          ),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: selected ? Colors.white : Colors.white70,
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
    return Pressable(
      onTap: onTap,
      shape: Radii.pillShape,
      pressedScale: 0.96,
      child: ClipPath(
        clipper: const ShapeBorderClipper(shape: Radii.pillShape),
        child: disableBlur
            ? inner
            : BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: inner,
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
      pressedScale: 0.95,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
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
