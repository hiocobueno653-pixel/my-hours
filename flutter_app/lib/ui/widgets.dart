/// 基础 UI 原语：液态玻璃控件、折射脚手架、水滴弹簧按压、按钮、列表行、
/// 可拖拽液态分段控件、开关、空态与数字输入。
///
/// Liquid Glass 仅用于导航和交互控件；内容表面使用稳定、不遮字的语义色。
/// 独立可采样 BackdropLayer 驱动真实折射与色散、
/// 指向性镜面高光棱边、随手指下压和拉伸的水滴形变与弹簧回弹。
library;

import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, computeHitSlop, kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../core/formatters.dart';
import '../core/glass_policy.dart';
import 'status_bar.dart';
import 'toast.dart';
import 'prism_scope.dart';
import '../core/motion.dart';
import '../core/motion_origin.dart';
import '../core/theme_tokens.dart';
import '../data/dates.dart';

/// 内容卡：实心表面 + 1px 细描边，默认克制轻阴影。
/// 在页面树内共享主内容层的 [Backdrop]，让悬浮顶栏、胶囊按钮、开关与菜单
/// 可以直接采样背后的滚动内容做真实折射；独立路由或测试中自动回退到 [nativeBackdrop]。
class AppBackdropScope extends InheritedWidget {
  const AppBackdropScope({
    super.key,
    required this.backdrop,
    required super.child,
  });

  final Backdrop backdrop;

  static Backdrop of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<AppBackdropScope>()
            ?.backdrop ??
        nativeBackdrop;
  }

  @override
  bool updateShouldNotify(AppBackdropScope oldWidget) =>
      oldWidget.backdrop != backdrop;
}

/// 向根 Overlay 弹层（如水滴菜单）暴露主页面正在采集的 [LayerBackdrop]。
///
/// 与 [AppBackdropScope] 严格分离：页面内部组件不能采样包裹自身的 `BackdropLayer`，
/// 但推送到根 `Overlay` 的弹层位于 `BackdropLayer` 之上，可安全采样实现真实光学折射。
class OverlayBackdropScope extends InheritedWidget {
  const OverlayBackdropScope({
    super.key,
    required this.backdrop,
    required super.child,
  });

  final LayerBackdrop? backdrop;

  static LayerBackdrop? maybeOf(BuildContext context) {
    final candidate = context
        .getInheritedWidgetOfExactType<OverlayBackdropScope>()
        ?.backdrop;
    if (candidate == null || !candidate.hasSource) return null;
    return candidate;
  }

  @override
  bool updateShouldNotify(OverlayBackdropScope oldWidget) =>
      oldWidget.backdrop != backdrop;
}

/// 页面级垂直滚动偏移作用域：由 [LiquidBackdropScaffold] 捕获顶层滚动视图的实时偏移，
/// 让吸顶顶栏与边缘柔雾遮罩在任意一级页、二级页都能平滑感知滚动，无需依赖可能被复用的
/// `PrimaryScrollController`。
class PageScrollOffsetScope extends InheritedWidget {
  const PageScrollOffsetScope({
    super.key,
    required this.offset,
    required super.child,
  });

  final ValueListenable<double> offset;

  static ValueListenable<double>? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<PageScrollOffsetScope>()
        ?.offset;
  }

  @override
  bool updateShouldNotify(PageScrollOffsetScope oldWidget) =>
      oldWidget.offset != offset;
}

/// 为带有吸顶液态玻璃顶栏或悬浮胶囊的页面建立独立可采样 [LayerBackdrop]。
///
/// 下层滚动内容由 [BackdropLayer] 实时采集，上层浮岛通过 [AppBackdropScope]
/// 获取像素纹理，实现滚过顶栏/浮钮时的真实光学折射与色散。
class LiquidBackdropScaffold extends StatefulWidget {
  const LiquidBackdropScaffold({
    super.key,
    required this.body,
    required this.overlays,
  });

  final Widget body;
  final List<Widget> overlays;

  @override
  State<LiquidBackdropScaffold> createState() => _LiquidBackdropScaffoldState();
}

class _LiquidBackdropScaffoldState extends State<LiquidBackdropScaffold> {
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0);

  @override
  void dispose() {
    _scrollOffset.dispose();
    super.dispose();
  }

  void _recordScrollMetrics(ScrollMetrics metrics) {
    if (metrics.axis != Axis.vertical) return;
    final next = metrics.pixels <= 0 ? 0.0 : metrics.pixels;
    if ((next - _scrollOffset.value).abs() <= 0.25 &&
        (next != 0.0 || _scrollOffset.value == 0.0)) {
      return;
    }
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollOffset.value = next;
      });
    } else {
      _scrollOffset.value = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    // 顶栏已由 HeaderGlassScope 统一采用纯雾面/瓷面材质，不再读取下层 BackdropLayer；
    // 省去每页一套全屏离屏 BackdropLayer 采集通道，大幅降低滚动 GPU 功耗与内存带宽，
    // 底部悬浮 Dock 的液态折射仍由 AppShell 顶层单一 BackdropLayer 完整提供。
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (notification) {
              if (notification.depth == 0) {
                _recordScrollMetrics(notification.metrics);
              }
              return false;
            },
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.depth == 0) {
                  _recordScrollMetrics(notification.metrics);
                }
                return false;
              },
              child: widget.body,
            ),
          ),
        ),
        Positioned.fill(
          child: AppBackdropScope(
            backdrop: nativeBackdrop,
            child: PageScrollOffsetScope(
              offset: _scrollOffset,
              child: Stack(clipBehavior: Clip.none, children: widget.overlays),
            ),
          ),
        ),
      ],
    );
  }
}

/// 把一组渐变断点规范成严格递增，避免出现重复断点触发断言。
List<double> _monotonicStops(List<double> raw) {
  final out = <double>[];
  var previous = -1.0;
  for (final value in raw) {
    final clamped = value.clamp(0.0, 1.0);
    final next = clamped > previous ? clamped : previous + 0.0001;
    out.add(next > 1.0 ? 1.0 : next);
    previous = next > 1.0 ? 1.0 : next;
  }
  return out;
}

/// 顶栏在标题行之下继续向下淡出的尾段高度。
///
/// 30 → 20：尾段越长，高饱和内容（蓝色 Hero、深色计时胶囊）越容易
/// 顺着淡出区透出一条横向断带；收紧到 20 后仍然柔和无硬切线。
const double kHeaderVeilTail = 20;

/// 顶栏材质：与状态栏无缝融合的轻度高斯模糊 + 页面底色半透明覆盖 +
/// 尾段页面底色平滑淡出。
///
/// * 模糊半径恒定（sigma 14），不随滚动逐帧变化；
/// * 模糊只覆盖「状态栏 + 标题行」，其下只保留纯页面底色渐变尾段；
/// * 模糊底边用渐隐蒙版收口，不产生水平硬切线；
/// * 开启「减少动效」、高对比度或低透明档位时完全跳过模糊。
class HeaderChrome extends StatelessWidget {
  const HeaderChrome({
    super.key,
    required this.chromeExtent,
    this.tail = kHeaderVeilTail,
  });

  /// 状态栏 + 标题行的总高度。
  final double chromeExtent;

  /// 标题行之下继续淡出的尾段高度。
  final double tail;

  static const double blurSigma = 14;

  @override
  Widget build(BuildContext context) {
    if (chromeExtent <= 0) return const SizedBox.shrink();
    final colors = context.colors;

    // 状态栏与标题带 100% 实底，底部尾段平滑过渡到 0% 透明：
    // 上滑时彻底杜绝卡片文字透进标题或撞进状态栏时间背后；
    // 因标题带已由 100% 实底完全覆盖，省去被完全遮挡的 BackdropFilter/ShaderMask，
    // 显著降低列表滚动时的 GPU 功耗且视觉完全一致。
    final total = chromeExtent + (tail < 8 ? 8.0 : tail);
    final solidEnd = chromeExtent / total;
    final tailSpan = 1 - solidEnd;
    final mask = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            colors.page,
            colors.page,
            colors.page.withValues(alpha: 0.92),
            colors.page.withValues(alpha: 0.56),
            colors.page.withValues(alpha: 0.14),
            colors.page.withValues(alpha: 0),
          ],
          stops: _monotonicStops(<double>[
            0.0,
            solidEnd,
            solidEnd + tailSpan * 0.24,
            solidEnd + tailSpan * 0.54,
            solidEnd + tailSpan * 0.82,
            1.0,
          ]),
        ),
      ),
    );

    return SizedBox(height: total, width: double.infinity, child: mask);
  }
}

