/// 全站 6 秒删除撤销条宿主：插入根 Overlay，悬浮在底部导航 Dock 之上。
///
/// 与 [AppToast] 一样独立于页面路由，因此从任意弹层（日详情、账本、列表）
/// 触发删除后都能显示同一条 prism 风格的 [UndoBar]，不会随弹层关闭而消失，
/// 也不会被悬浮 Dock 遮挡。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/motion.dart';
import 'prism_widgets.dart';

class _UndoHandle {
  _UndoHandle(this.entry);

  final OverlayEntry entry;
  VoidCallback? dismiss;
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

/// 全局撤销条管理器：同一时刻只保留一条，后一条替换前一条。
abstract final class AppUndo {
  static _UndoHandle? _handle;

  /// 展示撤销条。[onUndo] 在用户点击「撤销」时调用一次。
  static void show(
    BuildContext context, {
    required String message,
    required VoidCallback onUndo,
    Duration duration = const Duration(seconds: 6),
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    showInOverlay(
      overlay,
      message: message,
      onUndo: onUndo,
      duration: duration,
    );
  }

  /// 用事先捕获的根 Overlay 展示撤销条：适合弹层先关闭、随后在页面顶层
  /// 继续显示撤销条的场景（弹层的 Navigator context 取不到 Overlay）。
  static void showInOverlay(
    OverlayState overlay, {
    required String message,
    required VoidCallback onUndo,
    Duration duration = const Duration(seconds: 6),
  }) {
    if (!overlay.mounted) return;
    dismiss();

    late final _UndoHandle handle;
    final entry = OverlayEntry(
      builder: (overlayContext) => _FloatingUndoBar(
        message: message,
        duration: duration,
        onUndo: () {
          _removeHandle(handle);
          onUndo();
        },
        onBindDismiss: (fn) {
          if (_handle == handle) handle.dismiss = fn;
        },
        onFinished: () => _removeHandle(handle),
      ),
    );
    handle = _UndoHandle(entry);
    _handle = handle;
    overlay.insert(entry);
  }

  /// 立即移除当前撤销条（不触发撤销回调）。
  static void dismiss() {
    final active = _handle;
    _handle = null;
    final close = active?.dismiss;
    if (close != null) {
      close();
    } else {
      active?.removeOnce();
    }
  }

  static void _removeHandle(_UndoHandle handle) {
    if (_handle == handle) _handle = null;
    handle.removeOnce();
  }
}

class _FloatingUndoBar extends StatefulWidget {
  const _FloatingUndoBar({
    required this.message,
    required this.duration,
    required this.onUndo,
    required this.onBindDismiss,
    required this.onFinished,
  });

  final String message;
  final Duration duration;
  final VoidCallback onUndo;
  final ValueChanged<VoidCallback> onBindDismiss;
  final VoidCallback onFinished;

  @override
  State<_FloatingUndoBar> createState() => _FloatingUndoBarState();
}

class _FloatingUndoBarState extends State<_FloatingUndoBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Timings.base,
    reverseDuration: Timings.micro,
  );
  late final CurvedAnimation _fade = CurvedAnimation(
    parent: _controller,
    curve: Curves2.out,
    reverseCurve: Curves2.out,
  );
  late final CurvedAnimation _slide = CurvedAnimation(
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
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_autoHide == null && !_closing) {
      _autoHide = Timer(widget.duration, _close);
    }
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
    _fade.dispose();
    _slide.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // 与底部悬浮 Dock 保持固定净空：Dock 底部偏移 + 高度 + 16px 缓冲。
    final dockTop = math.max(14.0, media.padding.bottom + 8.0) + 60 + 16;
    final bottomOffset = math.max(dockTop, media.viewInsets.bottom + 8.0);
    return Positioned(
      left: 0,
      right: 0,
      bottom: bottomOffset,
      child: IgnorePointer(
        ignoring: _closing,
        child: FadeTransition(
          opacity: _fade,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.32),
              end: Offset.zero,
            ).animate(_slide),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: UndoBar(message: widget.message, onUndo: widget.onUndo),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
