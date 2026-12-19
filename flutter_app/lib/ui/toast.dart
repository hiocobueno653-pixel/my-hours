/// 全站轻量胶囊提示（AppToast）与收工回执微卡。
///
/// * 普通轻提示采用居中悬浮圆角胶囊（浅色磨砂白底深字微影、深色深灰蓝底浅字），
///   默认 `2.2s` 自动淡出，不抢占焦点，且在切换底部 Tab 或页面路由时立即清理；
/// * 独立于 6 秒删除撤销（UndoBar / 撤销 SnackBar），互不干扰；
/// * 收工回执支持轻扫关闭并在 `3.5s` 后自动收起。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../core/motion.dart';
import '../core/theme_tokens.dart';

/// 轻提示语义色阶。
enum AppToastTone { info, success, warning, warm }

/// 路由切换观察器：页面推入、返回或替换时立即清理普通轻提示，避免跨页残留。
class AppToastRouteObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) AppToast.dismiss();
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) AppToast.dismiss();
    super.didPop(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute is PageRoute || oldRoute is PageRoute) AppToast.dismiss();
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }
}

class _ToastHandle {
  _ToastHandle(this.entry);

  final OverlayEntry entry;
  bool removed = false;

  void removeOnce() {
    if (removed) return;
    removed = true;
    try {
      entry.remove();
    } on Object {
      // Overlay 可能已被测试框架或宿主路由销毁，静默兜底。
    }
    entry.dispose();
  }
}

/// 全站轻量悬浮提示管理器。
abstract final class AppToast {
  static _ToastHandle? _handle;
  static VoidCallback? _dismissCurrent;

  /// 展示居中悬浮轻量胶囊提示，默认 2.2s 自动淡出。
  static void show(
    BuildContext context,
    String message, {
    AppToastTone tone = AppToastTone.info,
    IconData? icon,
    Duration duration = const Duration(milliseconds: 2200),
  }) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    dismiss();

    late final _ToastHandle handle;
    final entry = OverlayEntry(
      builder: (overlayContext) => _FloatingPillToast(
        message: trimmed,
        tone: tone,
        icon: icon,
        duration: duration,
        onBindDismiss: (fn) {
          if (_handle == handle) _dismissCurrent = fn;
        },
        onFinished: () => _removeHandle(handle),
      ),
    );
    handle = _ToastHandle(entry);
    _handle = handle;
    overlay.insert(entry);
  }

  /// 展示「收工回执」悬浮微卡：3.5s 自动收起，支持下滑或轻点关闭。
  static void showWorkReceipt(
    BuildContext context, {
    required String headline,
    required String summary,
    String? payText,
    Duration duration = const Duration(milliseconds: 3500),
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    dismiss();

    late final _ToastHandle handle;
    final entry = OverlayEntry(
      builder: (overlayContext) => _WorkReceiptCard(
        headline: headline,
        summary: summary,
        payText: payText,
        duration: duration,
        onBindDismiss: (fn) {
          if (_handle == handle) _dismissCurrent = fn;
        },
        onFinished: () => _removeHandle(handle),
      ),
    );
    handle = _ToastHandle(entry);
    _handle = handle;
    overlay.insert(entry);
  }

  /// 立即清理当前轻提示（不影响 6 秒撤销条）。
  static void dismiss() {
    final active = _handle;
    _handle = null;
    _dismissCurrent = null;
    active?.removeOnce();
  }

  /// 带退场动画的柔和关闭（用于用户主动轻扫或超时）。
  static void dismissAnimated() {
    final fn = _dismissCurrent;
    if (fn != null) {
      fn();
    } else {
      dismiss();
    }
  }

  static void _removeHandle(_ToastHandle handle) {
    if (_handle == handle) {
      _handle = null;
      _dismissCurrent = null;
    }
    handle.removeOnce();
  }
}

class _FloatingPillToast extends StatefulWidget {
  const _FloatingPillToast({
    required this.message,
    required this.tone,
    required this.duration,
    required this.onBindDismiss,
    required this.onFinished,
    this.icon,
  });