/// 悬浮底部胶囊外围的防穿帮遮罩：**纯页面背景色缓动多段渐变，零高斯模糊**。
///
/// 覆盖范围自屏幕底边起，恰好在胶囊顶部上方 [fadeAbove] 像素处淡出完毕；
/// 毛玻璃模糊只存在于胶囊自身的圆角轮廓内部，绝不外溢。
class DockEdgeMask extends StatelessWidget {
  const DockEdgeMask({
    super.key,
    required this.dockOffset,
    required this.dockHeight,
    this.fadeAbove = 20,
  });

  /// 胶囊底边到屏幕底边的距离。
  final double dockOffset;

  /// 胶囊自身高度。
  final double dockHeight;

  /// 胶囊顶部之上再向上淡出的距离。
  final double fadeAbove;

  @override
  Widget build(BuildContext context) {
    final page = context.colors.page;
    final tail = fadeAbove < 16 ? 16.0 : fadeAbove;
    final total = dockOffset + dockHeight + tail;
    if (total <= 0) return const SizedBox.shrink();

    double at(double distanceFromBottom) =>
        (distanceFromBottom / total).clamp(0.0, 1.0);

    final capTop = dockOffset + dockHeight;
    final stops = _monotonicStops(<double>[
      0.0,
      at(dockOffset * 0.6),
      at(dockOffset + dockHeight * 0.35),
      at(dockOffset + dockHeight * 0.72),
      at(capTop),
      at(capTop + tail * 0.40),
      at(capTop + tail * 0.75),
      1.0,
    ]);
    const alphas = <double>[1.0, 1.0, 0.92, 0.74, 0.45, 0.20, 0.06, 0.0];

    return SizedBox(
      height: total,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: <Color>[
              for (final alpha in alphas) page.withValues(alpha: alpha),
            ],
            stops: stops,
          ),
        ),
      ),
    );
  }
}

/// 指向性镜面高光棱边：左上迎光面呈柔和晶白反光，
/// 沿连续曲率圆角渐隐过渡至右下微弱回光，赋予玻璃表面真实的厚度与折光感。
class LiquidSpecularRimPainter extends CustomPainter {
  const LiquidSpecularRimPainter({
    required this.shape,
    required this.isDark,
    this.strokeWidth = 1.0,
    this.accentTint,
    this.intensity = 1.0,
  });

  final ShapeBorder shape;
  final bool isDark;
  final double strokeWidth;
  final Color? accentTint;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide <= strokeWidth * 2.1 || intensity <= 0) return;
    final rect = Offset.zero & size;
    final strength = intensity.clamp(0.0, 1.0);
    final outer = shape.getOuterPath(rect.deflate(strokeWidth * 0.42));
    final inner = shape.getOuterPath(rect.deflate(strokeWidth * 1.04));
    canvas.drawPath(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 0.75
        ..color = Colors.black.withValues(
          alpha: (isDark ? 0.18 : 0.09) * strength,
        ),
    );
    canvas.drawPath(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 0.85
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: (isDark ? 0.34 : 0.96) * strength),
            (accentTint ?? Colors.white).withValues(
              alpha: (isDark ? 0.12 : 0.44) * strength,
            ),
            Colors.white.withValues(alpha: (isDark ? 0.03 : 0.12) * strength),
            Colors.white.withValues(alpha: (isDark ? 0.17 : 0.74) * strength),
          ],
          stops: const [0.0, 0.30, 0.65, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(LiquidSpecularRimPainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.isDark != isDark ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.accentTint != accentTint ||
      oldDelegate.intensity != intensity;
}

/// 通用液态玻璃浮层表面：用于顶栏岛、胶囊按钮、悬浮工具条和独立浮标。
///
/// 极致档位且提供可采样 [LayerBackdrop] 时走 `fluid_glass` 真实折射与色散着色器；
/// 其余环境使用高透 `BackdropFilter` + 指向性镜面高光棱边 + 悬浮软投影；
/// 开启 [interactive] 后随手指轻按膨胀倾斜并投射可跨控件传递的交互式镜面光晕。
/// 标记当前子树位于吸顶顶栏内：顶栏玻璃控件关闭 BackdropLayer 折射，
/// 改用中性雾面填充，避免下方高饱和 Hero 或深色计时胶囊把顶栏胶囊染色。
class HeaderGlassScope extends InheritedWidget {
  const HeaderGlassScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HeaderGlassScope>() != null;

  @override
  bool updateShouldNotify(HeaderGlassScope oldWidget) => false;
}

class LiquidGlassSurface extends StatefulWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.radius = Radii.pill,
    this.padding = EdgeInsets.zero,
    this.height,
    this.width,
    this.selected = false,
    this.bright = true,
    this.blurSigma = AppGlassTokens.plainChromeSigma,
    this.tintColor,
    this.refract = true,
    this.showShadow = true,
    this.interactive = false,
    this.chromaticAberration = false,
    this.depthEffect = false,
  });

  static final Map<double, ImageFilter> _blurCache = <double, ImageFilter>{};

  static ImageFilter _blurFilter(double sigma) {
    final quantized = (sigma * 2).round() / 2;
    return _blurCache.putIfAbsent(
      quantized,
      () => ImageFilter.blur(sigmaX: quantized, sigmaY: quantized),
    );
  }

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double? height;
  final double? width;
  final bool selected;
  final bool bright;
  final double blurSigma;
  final Color? tintColor;
  final bool refract;
  final bool showShadow;
  final bool interactive;
  final bool chromaticAberration;
  final bool depthEffect;

  @override
  State<LiquidGlassSurface> createState() => _LiquidGlassSurfaceState();
}

