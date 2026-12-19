/// FlClash 风格液态玻璃居中确认弹窗：高质感纯净卡片面、镜面高光描边、来源生长动效、全圆胶囊双钮。
library;

import 'package:flutter/material.dart';
import 'package:prism_ui/prism_ui.dart' as pu;

import '../core/motion.dart';
import '../core/motion_origin.dart';
import '../core/theme_tokens.dart';
import 'prism_scope.dart';
import 'widgets.dart';

Future<bool?> showConfirmDialog(
  BuildContext context, {
  required String title,
  String? description,
  String confirmLabel = '确定',
  String cancelLabel = '取消',
  bool danger = false,
}) {
  if (PrismUiScope.availableOf(context)) {
    return pu.showFloatingDialog<bool>(
      context: context,
      child: Builder(
        builder: (dialogContext) => pu.AlertDialog(
          title: title,
          destructive: danger,
          actions: [
            pu.TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(cancelLabel),
            ),
            pu.TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(confirmLabel),
            ),
          ],
          child: description == null ? null : Text(description),
        ),
      ),
    );
  }
  final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  // 仅在弹窗打开前消费一次来源坐标，避免 pageBuilder 重建把 origin 清空导致回弹错位。
  final dialogOrigin = MotionOrigin.consumeRecent();
  var popped = false;

  return showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭弹窗',
    barrierColor: Colors.transparent,
    transitionDuration: motionDuration(
      Timings.toast,
      disableAnimations: disable,
    ),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      final colors = dialogContext.colors;
      final isDark = colors.isDark;
      final highContrast =
          MediaQuery.maybeOf(dialogContext)?.highContrast ?? false;
      final confirmBackground = danger ? colors.expense : colors.primary;
      final confirmForeground = danger ? Colors.white : colors.onPrimary;
      final dialogShape = Radii.shape(Radii.alert);
      final outerStroke = AppGlassTokens.outerStroke(
        colors,
        highContrast: highContrast,
      );
      final surfaceColor = AppGlassTokens.overlayFill(
        colors,
        highContrast: highContrast,
      );
      final scrimOpacity = animation.drive(
        CurveTween(curve: const Interval(0, 0.45, curve: Curves2.out)),
      );
      // 透明度严格走 Curves2.out 无过冲，弹簧只用于缩放与位移。
      final dialogOpacity = disable
          ? const AlwaysStoppedAnimation<double>(1.0)
          : animation.drive(
              CurveTween(curve: const Interval(0, 0.48, curve: Curves2.out)),
            );
      final screen = MediaQuery.sizeOf(dialogContext);
      final screenCenter = Offset(screen.width / 2, screen.height / 2);

      void closeWith(bool result) {
        if (popped) return;
        if (ModalRoute.of(dialogContext)?.isCurrent != true) return;
        popped = true;
        Navigator.of(dialogContext).pop(result);
      }

      return Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: FadeTransition(
                opacity: scrimOpacity,
                child: ColoredBox(
                  key: const ValueKey('dialog-scrim'),
                  color: Colors.black.withValues(alpha: isDark ? 0.56 : 0.30),
                ),
              ),
            ),
          ),
          Center(
            child: FadeTransition(
              opacity: dialogOpacity,
              child: AnimatedBuilder(
                animation: animation,
                builder: (context, child) {
                  final reversing = animation.status == AnimationStatus.reverse;
                  Widget content = child!;
                  if (!disable) {
                    final entering = !reversing;
                    final springProgress = FlClashSprings.alertCurve.transform(
                      animation.value,
                    );
                    final progress = springProgress.clamp(0.0, 1.0);
                    if (dialogOrigin == null) {
                      final scale = entering
                          ? FlClashSprings.alertEntryScale -
                                (FlClashSprings.alertEntryScale - 1.0) *
                                    springProgress
                          : 1.0;
                      content = Transform.scale(scale: scale, child: content);
                    } else {
                      final travel =
                          (dialogOrigin - screenCenter) * (1 - progress) * 0.78;
                      content = Transform.translate(
                        offset: travel,
                        child: Transform.scale(
                          scale: 0.86 + 0.14 * progress,
                          child: content,
                        ),
                      );
                    }
                  }
                  return IgnorePointer(ignoring: reversing, child: content);
                },
                child: RepaintBoundary(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 34),
                    child: Material(
                      type: MaterialType.transparency,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 294,
                          maxHeight: screen.height * 0.72,
                        ),
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: dialogShape.copyWith(
                              side: BorderSide(color: outerStroke, width: 0.75),
                            ),
                            shadows: dialogContext.floatingShadows,
                          ),
                          child: ClipPath(
                            clipper: ShapeBorderClipper(shape: dialogShape),
                            child: CustomPaint(
                              foregroundPainter: highContrast
                                  ? null
                                  : LiquidSpecularRimPainter(
                                      shape: dialogShape,
                                      isDark: isDark,
                                      strokeWidth: 1.1,
                                    ),
                              child: DecoratedBox(
                                decoration: ShapeDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Color.lerp(
                                        surfaceColor,
                                        Colors.white,
                                        isDark ? 0.05 : 0.14,
                                      )!,
                                      surfaceColor,
                                    ],
                                  ),
                                  shape: dialogShape,
                                ),
                                child: SingleChildScrollView(
                                  padding: const EdgeInsets.fromLTRB(
                                    22,
                                    22,
                                    22,
                                    18,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        textAlign: TextAlign.left,
                                        style: TextStyle(
                                          fontSize: 17,
                                          height: 1.32,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 0,
                                          color: colors.text,
                                        ),
                                      ),
                                      if (description != null) ...[
                                        const SizedBox(height: 8),
                                        Text(
                                          description,
                                          textAlign: TextAlign.left,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            height: 1.46,
                                            color: colors.text2,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 20),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: _DialogButton(
                                              label: cancelLabel,
                                              background: colors.block,
                                              foreground: colors.text,
                                              onTap: () => closeWith(false),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: _DialogButton(
                                              label: confirmLabel,
                                              background: confirmBackground,
                                              foreground: confirmForeground,
                                              bold: true,
                                              onTap: () => closeWith(true),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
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
            ),
          ),
        ],
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return child;
    },
  );
}

class _DialogButton extends StatelessWidget {
  const _DialogButton({
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
    this.bold = false,
  });

  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final shape = Radii.pillShape;
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        shape: shape,
        pressedScale: 0.94,
        child: Container(
          width: double.infinity,
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: ShapeDecoration(color: background, shape: shape),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
                color: foreground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