  final String message;
  final AppToastTone tone;
  final IconData? icon;
  final Duration duration;
  final ValueChanged<VoidCallback> onBindDismiss;
  final VoidCallback onFinished;

  @override
  State<_FloatingPillToast> createState() => _FloatingPillToastState();
}

class _FloatingPillToastState extends State<_FloatingPillToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Timings.base,
    reverseDuration: Timings.micro,
  );
  late final CurvedAnimation _fadeCurved = CurvedAnimation(
    parent: _controller,
    curve: Curves2.out,
  );
  late final CurvedAnimation _motionCurved = CurvedAnimation(
    parent: _controller,
    curve: LiquidSprings.snappyCurve,
    reverseCurve: Curves2.out,
  );
  Timer? _autoHide;
  bool _closing = false;
  bool _disable = false;

  @override
  void initState() {
    super.initState();
    widget.onBindDismiss(_close);
    _autoHide = Timer(widget.duration, _close);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_closing && !_controller.isAnimating && _controller.value == 0) {
      if (_disable) {
        _controller.value = 1;
      } else {
        unawaited(_controller.forward());
      }
    }
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    _autoHide?.cancel();
    if (_disable) {
      widget.onFinished();
      return;
    }
    unawaited(
      _controller.reverse().whenComplete(() {
        if (mounted) widget.onFinished();
      }),
    );
  }

  @override
  void dispose() {
    _autoHide?.cancel();
    _fadeCurved.dispose();
    _motionCurved.dispose();
    _controller.dispose();
    super.dispose();
  }

  IconData _resolveIcon() {
    final custom = widget.icon;
    if (custom != null) return custom;
    return switch (widget.tone) {
      AppToastTone.success => Icons.check_circle_rounded,
      AppToastTone.warning => Icons.error_outline_rounded,
      AppToastTone.warm => Icons.check_circle_outline_rounded,
      AppToastTone.info => Icons.info_outline_rounded,
    };
  }

  Color _resolveAccent(AppColors colors) {
    return switch (widget.tone) {
      AppToastTone.success => colors.income,
      AppToastTone.warning => colors.warning,
      AppToastTone.warm => const Color(0xFFD6A856),
      AppToastTone.info => colors.primary,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final media = MediaQuery.of(context);
    final highContrast = media.highContrast;
    final isDark = colors.isDark;
    final accent = _resolveAccent(colors);
    final fill = highContrast
        ? colors.card
        : (isDark
              ? Color.lerp(colors.card, Colors.white, 0.06)!
              : const Color(0xFFFFFFFF));
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : const Color(0xFF0F172A).withValues(alpha: 0.08);
    final textColor = isDark
        ? const Color(0xFFF3F6FB)
        : const Color(0xFF151923);

    final pill = Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: fill,
          shape: Radii.pillShape.copyWith(
            side: BorderSide(color: borderColor, width: 0.75),
          ),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.10),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.20 : 0.04),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: _pillInner(accent, textColor),
      ),
    );

    // 停靠在底部悬浮 Dock 或软键盘上方安全区：既不挡顶栏，也不被键盘吞没。
    final dockTop = math.max(16.0, media.padding.bottom + 8.0) + 74.0;
    final bottomOffset = math.max(dockTop, media.viewInsets.bottom + 16.0);
    return Positioned(
      bottom: bottomOffset,
      left: 20,
      right: 20,
      child: IgnorePointer(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: _disable
                ? pill
                : FadeTransition(
                    opacity: _fadeCurved,
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.90,
                        end: 1.0,
                      ).animate(_motionCurved),
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.28),
                          end: Offset.zero,
                        ).animate(_motionCurved),
                        child: pill,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _pillInner(Color accent, Color textColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9.5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(_resolveIcon(), size: 13.5, color: accent),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              widget.message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.32,
                fontWeight: FontWeight.w500,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 收工回执微卡：结束有效计时后浮现，展示时长、预估入账与克制生活化换算语。
class _WorkReceiptCard extends StatefulWidget {
  const _WorkReceiptCard({
    required this.headline,
    required this.summary,
    required this.duration,
    required this.onBindDismiss,
    required this.onFinished,
    this.payText,
  });

  final String headline;
  final String summary;
  final String? payText;
  final Duration duration;
  final ValueChanged<VoidCallback> onBindDismiss;
  final VoidCallback onFinished;

  @override
  State<_WorkReceiptCard> createState() => _WorkReceiptCardState();
}

class _WorkReceiptCardState extends State<_WorkReceiptCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Timings.slow,
    reverseDuration: Timings.fast,
  );
  late final CurvedAnimation _fadeCurved = CurvedAnimation(
    parent: _controller,
    curve: Curves2.out,
  );
  late final CurvedAnimation _motionCurved = CurvedAnimation(
    parent: _controller,
    curve: LiquidSprings.snappyCurve,
    reverseCurve: Curves2.out,
  );
  Timer? _autoHide;
  bool _closing = false;
  bool _disable = false;

  @override
  void initState() {
    super.initState();
    widget.onBindDismiss(_close);
    _autoHide = Timer(widget.duration, _close);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_closing && !_controller.isAnimating && _controller.value == 0) {
      if (_disable) {
        _controller.value = 1;
      } else {
        unawaited(_controller.forward());
      }
    }
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    _autoHide?.cancel();
    if (_disable) {
      widget.onFinished();
      return;
    }
    unawaited(
      _controller.reverse().whenComplete(() {
        if (mounted) widget.onFinished();
      }),
    );
  }

  @override
  void dispose() {
    _autoHide?.cancel();
    _fadeCurved.dispose();
    _motionCurved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final media = MediaQuery.of(context);
    final isDark = colors.isDark;
    final highContrast = media.highContrast;
    final shape = Radii.shape(20);
    final fill = highContrast
        ? colors.card
        : (isDark
              ? Color.lerp(colors.card, Colors.white, 0.05)!
              : const Color(0xFFFFFFFF));
    final borderColor = isDark
        ? const Color(0xFFE5C690).withValues(alpha: 0.24)
        : colors.primary.withValues(alpha: 0.14);
    final accent = isDark ? const Color(0xFFE5C690) : colors.primary;

    final inner = Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  accent.withValues(alpha: isDark ? 0.26 : 0.16),
                  colors.income.withValues(alpha: isDark ? 0.18 : 0.10),
                ],
              ),
            ),
            child: Icon(Icons.task_alt_rounded, size: 18, color: accent),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.headline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: colors.text,
                          fontFeatures: tabularFigures,
                        ),
                      ),
                    ),
                    if (widget.payText != null &&
                        widget.payText!.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: ShapeDecoration(
                          color: colors.incomeSoft,
                          shape: Radii.pillShape,
                        ),
                        child: Text(
                          widget.payText!,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: colors.income,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2.5),
                Text(
                  widget.summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.38,
                    color: colors.text2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final card = Material(
      type: MaterialType.transparency,
      child: Dismissible(
        key: const ValueKey('work-receipt-dismiss'),
        direction: DismissDirection.down,
        onDismissed: (_) => widget.onFinished(),
        child: GestureDetector(
          onTap: _close,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: fill,
              shape: shape.copyWith(
                side: BorderSide(color: borderColor, width: 0.8),
              ),
              shadows: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.38 : 0.11),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.04),
                  blurRadius: 5,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: inner,
          ),
        ),
      ),
    );

    final dockTop = math.max(16.0, media.padding.bottom + 8.0) + 74.0;
    final bottomOffset = math.max(dockTop, media.viewInsets.bottom + 16.0);
    return Positioned(
      bottom: bottomOffset,
      left: 16,
      right: 16,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: _disable
              ? card
              : FadeTransition(
                  opacity: _fadeCurved,
                  child: ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.92,
                      end: 1.0,
                    ).animate(_motionCurved),
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.28),
                        end: Offset.zero,
                      ).animate(_motionCurved),
                      child: card,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