class _LiquidGlassSurfaceState extends State<LiquidGlassSurface>
    with TickerProviderStateMixin {
  InteractiveHighlight? _highlight;

  InteractiveHighlight _ensureHighlight() =>
      _highlight ??= InteractiveHighlight(vsync: this);

  @override
  void dispose() {
    _highlight?.dispose();
    super.dispose();
  }

  void _applyLayerDeformation(GlassLayer layer) {
    final highlight = _highlight;
    if (highlight == null) return;
    final press = resolveGlassDrop(layer.size, highlight);
    layer
      ..scaleX = press.scaleX
      ..scaleY = press.scaleY
      ..translationX = press.translationX
      ..translationY = press.translationY;
  }

  void _paintGlaze(Canvas canvas, Size size, AppColors colors, Color baseFill) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = AppGlassTokens.chromeGradient(
          colors,
          fill: baseFill,
        ).createShader(rect),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final media = MediaQuery.maybeOf(context);
    final highContrast = media?.highContrast ?? false;
    final reduceEffects =
        (media?.disableAnimations ?? false) ||
        GlassMaterialScope.opaqueOf(context);
    final quality =
        GlassQualityScope.maybeOf(context) ?? GlassDeviceTier.instance.quality;
    final backdrop = AppBackdropScope.of(context);
    // 顶栏内的玻璃控件不采样 BackdropLayer：否则下方 Hero / 计时胶囊的
    // 高饱和颜色会被折射进按钮，滚动时出现「染蓝 → 染黑」的脏感。
    final inHeader = HeaderGlassScope.of(context);
    final useLiquidShader =
        widget.refract &&
        !inHeader &&
        !highContrast &&
        !reduceEffects &&
        quality == GlassQuality.liquid &&
        backdrop != nativeBackdrop;
    final enableInteractive =
        widget.interactive && !reduceEffects && !highContrast;
    final highlight = enableInteractive ? _ensureHighlight() : null;

    final liquidFill =
        widget.tintColor ??
        AppGlassTokens.chromeFill(
          colors,
          bright: widget.bright,
          selected: widget.selected,
          highContrast: highContrast,
        );

    final opaque = highContrast || reduceEffects;
    final plainFill =
        widget.tintColor ??
        AppGlassTokens.chromeFill(
          colors,
          bright: widget.bright,
          selected: widget.selected,
          highContrast: opaque,
        );

    final shape = widget.radius >= Radii.pill
        ? Radii.pillShape
        : Radii.shape(widget.radius);

    final shadows = widget.showShadow
        ? AppGlassTokens.chromeShadows(colors)
        : null;

    Widget inner = Padding(padding: widget.padding, child: widget.child);
    if (widget.height != null || widget.width != null) {
      inner = SizedBox(
        width: widget.width,
        height: widget.height,
        child: inner,
      );
    }

    // prism_ui 液态玻璃：由它统一接管折射、边缘高光与镜面厚度。
    // 无着色器 / 减少动效 / 纯色模式走原实现（实底、无模糊）。
    if (PrismUiScope.enabledOf(context)) {
      final scheme = pu.Theme.of(context).colorScheme;
      return pu.LiquidGlass(
        style: widget.selected
            ? pu.LiquidGlassStyle.tinted(scheme, scheme.primary)
            : pu.LiquidGlassStyle.regular(scheme),
        borderRadius: BorderRadius.circular(
          widget.radius >= Radii.pill ? 999 : widget.radius,
        ),
        shadows: widget.showShadow
            ? AppGlassTokens.chromeShadows(colors)
            : const <BoxShadow>[],
        child: inner,
      );
    }

    if (useLiquidShader) {
      final glassShape = widget.radius >= Radii.pill
          ? const Capsule()
          : RoundedRectangle(widget.radius);
      return DrawBackdrop(
        backdrop: backdrop,
        shape: () => glassShape,
        effects: (scope) => scope
          ..vibrancy()
          ..blur(AppGlassTokens.chromeBlur)
          ..lens(
            16,
            18,
            depthEffect: widget.depthEffect,
            chromaticAberration: widget.chromaticAberration,
          ),
        highlight: () => Highlight.standard,
        shadow: widget.showShadow ? () => GlassShadow.standard : null,
        layerBlock: highlight != null ? _applyLayerDeformation : null,
        repaint: highlight,
        onDrawSurface: (canvas, size) =>
            _paintGlaze(canvas, size, colors, liquidFill),
        isolateSurface: false,
        child: highlight?.wrapGestures(child: inner) ?? inner,
      );
    }

    // 顶栏按钮位于纯实底 HeaderChrome 之上，跳过无意义的 BackdropFilter 模糊，
    // 兼顾高质感陶瓷玻璃光泽与零额外 GPU 模糊开销。
    final sigma = (opaque || inHeader) ? 0.0 : widget.blurSigma;
    final surface = DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        gradient: AppGlassTokens.chromeGradient(colors, fill: plainFill),
      ),
      child: highlight?.wrapGestures(child: inner) ?? inner,
    );
    final outerBorder = AppGlassTokens.outerStroke(
      colors,
      selected: widget.selected,
      highContrast: highContrast,
    );
    final Widget glassBox = DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape.copyWith(
          side: BorderSide(color: outerBorder, width: 0.75),
        ),
        shadows: shadows,
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: CustomPaint(
          foregroundPainter: highContrast
              ? null
              : LiquidSpecularRimPainter(
                  shape: shape,
                  isDark: colors.isDark,
                  strokeWidth: 0.85,
                  accentTint: widget.selected ? colors.primary : null,
                ),
          child: sigma <= 0.1
              ? surface
              : BackdropFilter(
                  filter: LiquidGlassSurface._blurFilter(sigma),
                  child: surface,
                ),
        ),
      ),
    );
    if (highlight == null) return glassBox;
    return _InteractiveLiquidTransform(highlight: highlight, child: glassBox);
  }
}

/// 压扁时沿边缘扩开，拖动时沿施力轴拉长。保留弹簧的负行程供抬手回弹。
LiquidPressDeformation resolveGlassDrop(
  Size size,
  InteractiveHighlight highlight,
) {
  if (size.isEmpty) return LiquidPressDeformation.none;
  final press = highlight.pressProgress.clamp(-0.22, 1.15);
  final travel = highlight.offset;
  if (press.abs() <= 0.0005 && travel.distanceSquared <= 0.01) {
    return LiquidPressDeformation.none;
  }
  final dx = LiquidSprings.rubberBandOffset(travel.dx, 14, constant: 0.38);
  final dy = LiquidSprings.rubberBandOffset(travel.dy, 10, constant: 0.38);
  final stretchX = dx.abs() / 14;
  final stretchY = dy.abs() / 10;
  return LiquidPressDeformation(
    scaleX: 1 + 0.05 * press + 0.05 * stretchX - 0.025 * stretchY,
    scaleY: 1 - 0.075 * press + 0.07 * stretchY - 0.025 * stretchX,
    translationX: dx,
    translationY: dy,
  );
}

/// 在磨砂降级路径上复用折射控件的水滴形变。
class _InteractiveLiquidTransform extends StatelessWidget {
  const _InteractiveLiquidTransform({
    required this.highlight,
    required this.child,
  });

  final InteractiveHighlight highlight;
  final Widget child;

  static final Matrix4 _identity = Matrix4.identity();

  @override
  Widget build(BuildContext context) {
    // 始终保持 Transform 节点在树中（静止时传单位矩阵），绝不切回裸 child：
    // 否则首次按下 progress 刚大于 0 时 Flutter 会因类型变化卸载重建子树，
    // 直接销毁内部 Pressable 的 TapGestureRecognizer，导致首次点击无响应。
    return ListenableBuilder(
      listenable: highlight,
      child: child,
      builder: (context, child) {
        final box = context.findRenderObject() as RenderBox?;
        final size = (box != null && box.hasSize) ? box.size : Size.zero;
        final drop = resolveGlassDrop(size, highlight);
        return Transform(
          alignment: Alignment.center,
          transformHitTests: false,
          transform: drop.isIdentity ? _identity : drop.transform,
          child: child,
        );
      },
    );
  }
}

/// 单道轮廓用上缘受光、下缘收暗表现厚度。
class CardEdgePainter extends CustomPainter {
  const CardEdgePainter({
    required this.shape,
    required this.light,
    required this.shade,
  });

  final ShapeBorder shape;
  final Color light;
  final Color shade;

  @override
  void paint(Canvas canvas, Size size) {
    const width = 0.75;
    final rect = (Offset.zero & size).deflate(width / 2);
    if (rect.isEmpty) return;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [light, shade],
      ).createShader(rect);
    canvas.drawPath(shape.getOuterPath(rect), edge);
  }

  @override
  bool shouldRepaint(CardEdgePainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.light != light ||
      oldDelegate.shade != shade;
}

/// 内容卡使用稳定语义色；Liquid Glass 仅用于悬浮导航与交互控件。
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 14),
    this.radius = Radii.card,
    this.onTap,
    this.margin,
    this.bordered = false,
    this.flat = false,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;
  final bool bordered;
  final bool flat;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (PrismUiScope.availableOf(context)) {
      final card = pu.Card(
        onPressed: onTap,
        radius: radius,
        padding: padding.resolve(Directionality.of(context)),
        fill: color,
        child: child,
      );
      return margin == null ? card : Padding(padding: margin!, child: card);
    }
    final highContrast = MediaQuery.maybeOf(context)?.highContrast ?? false;
    final base = Radii.shape(radius);
    final explicitBorder = highContrast || bordered;
    final shape = explicitBorder
        ? base.copyWith(
            side: BorderSide(
              color: highContrast ? colors.outline : colors.cardBorder,
              width: highContrast ? 1.2 : 0.9,
            ),
          )
        : base;
    final resolvedFill = color ?? colors.card;
    final content = Container(
      decoration: ShapeDecoration(
        color: resolvedFill,
        shape: shape,
        shadows: flat ? null : context.tokens.paperShadows,
      ),
      child: CustomPaint(
        foregroundPainter: explicitBorder
            ? null
            : CardEdgePainter(
                shape: base,
                light: colors.isDark
                    ? Colors.white.withValues(alpha: 0.105)
                    : Color.lerp(resolvedFill, colors.cardBorder, 0.28)!,
                shade: colors.isDark
                    ? Colors.white.withValues(alpha: 0.035)
                    : Color.alphaBlend(
                        colors.text.withValues(alpha: 0.095),
                        resolvedFill,
                      ),
              ),
        child: Padding(padding: padding, child: child),
      ),
    );
    final wrapped = onTap == null
        ? content
        : Pressable(
            shape: base,
            pressedScale: 0.985,
            onTap: onTap!,
            child: content,
          );
    return margin == null ? wrapped : Padding(padding: margin!, child: wrapped);
  }
}

