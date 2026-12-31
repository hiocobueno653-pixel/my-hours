import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../../core/formatters.dart';
import '../../core/measure_unit.dart';
import '../../core/motion.dart';
import '../../core/theme_tokens.dart';
import '../../core/calendar.dart';
import '../../platform/export_service.dart';
import '../../state/app_controller.dart';
import '../../ui/toast.dart';
import '../../ui/prism_widgets.dart';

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

String tierThresholdLabel(AchievementTier tier, {String unitShort = 'h'}) =>
    switch (tier) {
      AchievementTier.titanium => '起点',
      AchievementTier.cobalt => '100$unitShort',
      AchievementTier.champagne => '500$unitShort',
      AchievementTier.obsidian => '1000$unitShort',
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
      // 若用户自选高明度主题色，将其压深至阳极钴金属明度区间，确保白色蚀刻文字始终清晰可读。
      final rawHsl = HSLColor.fromColor(colors.primary);
      final base = rawHsl
          .withSaturation(rawHsl.saturation * 0.62)
          .withLightness(rawHsl.lightness.clamp(0.28, 0.39))
          .toColor();
      return _TierPalette(
        stops: [
          Color.lerp(base, const Color(0xFFCCD6E6), 0.18)!,
          Color.lerp(base, const Color(0xFF0A1D42), 0.12)!,
          Color.lerp(base, const Color(0xFF91A4C0), 0.14)!,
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

bool _reduceMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    MediaQuery.highContrastOf(context);

/// 统计页「全年工时 3D 真金属实体成就卡」。
class YearAchievementCard extends ConsumerWidget {
  const YearAchievementCard({super.key, required this.year});

  final int year;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(yearAchievementProvider(year));
    final palette = _paletteOf(tierOf(data.tier), context.colors);
    final glassOn = pu.LiquidGlassScope.of(context);
    final surfaceColors = context.colors;
    // 玻璃模式下用当前明暗模式的墨色渲染铭文，金属色谱仅作光晕与染色。
    final glassPalette = _TierPalette(
      stops: palette.stops,
      ink: surfaceColors.text,
      ink2: surfaceColors.text2,
      bevelLight: palette.bevelLight,
      bevelDark: palette.bevelDark,
      etch: palette.etch,
      refractCool: palette.refractCool,
      refractWarm: palette.refractWarm,
      stageGlow: palette.stops[0],
      stageGlowAlpha: palette.stageGlowAlpha,
      darkMetal: palette.darkMetal,
      hatch: palette.hatch,
    );
    return Semantics(
      container: true,
      label: '年度成就卡',
      hint: '全屏查看',
      child: Pressable(
        shape: Radii.shape(Radii.xxl),
        onTap: () => showAchievementFullscreen(context, data: data),
        child: glassOn
            ? PrismCard(
                radius: Radii.xxl,
                padding: EdgeInsets.zero,
                glassTint: palette.stops[1],
                glassTintWeight: 0.24,
                onPressed: null,
                child: _AchievementGlassContent(
                  data: data,
                  palette: glassPalette,
                ),
              )
            : _CardTilt(
                horizontalOnly: true,
                builder: (tilt) => RepaintBoundary(
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 212),
                    decoration: ShapeDecoration(
                      shape: Radii.shape(Radii.xxl),
                      shadows: context.tokens.shadows,
                    ),
                    child: _AchievementCardSurface(
                      data: data,
                      palette: palette,
                      tilt: tilt,
                      front: true,
                      hideAmount: false,
                      embedded: true,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// 玻璃版年度成就卡内容：保留年份铭文、材质徽章、主读数与锻造阶梯，
/// 去掉实心金属拉丝底，让液态玻璃折射透出页面氛围。
class _AchievementGlassContent extends StatelessWidget {
  const _AchievementGlassContent({required this.data, required this.palette});

  final YearAchievementData data;
  final _TierPalette palette;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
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
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8.5,
                      vertical: 2.5,
                    ),
                    decoration: ShapeDecoration(
                      color: colors.primaryContainer.withValues(alpha: 0.65),
                      shape: Radii.pillShape,
                    ),
                    child: Text(
                      tierLabel(tierOf(data.tier)),
                      style: TextStyle(
                        color: colors.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              Icon(Icons.fullscreen_rounded, size: 22, color: colors.text2),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 6,
            children: [
              Text(
                formatHoursValue(data.totalHours),
                style: TextStyle(
                  color: palette.ink,
                  fontSize: 34,
                  height: 0.96,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1,
                  fontFeatures: tabularFigures,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  context.unit.name,
                  style: TextStyle(
                    color: palette.ink2,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '出勤 ${data.workDays} 天 · 日均 ${formatHoursValue(data.dailyAverage)}${context.unit.short}',
            style: TextStyle(
              color: palette.ink2,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              fontFeatures: tabularFigures,
            ),
          ),
          const SizedBox(height: 10),
          _MaterialForgeLadder(
            currentTier: data.tier,
            tierProgress: data.tierProgress,
            palette: palette,
          ),
        ],
      ),
    );
  }
}

/// 列表内只参与横向手势竞争；全屏有足够空间时才启用双轴倾斜。
class _CardTilt extends StatefulWidget {
  const _CardTilt({required this.horizontalOnly, required this.builder});

  final bool horizontalOnly;
  final Widget Function(ValueListenable<Offset> tilt) builder;

  @override
  State<_CardTilt> createState() => _CardTiltState();
}

class _CardTiltState extends State<_CardTilt> with TickerProviderStateMixin {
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
    _disableAnimations = _reduceMotion(context);
    if (_disableAnimations) {
      _tiltX.value = 0;
      _tiltY.value = 0;
    }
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
    _tiltX.value = (_tiltX.value + details.delta.dy / 90).clamp(-1.0, 1.0);
    _tiltY.value = (_tiltY.value + details.delta.dx / 90).clamp(-1.0, 1.0);
  }

  void _onPanEnd(DragEndDetails details) =>
      _settle(details.velocity.pixelsPerSecond);

  void _settle([Offset velocity = Offset.zero]) {
    if (_disableAnimations || _tilt.value == Offset.zero) return;
    void release(AnimationController axis, double speed) {
      if (axis.value == 0) return;
      axis.animateWith(
        SpringSimulation(
          LiquidSprings.fluid,
          axis.value,
          0,
          (speed / 90).clamp(-8.0, 8.0),
          snapToEnd: true,
        ),
      );
    }

    release(_tiltX, velocity.dy);
    release(_tiltY, velocity.dx);
  }

  void _syncTilt() => _tilt.value = Offset(_tiltY.value, _tiltX.value);

  @override
  Widget build(BuildContext context) {
    final horizontal = !_disableAnimations && widget.horizontalOnly;
    final pan = !_disableAnimations && !widget.horizontalOnly;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onHorizontalDragUpdate: horizontal ? _onPanUpdate : null,
      onHorizontalDragEnd: horizontal ? _onPanEnd : null,
      onHorizontalDragCancel: horizontal ? _settle : null,
      onPanUpdate: pan ? _onPanUpdate : null,
      onPanEnd: pan ? _onPanEnd : null,
      onPanCancel: pan ? _settle : null,
      child: ValueListenableBuilder<Offset>(
        valueListenable: _tilt,
        builder: (context, tilt, child) {
          return Transform(
            key: const ValueKey('achievement-tilt'),
            alignment: Alignment.center,
            transform: tilt == Offset.zero
                ? Matrix4.identity()
                : _tiltMatrix(tilt),
            child: child,
          );
        },
        child: widget.builder(_tilt),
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
    this.embedded = false,
    this.previewTier,
    this.onStampLongPress,
    this.stampScale = const AlwaysStoppedAnimation(1.0),
  });

  final YearAchievementData data;
  final _TierPalette palette;
  final ValueListenable<Offset> tilt;
  final bool front;
  final bool hideAmount;
  final bool embedded;
  final AchievementTier? previewTier;
  final VoidCallback? onStampLongPress;
  final Animation<double> stampScale;

  @override
  Widget build(BuildContext context) {
    final shape = Radii.shape(Radii.xxl);
    return ClipPath(
      clipper: ShapeBorderClipper(shape: shape),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _AchievementPainter(
                  palette: palette,
                  monthlyHours: data.monthlyHours,
                  tilt: tilt,
                  front: front,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            // 由内容决定最小高度；全屏正反两面取较大值，翻面不挤动操作区。
            child: IndexedStack(
              sizing: StackFit.passthrough,
              index: front ? 0 : 1,
              children: [
                _CardFront(
                  data: data,
                  palette: palette,
                  hideAmount: hideAmount,
                  embedded: embedded,
                  tier: previewTier ?? tierOf(data.tier),
                ),
                if (!embedded)
                  _CardBack(
                    data: data,
                    palette: palette,
                    onStampLongPress: onStampLongPress,
                    stampScale: stampScale,
                  ),
              ],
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
    required this.embedded,
    required this.tier,
  });

  final YearAchievementData data;
  final _TierPalette palette;
  final bool hideAmount;
  final bool embedded;
  final AchievementTier tier;

  @override
  Widget build(BuildContext context) {
    final hasPay = data.totalPay > 0;
    final bottomSummary = kHoursOnly
        ? '最长单日 ${formatHoursValue(data.maxDailyHours)}${context.unit.short}'
        : !hasPay
        ? (data.workDays > 0 ? '已点亮 ${data.workDays} 个工作日' : '等待点亮第一个工作日')
        : '累计工资 ${hideAmount ? '****' : formatAmount(data.totalPay, withSymbol: true)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8.5,
                    vertical: 2.5,
                  ),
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
              ),
            ),
            const SizedBox(width: Gaps.sm),
            if (embedded)
              Icon(Icons.fullscreen_rounded, size: 22, color: palette.ink)
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 84),
                child: ExcludeSemantics(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'NO.${data.year}-TP',
                      style: TextStyle(
                        color: palette.ink2,
                        fontSize: TypeScale.micro,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.0,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: Gaps.lg),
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
          style: TextStyle(
            color: palette.ink2,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            fontFeatures: tabularFigures,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          bottomSummary,
          semanticsLabel: !kHoursOnly && hasPay && hideAmount
              ? '累计工资已隐藏'
              : null,
          style: TextStyle(
            color: palette.ink,
            fontSize: TypeScale.label,
            fontWeight: FontWeight.w700,
            fontFeatures: tabularFigures,
          ),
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
    required this.stampScale,
  });

  final YearAchievementData data;
  final _TierPalette palette;
  final VoidCallback? onStampLongPress;
  final Animation<double> stampScale;

  @override
  Widget build(BuildContext context) {
    final next = data.nextTierHours;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 320;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                const SizedBox(width: Gaps.sm),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Semantics(
                      hint: '长按查看年度寄语',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onLongPress: onStampLongPress,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Center(
                            widthFactor: 1,
                            child: ScaleTransition(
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
                                        color: palette.ink.withValues(
                                          alpha: 0.52,
                                        ),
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
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: compact ? 5 : 10),
            _BackStat(
              label: '最长单日',
              value:
                  '${formatHoursValue(data.maxDailyHours)}${context.unit.short}'
                  '${data.maxDailyDate.isEmpty ? '' : ' · ${formatDateLabel(data.maxDailyDate)}'}',
              palette: palette,
            ),
            SizedBox(height: compact ? 3 : 6),
            _BackStat(
              label: '最勤奋月份',
              value: data.bestMonth.isEmpty
                  ? '暂无'
                  : '${formatMonthLabel(data.bestMonth)} · ${formatHoursValue(data.bestMonthHours)}${context.unit.short}',
              palette: palette,
            ),
            SizedBox(height: compact ? 3 : 6),
            _BackStat(
              label: '最长连续记录',
              value: '${data.longestStreak} 天',
              palette: palette,
            ),
            const SizedBox(height: Gaps.sm),
            // 四档材质锻造阶梯提示。
            Text(
              next == null
                  ? '已锻造至最高材质 · ${tierLabel(tierOf(data.tier))}'
                  : '再记录 ${formatHoursValue((next - data.totalHours).clamp(0, 99999))}${context.unit.short} 即可解锁「${tierLabel(tierOf(data.tier + 1))}」',
              style: TextStyle(
                color: palette.ink2,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                fontFeatures: tabularFigures,
              ),
            ),
            SizedBox(height: compact ? 4 : 7),
            _MaterialForgeLadder(
              currentTier: data.tier,
              tierProgress: data.tierProgress,
              palette: palette,
            ),
          ],
        );
      },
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
              Flexible(
                child: Text(
                  i == 0
                      ? tierShortLabel(tiers[i])
                      : tierThresholdLabel(
                          tiers[i],
                          unitShort: context.unit.short,
                        ),
                  style: TextStyle(
                    fontSize: TypeScale.micro,
                    fontWeight: i == currentTier
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: i <= currentTier ? palette.ink : palette.ink2,
                    fontFeatures: tabularFigures,
                  ),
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
  _AchievementPainter({
    required this.palette,
    required this.monthlyHours,
    required this.tilt,
    required this.front,
  }) : super(repaint: tilt);

  final _TierPalette palette;
  final List<double> monthlyHours;
  final ValueListenable<Offset> tilt;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final tilt = this.tilt.value;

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

    // 2. 细腻拉丝纹理（合批为 2 条 Path 绘制，120Hz 倾斜时 GPU 负载直降 ~5 倍）。
    final lightPath = Path();
    final darkPath = Path();
    if (palette.hatch) {
      for (var x = -size.height; x < size.width; x += 7.0) {
        darkPath
          ..moveTo(x, 0)
          ..lineTo(x + size.height, size.height);
      }
      for (var i = 0; i < 48; i++) {
        final y = size.height * (i + 0.5) / 48;
        lightPath
          ..moveTo(0, y)
          ..lineTo(size.width, y);
      }
      canvas.drawPath(
        darkPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.55
          ..color = palette.etch.withValues(alpha: 0.065),
      );
      canvas.drawPath(
        lightPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.5
          ..color = palette.bevelLight.withValues(alpha: 0.036),
      );
    } else {
      for (var i = 0; i < 56; i++) {
        final y = size.height * (i + 0.5) / 56;
        if (i % 3 == 0) {
          lightPath
            ..moveTo(0, y)
            ..lineTo(size.width, y);
        } else {
          darkPath
            ..moveTo(0, y)
            ..lineTo(size.width, y);
        }
      }
      canvas.drawPath(
        darkPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.55
          ..color = palette.etch.withValues(alpha: 0.044),
      );
      canvas.drawPath(
        lightPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.55
          ..color = palette.bevelLight.withValues(alpha: 0.056),
      );
      // 极轻径向拉丝高光扇面，打破平面单调。
      final radialCenter = Alignment(
        0.58 + tilt.dx * 0.16,
        -0.35 + tilt.dy * 0.16,
      );
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: radialCenter,
            radius: 0.95,
            colors: [
              palette.bevelLight.withValues(
                alpha: palette.darkMetal ? 0.14 : 0.26,
              ),
              palette.bevelLight.withValues(alpha: 0.0),
              palette.bevelDark.withValues(alpha: 0.11),
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(rect),
      );
    }

    // 3. 精密金属蚀刻几何徽章（微型太阳纹表盘 / 日内瓦印记感），随倾斜微视差。
    // 背面的档案数字右对齐，不在其下叠加表盘刻线。
    if (front) _paintEtchedEmblem(canvas, size);

    // 4. 正面 12 月真实工时指纹柱阵：严格锚定在右侧 44% 仪表区，
    // 绝不与左侧大字数字或「已点亮 X 个工作日」文案重叠碰撞。
    final peak = monthlyHours.fold<double>(0, (m, v) => v > m ? v : m);
    if (peak > 0 && front) {
      final parallax = Offset(tilt.dx * 2.4, tilt.dy * 1.8);
      final leftStart = size.width * 0.52;
      final rightEnd = size.width - 18.0;
      final usableW = math.max(48.0, rightEnd - leftStart);
      final slot = usableW / 12;
      final maxBar = size.height * 0.25;
      final baseY = size.height - 16 + parallax.dy;
      final barW = math.max(3.6, slot * 0.56);

      final fillPaint = Paint()
        ..color = palette.etch.withValues(
          alpha: palette.darkMetal ? 0.24 : 0.18,
        )
        ..style = PaintingStyle.fill;
      final zeroPaint = Paint()
        ..color = palette.etch.withValues(
          alpha: palette.darkMetal ? 0.10 : 0.08,
        )
        ..style = PaintingStyle.fill;
      final bevelTopPaint = Paint()
        ..color = palette.bevelLight.withValues(
          alpha: palette.darkMetal ? 0.30 : 0.50,
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7;
      final shadowPaint = Paint()
        ..color = palette.bevelDark.withValues(alpha: 0.22)
        ..style = PaintingStyle.fill;

      for (var i = 0; i < 12; i++) {
        final hasVal = monthlyHours[i] > 0;
        final ratio = (monthlyHours[i] / peak).clamp(0.0, 1.0);
        final barHeight = hasVal ? math.max(6.0, maxBar * ratio) : 3.2;
        final left = leftStart + slot * i + (slot - barW) * 0.5 + parallax.dx;
        final barRect = Rect.fromLTWH(left, baseY - barHeight, barW, barHeight);
        final rrect = RRect.fromRectAndRadius(
          barRect,
          const Radius.circular(2.6),
        );
        if (hasVal) {
          canvas.drawRRect(rrect.shift(const Offset(0.5, 0.9)), shadowPaint);
          canvas.drawRRect(rrect, fillPaint);
          canvas.drawRRect(rrect, bevelTopPaint);
        } else {
          canvas.drawRRect(rrect, zeroPaint);
        }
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
            palette.refractCool.withValues(
              alpha: palette.darkMetal ? 0.08 : 0.10,
            ),
            Colors.white.withValues(alpha: palette.darkMetal ? 0.16 : 0.28),
            palette.refractWarm.withValues(
              alpha: palette.darkMetal ? 0.09 : 0.11,
            ),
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
            palette.bevelLight.withValues(
              alpha: palette.darkMetal ? 0.08 : 0.15,
            ),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(subRect),
    );
    canvas.restore();

    // 6. CNC 双层倒角亮边 + 随 3D 倾角浮现的金属边缘厚度阴影。
    final edgeDx = tilt.dx * 3.2;
    final edgeDy = tilt.dy * 2.4;
    if (edgeDx.abs() > 0.12 || edgeDy.abs() > 0.12) {
      final rimThicknessPath = Radii.shape(Radii.xxl).getOuterPath(
        rect.shift(Offset(-edgeDx * 0.5, -edgeDy * 0.5)).deflate(1.2),
      );
      canvas.drawPath(
        rimThicknessPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = palette.bevelDark.withValues(
            alpha: palette.darkMetal ? 0.55 : 0.26,
          ),
      );
    }

    final angle = math.atan2(tilt.dy + 0.35, tilt.dx + 0.45);
    final outerPath = Radii.shape(Radii.xxl).getOuterPath(rect.deflate(0.75));
    canvas.drawPath(
      outerPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.65
        ..shader = SweepGradient(
          center: Alignment.center,
          startAngle: angle,
          endAngle: angle + math.pi * 2,
          colors: [
            palette.bevelLight.withValues(alpha: 0.94),
            palette.bevelLight.withValues(alpha: 0.22),
            palette.bevelDark.withValues(alpha: 0.44),
            palette.bevelLight.withValues(alpha: 0.62),
            palette.bevelLight.withValues(alpha: 0.16),
            palette.bevelLight.withValues(alpha: 0.94),
          ],
          stops: const [0.0, 0.22, 0.46, 0.68, 0.85, 1.0],
        ).createShader(rect),
    );

    final innerGroovePath = Radii.shape(Radii.xxl - 1.5)
        .getOuterPath(rect.deflate(2.3));
    canvas.drawPath(
      innerGroovePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7
        ..color = palette.bevelDark.withValues(
          alpha: palette.darkMetal ? 0.48 : 0.24,
        ),
    );
  }

  /// 极简金属蚀刻几何徽章（太阳纹表盘 / 日内瓦印记感）。
  void _paintEtchedEmblem(Canvas canvas, Size size) {
    final tilt = this.tilt.value;
    final cx = size.width - 52 + tilt.dx * 2.0;
    final cy = size.height * 0.40 + tilt.dy * 1.6;
    final center = Offset(cx, cy);
    const outerR = 23.0;
    const innerR = 14.0;

    final etchStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..color = palette.etch.withValues(alpha: palette.darkMetal ? 0.24 : 0.18);
    final highlightStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75
      ..color = palette.bevelLight.withValues(
        alpha: palette.darkMetal ? 0.20 : 0.42,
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

/// 暗幕和卡片分段进退，避免全屏和嵌入卡同时可见。
Future<void> showAchievementFullscreen(
  BuildContext context, {
  required YearAchievementData data,
}) {
  final disable = _reduceMotion(context);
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
        Timings.base,
        disableAnimations: disable,
      ),
      pageBuilder: (context, animation, secondaryAnimation) =>
          _AchievementFullscreen(data: data, routeAnimation: animation),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          child,
    ),
  );
}

class _AchievementFullscreen extends StatefulWidget {
  const _AchievementFullscreen({
    required this.data,
    required this.routeAnimation,
  });

  final YearAchievementData data;
  final Animation<double> routeAnimation;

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
  late final CurvedAnimation _stageCurve = CurvedAnimation(
    parent: widget.routeAnimation,
    curve: Curves2.out,
    reverseCurve: Curves2.out,
  );
  late AchievementTier _tier;
  bool _showBack = false;
  bool _stageScrollable = false;
  bool _disableAnimations = false;
  bool _hideAmount = false;
  bool _exporting = false;
  String? _note;
  Timer? _noteTimer;

  @override
  void initState() {
    super.initState();
    _tier = tierOf(widget.data.tier);
    _flip.addListener(_syncFace);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = _reduceMotion(context);
    if (_disableAnimations) {
      _settleFlip();
      _stamp.value = 1;
    }
  }

  @override
  void dispose() {
    _noteTimer?.cancel();
    _stageCurve.dispose();
    _flip.removeListener(_syncFace);
    _flip.dispose();
    _stamp.dispose();
    super.dispose();
  }

  void _syncFace() {
    final back = _flip.value > 0.5;
    if (_showBack != back) setState(() => _showBack = back);
  }

  void _settleFlip() {
    if (!_flip.isAnimating) return;
    _flip.value = _flip.status == AnimationStatus.forward ? 1.0 : 0.0;
  }

  void _flipCard() {
    if (_disableAnimations) {
      _flip.value = _showBack ? 0 : 1;
    } else if (_flip.status == AnimationStatus.forward || _flip.isCompleted) {
      unawaited(_flip.reverse());
    } else {
      unawaited(_flip.forward());
    }
  }

  void _onStampLongPress() {
    HapticFeedback.heavyImpact();
    if (!_disableAnimations) {
      _stamp
          .animateWith(SpringSimulation(LiquidSprings.bouncy, 1.0, 0.9, 0))
          .whenComplete(() {
            if (!mounted || _disableAnimations) return;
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
      // 等待最新的脱敏状态和目标卡面绘制完成，避免迅速连点时截到上一帧。
      _settleFlip();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final boundary =
          _captureKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final ByteData? byteData;
      try {
        byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
      if (byteData == null) {
        if (mounted) {
          AppToast.show(context, '导出失败，请稍后重试', tone: AppToastTone.warning);
        }
        return;
      }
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
    final disable = _disableAnimations;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: AnimatedBuilder(
        animation: _stageCurve,
        builder: (context, child) {
          final t = disable ? 1.0 : _stageCurve.value.clamp(0.0, 1.0);
          // 严格两段式接力：0..0.44 暗幕完全拉满遮住统计页内嵌卡，0.44..1.0 全屏金属卡再浮现；
          // 退出时反序先彻底收净全屏卡再掀开暗幕，从数学上杜绝双层卡片叠影鬼影。
          final backdropOpacity = disable ? 1.0 : (t / 0.44).clamp(0.0, 1.0);
          final contentT = disable ? 1.0 : ((t - 0.44) / 0.56).clamp(0.0, 1.0);
          final contentOpacity = Curves2.out.transform(contentT);
          final cardScale = disable
              ? 1.0
              : (0.91 + 0.09 * LiquidSprings.snappyCurve.transform(contentT));

          return Material(
            type: MaterialType.transparency,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 沉浸式暗色舞台底幕 + 随当前材质联动的低饱和径向氛围微光晕。
                Opacity(
                  opacity: backdropOpacity,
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
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    Expanded(
                      child: Semantics(
                        header: true,
                        namesRoute: true,
                        child: Text(
                          '${data.year} 年度成就卡',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: TypeScale.title,
                            fontWeight: FontWeight.w600,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 44),
                  ],
                ),
              ),
              Expanded(
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: (notification) {
                    final scrollable = notification.metrics.maxScrollExtent > 0;
                    if (_stageScrollable != scrollable) {
                      setState(() => _stageScrollable = scrollable);
                    }
                    return false;
                  },
                  child: LayoutBuilder(
                    builder: (context, viewport) => SingleChildScrollView(
                      primary: false,
                      physics: const ClampingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: viewport.maxHeight,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const SizedBox(height: Gaps.lg),
                            _buildCard(palette),
                            Padding(
                              padding: const EdgeInsets.only(top: Gaps.lg),
                              child: Column(
                                children: [
                                  if (_note != null)
                                    Semantics(
                                      liveRegion: true,
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: Gaps.sm,
                                        ),
                                        child: Text(
                                          _note!,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: TypeScale.label,
                                          ),
                                        ),
                                      ),
                                    ),
                                  Wrap(
                                    spacing: Gaps.sm,
                                    runSpacing: Gaps.xs,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      for (var i = 0; i <= data.tier; i++)
                                        _TierChip(
                                          label: tierLabel(tierOf(i)),
                                          selected: _tier == tierOf(i),
                                          onTap: () =>
                                              setState(() => _tier = tierOf(i)),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Gaps.md),
              // 保持关闭、翻面与脱敏入口常驻，不随卡片一起滚出视口。
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
                child: _FrostedActionDock(
                  children: [
                    _FullscreenAction(
                      icon: Icons.flip_camera_android_rounded,
                      label: '翻面',
                      hint: _showBack ? '查看正面' : '查看年度档案',
                      onTap: _flipCard,
                    ),
                    if (!kHoursOnly && data.totalPay > 0)
                      _FullscreenAction(
                        icon: _hideAmount
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        label: _hideAmount ? '显示金额' : '隐藏金额',
                        onTap: () => setState(() => _hideAmount = !_hideAmount),
                      ),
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

  Widget _buildCard(_TierPalette palette) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: GestureDetector(
        key: const ValueKey('achievement-fullscreen-card'),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true, // 翻面另有常驻语义按钮。
        onTap: _flipCard,
        child: _CardTilt(
          horizontalOnly: _stageScrollable,
          builder: (tilt) => AnimatedBuilder(
            animation: _flip,
            builder: (context, child) {
              final angle = (_flip.value - (_showBack ? 1 : 0)) * math.pi;
              return Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0012)
                  ..rotateY(angle),
                child: child,
              );
            },
            child: RepaintBoundary(
              key: _captureKey,
              child: Container(
                constraints: const BoxConstraints(minHeight: 240),
                decoration: ShapeDecoration(
                  shape: Radii.shape(Radii.xxl),
                  shadows: [
                    BoxShadow(
                      color: palette.stageGlow.withValues(alpha: 0.16),
                      blurRadius: 36,
                      spreadRadius: -4,
                    ),
                  ],
                ),
                child: _AchievementCardSurface(
                  data: widget.data,
                  palette: palette,
                  tilt: tilt,
                  front: !_showBack,
                  previewTier: _tier,
                  hideAmount: _hideAmount,
                  onStampLongPress: _onStampLongPress,
                  stampScale: _stamp,
                ),
              ),
            ),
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
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inner = Container(
      width: 44,
      height: 44,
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
        child: inner,
      ),
    );
  }
}

class _FrostedActionDock extends StatelessWidget {
  const _FrostedActionDock({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxWidth: 120.0 * children.length),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: ShapeDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        shape: Radii.pillShape.copyWith(
          side: const BorderSide(color: Color(0x30FFFFFF), width: 0.75),
        ),
      ),
      child: Row(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) _DockSeparator(),
            Expanded(child: children[i]),
          ],
        ],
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
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inner = Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6.5),
      decoration: ShapeDecoration(
        color: selected
            ? Colors.white.withValues(alpha: 0.22)
            : Colors.white.withValues(alpha: 0.09),
        shape: Radii.pillShape.copyWith(
          side: BorderSide(
            color: selected
                ? Colors.white.withValues(alpha: 0.44)
                : Colors.white.withValues(alpha: 0.16),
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
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        shape: Radii.pillShape,
        pressedScale: 0.95,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(widthFactor: 1, heightFactor: 1, child: inner),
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
    this.hint,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      hint: hint,
      child: Pressable(
        onTap: onTap,
        shape: Radii.pillShape,
        pressedScale: 0.95,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: Colors.white),
              const SizedBox(height: Gaps.xs),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: TypeScale.caption,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