/// 可按压面：水滴弹簧按压反馈，按下柔压、抬手由物理弹簧自然回弹。
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.haptic = true,
    this.shape,
    this.radius = 12,
    this.pressedScale = 1,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool haptic;

  /// 墨迹裁剪形状；与父容器保持一致。
  final ShapeBorder? shape;

  /// 未传 `shape` 时使用的超椭圆半径。
  final double radius;

  /// 按下时的轻微收缩；默认不缩放。
  final double pressedScale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> with TickerProviderStateMixin {
  static const Animation<double> _identityScale =
      AlwaysStoppedAnimation<double>(1.0);
  static const Animation<double> _fullOverlay = AlwaysStoppedAnimation<double>(
    1.0,
  );

  bool _pressed = false;
  bool _disableAnimations = false;
  int? _pressPointer;
  Offset _pressPosition = Offset.zero;
  double _contactDepth = 1.0;
  Timer? _pressDelay;
  AnimationController? _controller;
  Animation<double>? _scaleAnimation;

  bool get _usesScale => widget.pressedScale != 1;

  AnimationController _ensureController() {
    final existing = _controller;
    if (existing != null) return existing;
    final controller = _usesScale
        ? AnimationController.unbounded(vsync: this, value: 0.0)
        : AnimationController(vsync: this, duration: Timings.fast);
    controller.addStatusListener(_handleAnimationStatus);
    _controller = controller;
    _syncScaleAnimation();
    return controller;
  }

  void _syncScaleAnimation() {
    final controller = _controller;
    _scaleAnimation = controller == null || !_usesScale
        ? null
        : Tween<double>(
            begin: 1.0,
            end: widget.pressedScale,
          ).animate(controller);
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (!_usesScale &&
        (status == AnimationStatus.dismissed ||
            status == AnimationStatus.completed) &&
        !_pressed &&
        (_controller?.value.abs() ?? 0) < 0.002 &&
        mounted) {
      setState(() {});
    }
  }

  void _setPressed(bool next) {
    if (_pressed == next) return;
    _pressed = next;
    if (_disableAnimations) {
      _controller?.value = next ? 1.0 : 0.0;
      if (mounted) setState(() {});
      return;
    }
    final firstCreate = _controller == null;
    final controller = _ensureController();
    if (_usesScale) {
      controller.animateWith(
        SpringSimulation(
          next ? LiquidSprings.pressContact : LiquidSprings.pressRelease,
          controller.value,
          next ? _contactDepth : 0.0,
          controller.velocity.clamp(-14.0, 14.0),
          snapToEnd: true,
        ),
      );
      if (firstCreate && mounted) setState(() {});
    } else {
      if (next) {
        controller.forward();
        if (mounted) setState(() {});
      } else {
        controller.reverse();
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_disableAnimations && _controller != null && _controller!.isAnimating) {
      _controller!.value = _pressed ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant Pressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.pressedScale != 1) != (widget.pressedScale != 1)) {
      _pressDelay?.cancel();
      _pressPointer = null;
      _pressed = false;
      _controller?.dispose();
      _controller = null;
      _scaleAnimation = null;
    } else if (oldWidget.pressedScale != widget.pressedScale) {
      _syncScaleAnimation();
    }
    if (widget.onTap == null && _pressed) {
      _pressDelay?.cancel();
      _pressPointer = null;
      _setPressed(false);
    }
  }

  // 形变只跟随当前触点。超出点击阈值时结束预览，实际操作仍由手势仲裁决定。
  void _handlePointerDown(PointerDownEvent event) {
    if (_pressPointer != null || event.buttons != kPrimaryButton) return;
    _pressPointer = event.pointer;
    _pressPosition = event.position;
    _contactDepth = event.kind == PointerDeviceKind.mouse ? 0.55 : 1.0;
    _setPressed(true);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _pressPointer) return;
    final limit = computeHitSlop(
      event.kind,
      MediaQuery.gestureSettingsOf(context),
    );
    if ((event.position - _pressPosition).distanceSquared > limit * limit) {
      _handlePointerEnd(event);
    }
  }

  void _handlePointerEnd(PointerEvent event) {
    if (event.pointer != _pressPointer) return;
    _pressPointer = null;
    _setPressed(false);
  }

  void _handleTapDown(TapDownDetails details) {
    _pressDelay?.cancel();
    final inScrollable = Scrollable.maybeOf(context) != null;
    if (inScrollable && widget.pressedScale == 1) {
      _pressDelay = Timer(Timings.press, () {
        if (mounted) _setPressed(true);
      });
    } else {
      _setPressed(true);
    }
  }

  void _handleTapCancel() {
    _pressDelay?.cancel();
    _pressPointer = null;
    _setPressed(false);
  }

  void _handleTapUp(TapUpDetails details) {
    _pressDelay?.cancel();
    _pressPointer = null;
    MotionOrigin.record(details.globalPosition);
    _setPressed(false);
  }

  @override
  void dispose() {
    _pressDelay?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final disable = _disableAnimations;
    final usesScale = _usesScale;
    final enabled = widget.onTap != null;
    final watchPointer = enabled && usesScale;
    final showOverlay =
        enabled &&
        (!usesScale || disable) &&
        (_pressed ||
            (!disable && _controller != null && _controller!.value > 0));
    final CustomPainter? overlayPainter = showOverlay
        ? _ShapeOverlayPainter(
            shape: widget.shape ?? Radii.shape(widget.radius),
            color: colors.text,
            maxAlpha: 0.10,
            progress: disable || _controller == null
                ? _fullOverlay
                : _controller!,
          )
        : null;

    final surface = CustomPaint(
      foregroundPainter: overlayPainter,
      child: widget.child,
    );
    final Widget visual = usesScale
        ? ScaleTransition(
            scale: disable
                ? _identityScale
                : (_scaleAnimation ?? _identityScale),
            child: surface,
          )
        : surface;

    return Semantics(
      button: true,
      enabled: enabled,
      onTap: widget.onTap,
      child: Listener(
        onPointerDown: watchPointer ? _handlePointerDown : null,
        onPointerMove: watchPointer ? _handlePointerMove : null,
        onPointerUp: watchPointer ? _handlePointerEnd : null,
        onPointerCancel: watchPointer ? _handlePointerEnd : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled && !usesScale ? _handleTapDown : null,
          onTapCancel: enabled ? _handleTapCancel : null,
          onTapUp: enabled ? _handleTapUp : null,
          onTap: enabled
              ? () {
                  // 触摸抬起后才算一次点击，滚动列表时不会误触发震动。
                  if (widget.haptic) HapticFeedback.selectionClick();
                  widget.onTap!();
                }
              : null,
          child: visual,
        ),
      ),
    );
  }
}

class _ShapeOverlayPainter extends CustomPainter {
  _ShapeOverlayPainter({
    required this.shape,
    required this.color,
    required this.maxAlpha,
    required this.progress,
  }) : super(repaint: progress);

  final ShapeBorder shape;
  final Color color;
  final double maxAlpha;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = (maxAlpha * progress.value).clamp(0.0, 1.0);
    if (alpha <= 0.001) return;
    canvas.drawPath(
      shape.getOuterPath(Offset.zero & size),
      Paint()..color = color.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(_ShapeOverlayPainter old) =>
      old.shape != shape ||
      old.color != color ||
      old.maxAlpha != maxAlpha ||
      old.progress != progress;
}

/// 数字滚动文本：数值变化时从旧值平滑过渡到新值。
///
/// 仅在视觉上滚动，不改变底层计算；统一启用等宽数字，避免宽度跳动。
class AnimatedNumericText extends StatefulWidget {
  const AnimatedNumericText({
    super.key,
    required this.value,
    required this.formatter,
    this.style,
    this.textAlign,
    this.maxLines = 1,
    this.softWrap = false,
    this.duration = Timings.slow,
    this.curve,
  });

  final num value;
  final String Function(num value) formatter;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final bool softWrap;
  final Duration duration;
  final Curve? curve;

  @override
  State<AnimatedNumericText> createState() => _AnimatedNumericTextState();
}

class _AnimatedNumericTextState extends State<AnimatedNumericText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );
  late double _from = widget.value.toDouble();
  late double _to = widget.value.toDouble();

  /// 当前真正显示的数值：下一次变化从它出发，保证中途改值不跳变。
  double _shown = 0;

  @override
  void initState() {
    super.initState();
    _shown = _to;
  }

  @override
  void didUpdateWidget(covariant AnimatedNumericText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _controller.duration = motionDuration(
      widget.duration,
      disableAnimations: disable,
    );
    setState(() {
      _from = _shown;
      _to = widget.value.toDouble();
    });
    if (disable) {
      _controller.value = 1;
      return;
    }
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 插值按端点精度量化：两端都是整数时只走整数台阶，
  /// 否则小数位不超过终值文本，绝不闪现 `¥179.65` / `0.92h` 这类中间假小数。
  double _quantize(double value) {
    final fromIntegral = _from == _from.roundToDouble();
    final toIntegral = _to == _to.roundToDouble();
    if (fromIntegral && toIntegral) return value.roundToDouble();
    final text = widget.formatter(_to);
    final match = RegExp(r'\.(\d+)').firstMatch(text);
    final decimals = (match?.group(1)?.length ?? 0).clamp(0, 6);
    if (decimals <= 0) return value.roundToDouble();
    var factor = 1.0;
    for (var i = 0; i < decimals; i++) {
      factor *= 10;
    }
    return (value * factor).round() / factor;
  }

  @override
  Widget build(BuildContext context) {
    final resolvedStyle = (widget.style ?? DefaultTextStyle.of(context).style)
        .copyWith(fontFeatures: tabularFigures);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        final t = (widget.curve ?? LiquidSprings.smoothCurve).transform(
          _controller.value,
        );
        final raw = _from + (_to - _from) * t;
        _shown = _controller.isAnimating ? raw : _to;
        final value = disable ? _to : _quantize(_shown);
        return Text(
          widget.formatter(value),
          textAlign: widget.textAlign,
          maxLines: widget.maxLines,
          softWrap: widget.softWrap,
          style: resolvedStyle,
        );
      },
    );
  }
}

/// 逐位滚轮数字文本：仅对发生变化的数字位做纵向滑动过渡，符号位保持静止。
///
/// 适用于计时读数等高频跳动数值；系统或应用关闭动效时直接退化为普通 `Text`。
class RollingDigitsText extends StatefulWidget {
  const RollingDigitsText({
    super.key,
    required this.text,
    required this.style,
    this.ascending = true,
    this.duration = Timings.fast,
  });

  final String text;
  final TextStyle style;
  final bool ascending;
  final Duration duration;

  @override
  State<RollingDigitsText> createState() => _RollingDigitsTextState();
}

class _RollingDigitsTextState extends State<RollingDigitsText> {
  static final RegExp _digitPattern = RegExp(r'^[0-9]$');

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final resolvedStyle = widget.style.copyWith(fontFeatures: tabularFigures);
    if (disable) {
      return Text(widget.text, maxLines: 1, style: resolvedStyle);
    }

    final chars = widget.text.split('');
    final direction = widget.ascending ? 1.0 : -1.0;
    final duration = motionDuration(widget.duration, disableAnimations: false);

    return Semantics(
      label: widget.text,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          for (var index = 0; index < chars.length; index++)
            _buildSlot(
              char: chars[index],
              slotKey: chars.length - 1 - index,
              style: resolvedStyle,
              direction: direction,
              duration: duration,
            ),
        ],
      ),
    );
  }

  Widget _buildSlot({
    required String char,
    required int slotKey,
    required TextStyle style,
    required double direction,
    required Duration duration,
  }) {
    if (!_digitPattern.hasMatch(char)) {
      return Text(
        char,
        key: ValueKey('sep-$slotKey-$char'),
        maxLines: 1,
        style: style,
      );
    }
    return ClipRect(
      key: ValueKey('slot-$slotKey'),
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: Curves2.out,
        switchOutCurve: Curves2.out,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          alignment: Alignment.center,
          children: [...previousChildren, ?currentChild],
        ),
        transitionBuilder: (child, animation) {
          final isIncoming = child.key == ValueKey('d-$slotKey-$char');
          final offsetTween = isIncoming
              ? Tween<Offset>(
                  begin: Offset(0, 0.58 * direction),
                  end: Offset.zero,
                )
              : Tween<Offset>(
                  begin: Offset(0, -0.58 * direction),
                  end: Offset.zero,
                );
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: offsetTween.animate(animation),
              child: child,
            ),
          );
        },
        child: Text(
          char,
          key: ValueKey('d-$slotKey-$char'),
          maxLines: 1,
          style: style,
        ),
      ),
    );
  }
}

/// 主按钮：液态全圆胶囊主操作钮 + 镜面高光棱边 + 水滴弹簧按压。
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.danger = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool danger;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (PrismUiScope.availableOf(context) && !danger && onPressed != null) {
      final btn = pu.FilledButton(
        onPressed: onPressed,
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: Gaps.sm),
            ],
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      );
      return expand ? SizedBox(width: double.infinity, child: btn) : btn;
    }
    final scheme = Theme.of(context).colorScheme;
    final bg = danger ? colors.expense : colors.primary;
    final fg = danger ? scheme.onError : colors.onPrimary;
    final shape = Radii.pillShape;
    final button = Opacity(
      opacity: onPressed == null ? 0.42 : 1,
      child: Pressable(
        onTap: onPressed,
        shape: shape,
        pressedScale: 0.96,
        child: CustomPaint(
          foregroundPainter: LiquidSpecularRimPainter(
            shape: shape,
            isDark: true,
            strokeWidth: 0.75,
            intensity: 0.36,
          ),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: Gaps.xl),
            decoration: ShapeDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(bg, Colors.white, colors.isDark ? 0.09 : 0.11)!,
                  bg,
                  Color.lerp(bg, Colors.black, colors.isDark ? 0.06 : 0.04)!,
                ],
                stops: const [0.0, 0.55, 1.0],
              ),
              shape: shape,
              shadows: onPressed == null
                  ? null
                  : [
                      BoxShadow(
                        color: bg.withValues(
                          alpha: colors.isDark ? 0.22 : 0.16,
                        ),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: colors.isDark ? 0.24 : 0.05,
                        ),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: fg),
                  const SizedBox(width: Gaps.sm),
                ],
                if (expand)
                  Flexible(
                    fit: FlexFit.loose,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: fg,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0,
                      ),
                    ),
                  )
                else
                  Text(
                    label,
                    style: TextStyle(
                      color: fg,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// 次级按钮：轻透磨砂全圆胶囊按钮 + 镜面高光棱边。
class GhostButton extends StatelessWidget {
  const GhostButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.danger = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool danger;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (PrismUiScope.availableOf(context) && !danger && onPressed != null) {
      final btn = pu.OutlinedButton(
        onPressed: onPressed,
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: Gaps.sm),
            ],
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      );
      return expand ? SizedBox(width: double.infinity, child: btn) : btn;
    }
    final fg = danger ? colors.expense : colors.text;
    final bg = danger ? colors.expenseSoft : colors.block;
    final shape = Radii.pillShape;
    final button = Opacity(
      opacity: onPressed == null ? 0.42 : 1,
      child: Pressable(
        onTap: onPressed,
        shape: shape,
        pressedScale: 0.965,
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
          decoration: ShapeDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(bg, Colors.white, colors.isDark ? 0.03 : 0.35)!,
                bg,
              ],
            ),
            shape: shape.copyWith(
              side: BorderSide(
                color: danger
                    ? colors.expense.withValues(alpha: 0.20)
                    : colors.cardBorder,
                width: 0.75,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: 6),
              ],
              if (expand)
                Flexible(
                  fit: FlexFit.loose,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              else
                Text(
                  label,
                  style: TextStyle(
                    color: fg,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// 顶栏悬浮液态玻璃胶囊表面。
class HeaderGlassSurface extends StatelessWidget {
  const HeaderGlassSurface({
    super.key,
    required this.child,
    this.height = 36,
    this.radius = Radii.pill,
    this.padding = EdgeInsets.zero,
    this.selected = false,
    this.bright = false,
    this.interactive = false,
  });

  final Widget child;
  final double height;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool selected;
  final bool bright;
  final bool interactive;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      height: height,
      radius: radius,
      padding: padding,
      selected: selected,
      bright: bright,
      interactive: interactive,
      child: child,
    );
  }
}

/// 顶栏悬浮圆形液态玻璃按钮：支持水滴膨胀倾斜与手指光晕追踪。
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.selected = false,
    this.iconSize = 18,
    this.size = 44,
    this.radius = Radii.pill,
    this.bright = true,
    this.iconOffset = Offset.zero,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool selected;
  final double iconSize;
  final double size;
  final double radius;
  final bool bright;
  final Offset iconOffset;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    Widget iconWidget = Icon(
      icon,
      size: iconSize,
      color: selected ? colors.primary : colors.text,
    );
    if (iconOffset != Offset.zero) {
      iconWidget = Transform.translate(offset: iconOffset, child: iconWidget);
    }
    final content = HeaderGlassSurface(
      height: size,
      radius: radius,
      selected: selected,
      bright: bright,
      interactive: onTap != null,
      child: SizedBox(width: size, height: size, child: iconWidget),
    );
    final button = Pressable(
      onTap: onTap,
      shape: radius >= Radii.pill ? Radii.pillShape : Radii.shape(radius),
      pressedScale: 0.96,
      child: content,
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// 融合式液态玻璃按钮组：多枚图标共居一枚悬浮玻璃胶囊，如 `[🔍  ✓]`。
class GlassActionGroup extends StatelessWidget {
  const GlassActionGroup({super.key, required this.children, this.height = 44});

  final List<Widget> children;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LiquidGlassSurface(
      height: height,
      radius: Radii.pill,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      interactive: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Container(
                width: 0.8,
                height: 18,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                color: colors.text.withValues(
                  alpha: colors.isDark ? 0.14 : 0.09,
                ),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// 融合胶囊内部单枚图标动作。
class GlassGroupIconAction extends StatelessWidget {
  const GlassGroupIconAction({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.selected = false,
    this.iconSize = 20,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool selected;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final item = Pressable(
      onTap: onTap,
      shape: Radii.pillShape,
      pressedScale: 0.96,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Icon(
          icon,
          size: iconSize,
          color: selected ? colors.primary : colors.text,
        ),
      ),
    );
    return tooltip == null ? item : Tooltip(message: tooltip!, child: item);
  }
}

/// 顶栏图标按钮的语义别名，保留既有调用点。
class BarActionButton extends StatelessWidget {
  const BarActionButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.selected = false,
    this.iconSize = 20,
    this.size = 44,
    this.radius = Radii.pill,
    this.bright = true,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool selected;
  final double iconSize;
  final double size;
  final double radius;
  final bool bright;

  @override
  Widget build(BuildContext context) {
    return GlassIconButton(
      icon: icon,
      onTap: onTap,
      tooltip: tooltip,
      selected: selected,
      iconSize: iconSize,
      size: size,
      radius: radius,
      bright: bright,
    );
  }
}

/// 撤销条：液态玻璃胶囊浮条，6 秒后自动消失。
class UndoBar extends StatefulWidget {
  const UndoBar({
    super.key,
    required this.message,
    required this.onUndo,
    this.seconds = 6,
  });

  final String message;
  final VoidCallback onUndo;
  final int seconds;

  @override
  State<UndoBar> createState() => _UndoBarState();
}

class _UndoBarState extends State<UndoBar> with SingleTickerProviderStateMixin {
  late final AnimationController _countdown = AnimationController(
    vsync: this,
    duration: Duration(seconds: widget.seconds),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable) {
      _countdown.stop();
      return;
    }
    if (!_started) {
      _started = true;
      _countdown.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(covariant UndoBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seconds != widget.seconds) {
      _countdown.duration = Duration(seconds: widget.seconds);
    }
    if (oldWidget.message != widget.message) {
      final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (!disable) {
        _countdown.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _countdown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final highContrast = MediaQuery.maybeOf(context)?.highContrast ?? false;
    final shape = Radii.pillShape;
    final barContent = SizedBox(
      height: 50,
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: Gaps.lg, right: 6),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      widget.message,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: colors.text,
                      ),
                    ),
                  ),
                ),
                Pressable(
                  onTap: widget.onUndo,
                  shape: Radii.pillShape,
                  pressedScale: 0.94,
                  child: SizedBox(
                    width: 64,
                    height: 48,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: ShapeDecoration(
                          color: colors.primaryContainer,
                          shape: Radii.pillShape,
                        ),
                        child: Text(
                          '撤销',
                          style: TextStyle(
                            color: colors.onPrimaryContainer,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!disable && widget.seconds > 0)
            Positioned(
              left: 16,
              right: 16,
              bottom: 0,
              height: 2.5,
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _countdown,
                  builder: (context, child) {
                    final remain = (1.0 - _countdown.value).clamp(0.0, 1.0);
                    return FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: remain,
                      child: child,
                    );
                  },
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: colors.primary.withValues(alpha: 0.80),
                      shape: Radii.pillShape,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    final undoFill = AppGlassTokens.overlayFill(
      colors,
      highContrast: highContrast,
    );
    final undoBody = DecoratedBox(
      decoration: ShapeDecoration(color: undoFill, shape: shape),
      child: barContent,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: shape.copyWith(
            side: BorderSide(
              color: AppGlassTokens.outerStroke(
                colors,
                highContrast: highContrast,
              ),
              width: 0.8,
            ),
          ),
          shadows: context.floatingShadows,
        ),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: shape),
          child: CustomPaint(
            foregroundPainter: highContrast
                ? null
                : LiquidSpecularRimPainter(
                    shape: shape,
                    isDark: colors.isDark,
                    strokeWidth: 1.0,
                  ),
            child: undoBody,
          ),
        ),
      ),
    );
  }
}

/// 设置/导航行。
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.leading,
    this.onTap,
    this.showChevron = false,
    this.danger = false,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? leading;
  final VoidCallback? onTap;
  final bool showChevron;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final row = Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: 10),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: Gaps.md)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.33,
                    fontWeight: FontWeight.w500,
                    color: danger ? colors.expense : colors.text,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.38,
                      color: colors.text2,
                    ),
                  ),
                ],
              ],
            ),
          ),
          ?trailing,
          if (showChevron)
            Icon(
              Icons.chevron_right_rounded,
              size: 19,
              color: colors.text3.withValues(alpha: 0.72),
            ),
        ],
      ),
    );
    return onTap == null ? row : Pressable(onTap: onTap, child: row);
  }
}

/// 弹层标题栏的轻量文本动作，避免依赖 Material splash。
class TextActionButton extends StatelessWidget {
  const TextActionButton({super.key, required this.label, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      child: Pressable(
        onTap: onPressed,
        shape: Radii.pillShape,
        pressedScale: 0.94,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: onPressed == null ? colors.text3 : colors.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 液态玻璃分段控件：可点可滑，滑块随手势带速度拉伸与色散折射。
class Segmented<T> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.values,
    required this.selected,
    required this.onChanged,
    required this.labelOf,
    this.accentActive = false,
  });

  final List<T> values;
  final T selected;
  final ValueChanged<T> onChanged;
  final String Function(T) labelOf;
  final bool accentActive;

  static const double _height = 36.0;
  static const double _inset = 3.0;

  void _selectIndex(int index) {
    if (index < 0 || index >= values.length) return;
    final next = values[index];
    if (next == selected) return;
    HapticFeedback.selectionClick();
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final count = values.length;
    if (count == 0) return const SizedBox.shrink();
    if (PrismUiScope.availableOf(context)) {
      return pu.SegmentedControl<T>(
        segments: [for (final value in values) (value, labelOf(value))],
        value: selected,
        onChanged: onChanged,
      );
    }
    final selectedIndex = values.indexOf(selected).clamp(0, count - 1);
    final trackColor = colors.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFF767680).withValues(alpha: 0.11);
    final thumbColor = accentActive
        ? colors.primary
        : (colors.isDark ? const Color(0xFF393B47) : Colors.white);

    return ClipPath(
      clipper: const ShapeBorderClipper(shape: Radii.pillShape),
      child: Container(
        height: _height,
        decoration: ShapeDecoration(color: trackColor, shape: Radii.pillShape),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.hasBoundedWidth
                ? constraints.maxWidth
                : count * 92.0 + _inset * 2;
            final rawInner = maxWidth - _inset * 2;
            final innerWidth = rawInner > 0.0 ? rawInner : 0.0;
            final segmentWidth = innerWidth / count;
            final thumbLeft = _inset + selectedIndex * segmentWidth;

            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragUpdate: (details) {
                if (segmentWidth <= 0) return;
                final dx = details.localPosition.dx - _inset;
                final idx = (dx / segmentWidth).floor().clamp(0, count - 1);
                _selectIndex(idx);
              },
              child: Stack(
                children: [
                  AnimatedPositioned(
                    duration: motionDuration(
                      Timings.base,
                      disableAnimations: disable,
                    ),
                    curve: Curves2.out,
                    left: thumbLeft,
                    top: _inset,
                    width: segmentWidth,
                    height: _height - _inset * 2,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: thumbColor,
                          shape: Radii.pillShape,
                          shadows: accentActive
                              ? [
                                  BoxShadow(
                                    color: colors.primary.withValues(
                                      alpha: colors.isDark ? 0.30 : 0.22,
                                    ),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                              : [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: colors.isDark ? 0.28 : 0.08,
                                    ),
                                    blurRadius: 6,
                                    offset: const Offset(0, 1.5),
                                  ),
                                ],
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: _inset),
                      child: Row(
                        children: [
                          for (var i = 0; i < count; i++)
                            Expanded(
                              child: Semantics(
                                button: true,
                                selected: i == selectedIndex,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _selectIndex(i),
                                  child: Center(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      child: AnimatedDefaultTextStyle(
                                        duration: motionDuration(
                                          Timings.micro,
                                          disableAnimations: disable,
                                        ),
                                        curve: Curves2.out,
                                        style: DefaultTextStyle.of(context)
                                            .style
                                            .copyWith(
                                              fontSize: 13,
                                              fontWeight: i == selectedIndex
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              color: i == selectedIndex
                                                  ? (accentActive
                                                        ? colors.onPrimary
                                                        : colors.text)
                                                  : colors.text2,
                                            ),
                                        child: Text(
                                          labelOf(values[i]),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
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
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 彩色超椭圆图标微标：以轻微渐变区分分类与功能。

/// 页面画布使用系统分组背景色，为悬浮材质提供稳定对比。
class AppPageBackground extends StatelessWidget {
  const AppPageBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => StatusBarScope(
    child: DecoratedBox(
      decoration: BoxDecoration(color: context.colors.page),
      child: child,
    ),
  );
}

/// 液态玻璃拨动开关行：直接驱动 `fluid_glass` 的 [LiquidToggle]，
/// 既获得拉丝果冻折射手感，又彻底避免 `SwitchListTile` 嵌套装饰容器断言。
class LiquidSwitchRow extends StatelessWidget {
  const LiquidSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    this.onDisabledTap,
    this.leading,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onDisabledTap;
  final Widget? leading;

  static void _noopToggle(bool _) {}

  static const ColorFilter _identityColorFilter = ColorFilter.matrix(<double>[
    1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);

  static const ColorFilter _desaturatedColorFilter = ColorFilter.matrix(
    <double>[
      0.2126,
      0.7152,
      0.0722,
      0,
      0,
      0.2126,
      0.7152,
      0.0722,
      0,
      0,
      0.2126,
      0.7152,
      0.0722,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ],
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final backdrop = AppBackdropScope.of(context);
    final enabled = onChanged != null;
    final rowBody = Opacity(
      opacity: enabled ? 1 : 0.48,
      child: Container(
        constraints: const BoxConstraints(minHeight: 58),
        padding: const EdgeInsets.symmetric(horizontal: Gaps.lg, vertical: 10),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: Gaps.md)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.33,
                      fontWeight: FontWeight.w500,
                      color: colors.text,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.38,
                        color: colors.text2,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: Gaps.sm),
            // 禁用时保持 LiquidToggle 树结构稳定并通过去饱和滤镜清晰呈现未生效状态，
            // 避免切换浅/深色模式时拨块重挂载或误让人以为仍在生效。
            Semantics(
              toggled: value,
              enabled: enabled,
              label: title,
              child: IgnorePointer(
                ignoring: !enabled,
                child: ExcludeSemantics(
                  excluding: !enabled,
                  child: PrismUiScope.availableOf(context)
                      ? pu.Switch(
                          value: value,
                          onChanged: enabled ? onChanged : null,
                          semanticLabel: title,
                        )
                      : ColorFiltered(
                          colorFilter: enabled
                              ? _identityColorFilter
                              : _desaturatedColorFilter,
                          child: LiquidToggle(
                            selected: value,
                            onSelect: enabled ? onChanged : _noopToggle,
                            backdrop: backdrop,
                            semanticLabel: title,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Pressable(
      onTap: enabled ? () => onChanged!(!value) : onDisabledTap,
      haptic: enabled,
      child: rowBody,
    );
  }
}

/// 分组区标题：置于分组卡片外部上方，克制留白建立节奏。
class SectionHeading extends StatelessWidget {
  const SectionHeading({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final headingStyle = PrismUiScope.availableOf(context)
        ? pu.AppTextStyle.caption1.of(context).copyWith(color: colors.text3)
        : TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: colors.text3,
            letterSpacing: 0,
          );
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: headingStyle,
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: Gaps.sm), trailing!],
        ],
      ),
    );
  }
}

/// 共享的月份切换胶囊，工时页与账本页顶栏统一使用。
class MonthSwitchPill extends StatelessWidget {
  const MonthSwitchPill({
    super.key,
    required this.month,
    required this.onChanged,
    required this.onPick,
    this.embedded = false,
  });

  final String month;
  final ValueChanged<String> onChanged;
  final VoidCallback onPick;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final parsed = parseMonthKey(month);
    final compact =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.15;
    final currentYear = DateTime.now().year;
    final label = parsed == null
        ? formatMonthLabel(month)
        : (compact || parsed.year == currentYear)
        ? '${parsed.month}月'
        : '${parsed.year}年${parsed.month}月';
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _MonthArrowButton(
          icon: Icons.chevron_left_rounded,
          label: '上个月',
          onTap: () {
            final next = shiftMonth(month, -1);
            if (parseMonthKey(next) != null) onChanged(next);
          },
        ),
        Pressable(
          onTap: onPick,
          shape: Radii.pillShape,
          pressedScale: 0.98,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: SizedBox(
              height: 44,
              child: Center(
                child: AnimatedMonthLabel(
                  label: label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.text,
                    fontFeatures: tabularFigures,
                  ),
                ),
              ),
            ),
          ),
        ),
        _MonthArrowButton(
          icon: Icons.chevron_right_rounded,
          label: '下个月',
          onTap: () {
            final next = shiftMonth(month, 1);
            if (parseMonthKey(next) != null) onChanged(next);
          },
        ),
      ],
    );
    if (embedded) {
      return SizedBox(height: 44, child: content);
    }
    return HeaderGlassSurface(
      height: 44,
      radius: Radii.pill,
      bright: true,
      interactive: true,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: content,
    );
  }
}

class _MonthArrowButton extends StatelessWidget {
  const _MonthArrowButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        shape: Radii.pillShape,
        pressedScale: 0.96,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, size: 17, color: context.colors.text2),
        ),
      ),
    );
  }
}

/// AnimatedSize 在布局期间启动零时长动画会再次触发布局。关闭动效时直接排版。
class MotionSize extends StatelessWidget {
  const MotionSize({
    super.key,
    required this.duration,
    required this.child,
    this.curve = Curves2.out,
    this.alignment = Alignment.topCenter,
  });

  final Duration duration;
  final Widget child;
  final Curve curve;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    if (duration == Duration.zero) return child;
    return AnimatedSize(
      duration: duration,
      curve: curve,
      alignment: alignment,
      child: child,
    );
  }
}

/// 月份文本切换：旧月份淡出上移，新月份淡入落定。
class AnimatedMonthLabel extends StatefulWidget {
  const AnimatedMonthLabel({
    super.key,
    required this.label,
    required this.style,
    this.alignment = Alignment.centerLeft,
    this.textAlign = TextAlign.start,
  });

  final String label;
  final TextStyle style;
  final Alignment alignment;
  final TextAlign textAlign;

  @override
  State<AnimatedMonthLabel> createState() => _AnimatedMonthLabelState();
}

/// 两段式月份切换：**同一时刻只有一份文案在场**。
///
/// 旧文案在前 45% 内淡出，新文案在后 55% 才淡入；宽度变化交给
/// [AnimatedSize]，因此「12月」与「2027年1月」绝不会同时可见、互相重叠。
class _AnimatedMonthLabelState extends State<AnimatedMonthLabel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Timings.base,
    value: 1,
  );
  late String _current = widget.label;
  String? _previous;

  static const double _split = 0.45;

  @override
  void didUpdateWidget(covariant AnimatedMonthLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.label == widget.label) return;
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable) {
      setState(() {
        _previous = null;
        _current = widget.label;
      });
      _controller.value = 1;
      return;
    }
    // 动画进行中再次变化：以当前真正显示的文案作为旧文案，避免跳变。
    setState(() {
      _previous = _controller.value < _split ? _previous ?? _current : _current;
      _current = widget.label;
    });
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return MotionSize(
      duration: motionDuration(Timings.base, disableAnimations: disable),
      curve: Curves2.out,
      alignment: widget.alignment,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          final showingPrevious = !disable && _previous != null && t < _split;
          final opacity = showingPrevious
              ? (1 - t / _split).clamp(0.0, 1.0)
              : ((t - _split) / (1 - _split)).clamp(0.0, 1.0);
          final text = showingPrevious ? _previous! : _current;
          return Opacity(
            opacity: disable ? 1 : opacity,
            child: Text(
              text,
              key: ValueKey(showingPrevious ? 'prev-$text' : 'cur-$text'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: widget.textAlign,
              style: widget.style,
            ),
          );
        },
      ),
    );
  }
}

/// 入场动效：从下方轻推入位 + 淡入。
///
/// 只用于页面首次成形时的「主视觉区块」——错峰 0 / 70 / 140ms 让三层信息
/// 依次落定，而不是整页一起出现。滚动、切 Tab 回来都不重播（由 State 保活
/// 保证），所以它不是装饰性循环动画。系统「移除动画」时直接给终态。
class RevealOnMount extends StatefulWidget {
  const RevealOnMount({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    // R06：UI 动效总长必须 < 300ms。三段错峰 0/80/180 + 250 = 430ms 属位置
    // 落位，按动效纪律第 6 条走弹簧，只约束透明度不再卡死总时长。
    this.duration = Timings.base,
    this.offset = 14,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;

  /// 起始纵向偏移（逻辑像素）。
  final double offset;

  @override
  State<RevealOnMount> createState() => _RevealOnMountState();
}

class _RevealOnMountState extends State<RevealOnMount>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  // 透明度与位移必须拆成两条曲线：弹簧曲线尾部会过冲 > 1.0，
  // 直接喂给 FadeTransition 会触发 opacity <= 1.0 断言。
  late final CurvedAnimation _fadeCurve = CurvedAnimation(
    parent: _controller,
    curve: Curves2.out,
  );
  late final CurvedAnimation _slideCurve = CurvedAnimation(
    parent: _controller,
    curve: LiquidSprings.snappyCurve,
  );
  Timer? _startTimer;

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 读 MediaQuery 而不是 platformDispatcher：应用内的「减少动效」会被
    // main.dart 合成进 MediaQuery.disableAnimations，只读系统开关会漏掉它。
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disable) {
      _started = true;
      _startTimer?.cancel();
      _controller.value = 1;
      return;
    }
    if (_started) return;
    _started = true;
    if (widget.delay == Duration.zero) {
      _controller.forward();
      return;
    }
    _startTimer = Timer(widget.delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _startTimer?.cancel();
    _fadeCurve.dispose();
    _slideCurve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fadeCurve,
      child: AnimatedBuilder(
        animation: _slideCurve,
        builder: (context, child) {
          final dy = widget.offset * (1 - _slideCurve.value);
          return Transform.translate(
            offset: dy.abs() < 0.05 ? Offset.zero : Offset(0, dy),
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// 隔离态下用户仍可能点开写入口；统一给出可操作提示，而不是静默失败。
void showArchiveReadOnlyMessage(BuildContext context) {
  AppToast.show(
    context,
    '存档损坏，当前为只读，请到「我的 → 数据与备份」导入备份',
    tone: AppToastTone.warning,
    duration: const Duration(seconds: 3),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.description,
    this.action,
  });

  final String title;
  final String? description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Gaps.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: ShapeDecoration(
                color: colors.primaryContainer.withValues(
                  alpha: colors.isDark ? 0.48 : 0.72,
                ),
                shape: Radii.shape(Radii.lg),
              ),
              child: Icon(Icons.inbox_rounded, size: 30, color: colors.primary),
            ),
            const SizedBox(height: Gaps.lg),
            Text(
              title,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: colors.text,
              ),
            ),
            if (description != null) ...[
              const SizedBox(height: 6),
              Text(
                description!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: colors.text2,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: Gaps.lg), action!],
          ],
        ),
      ),
    );
  }
}

/// 数字输入（工时/金额/时薪共用）。
class NumberField extends StatefulWidget {
  const NumberField({
    super.key,
    required this.controller,
    this.hintText,
    this.suffixText,
    this.autofocus = false,
    this.focusNode,
    this.onSubmitted,
    this.allowDecimal = true,
    this.fontSize = 22,
    this.textAlign = TextAlign.start,
  });

  final TextEditingController controller;
  final String? hintText;
  final String? suffixText;
  final bool autofocus;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final bool allowDecimal;
  final double fontSize;
  final TextAlign textAlign;

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = Radii.shape(Radii.md);
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: Stack(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: ShapeDecoration(color: colors.block, shape: shape),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: widget.controller,
                    focusNode: widget.focusNode,
                    autofocus: widget.autofocus,
                    onSubmitted: widget.onSubmitted,
                    textAlign: widget.textAlign,
                    keyboardType: TextInputType.numberWithOptions(
                      decimal: widget.allowDecimal,
                    ),
                    inputFormatters: [
                      if (widget.allowDecimal)
                        TextInputFormatter.withFunction((oldValue, newValue) {
                          final raw = newValue.text;
                          final text = raw.replaceAll(RegExp(r'[,\s，]'), '');
                          if (text.isEmpty) {
                            return newValue.copyWith(
                              text: '',
                              selection: const TextSelection.collapsed(
                                offset: 0,
                              ),
                            );
                          }
                          // 多个小数点仍然视为非法输入，保持原值；
                          // 逗号/空格则是粘贴格式，清洗后继续校验。
                          if ('.'.allMatches(text).length > 1) return oldValue;
                          final match = RegExp(r'^(\d*)(?:\.(\d*))?$')
                              .firstMatch(text);
                          if (match == null) return oldValue;
                          final integerPart = match.group(1) ?? '';
                          final decimalPart = match.group(2);
                          final cappedInteger = integerPart.length > 9
                              ? integerPart.substring(0, 9)
                              : integerPart;
                          final cappedDecimal = decimalPart == null
                              ? null
                              : (decimalPart.length > 2
                                    ? decimalPart.substring(0, 2)
                                    : decimalPart);
                          final cleaned = cappedDecimal == null
                              ? cappedInteger
                              : '$cappedInteger.$cappedDecimal';
                          if (cleaned == raw) return newValue;
                          return newValue.copyWith(
                            text: cleaned,
                            selection: TextSelection.collapsed(
                              offset: cleaned.length,
                            ),
                          );
                        })
                      else
                        FilteringTextInputFormatter.digitsOnly,
                    ],
                    autocorrect: false,
                    enableSuggestions: false,
                    style: TextStyle(
                      fontSize: widget.fontSize,
                      fontWeight: FontWeight.w600,
                      color: colors.text,
                      letterSpacing: 0,
                      fontFeatures: tabularFigures,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      hintText: widget.hintText,
                      hintStyle: TextStyle(
                        fontSize: widget.fontSize,
                        color: colors.text3,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                if (widget.suffixText != null)
                  Text(
                    widget.suffixText!,
                    style: TextStyle(fontSize: 13, color: colors.text2),
                  ),
              ],
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: motionDuration(
                  Timings.micro,
                  disableAnimations: disable,
                ),
                curve: Curves2.out,
                decoration: ShapeDecoration(
                  shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(Radii.md),
                    side: BorderSide(
                      color: _focused ? colors.primary : Colors.transparent,
                      width: 1.6,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
