import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A WeChat-mini-program-style pull-down tray.
///
/// The whole [child] (including its own title bar) slides down as one piece to
/// reveal a full-screen [tray] cached behind it. Dragging is damped — the
/// further you pull, the less the panel follows — and releasing only expands
/// when the pull passes [threshold] (a fraction of the available height);
/// otherwise it snaps back. Once expanded, swiping up over the tray collapses
/// it and brings the page back.
///
/// The tray is inert when [enabled] is false: no listener, no panel, no
/// translation. This lets the built-in Quick Actions plugin own the whole
/// capability through its on/off switch.
class PullDownTray extends StatefulWidget {
  const PullDownTray({
    super.key,
    required this.child,
    required this.tray,
    required this.enabled,
    this.collapseSignal,
    this.maxExtent = 320.0,
    this.fillScreen = false,
    this.threshold = 0.45,
  });

  /// The page that moves as one piece (home screen incl. its AppBar).
  final Widget child;

  /// The full-screen panel revealed above the page while pulling down.
  final Widget tray;

  /// Whether pull-down is active. Driven by the Quick Actions plugin state.
  final bool enabled;

  /// Fallback panel height in logical pixels, used when [fillScreen] is false.
  final double maxExtent;

  /// When true the tray fills the whole available height (a mini-program-like
  /// full-screen panel) and the page slides completely out of view.
  final bool fillScreen;

  /// Fraction of the full height that must be pulled to expand on release.
  final double threshold;

  /// Bumping this value collapses the tray (used after an action fires).
  final ValueNotifier<int>? collapseSignal;

  /// Damped, clamped panel extent for a raw downward drag distance.
  ///
  /// Exponential damping: the panel approaches the full extent asymptotically,
  /// so the gesture feels increasingly resistant toward the end. Pure and
  /// side-effect free so it can be unit-tested without a gesture arena.
  static double dampedExtent(double rawDrag, double maxExtent) {
    if (rawDrag <= 0 || maxExtent <= 0) return 0;
    return math.min(maxExtent, maxExtent * (1 - math.exp(-rawDrag / (maxExtent * 0.9))));
  }

  /// Whether a released pull should snap open to the full panel.
  static bool shouldExpand(double extent, double maxExtent, double threshold) {
    if (maxExtent <= 0) return false;
    return extent >= maxExtent * threshold;
  }

  /// Upward swipe distance (logical px) that dismisses an expanded tray.
  static const double collapseSlop = 48.0;

  /// An upward swipe past [collapseSlop] from an expanded tray closes it.
  /// Small upward jitters are treated as taps/mis-swipes and keep it open.
  static bool shouldCollapse(double startPull, double dragDy) {
    return startPull >= 0.9 && dragDy < -collapseSlop;
  }

  @override
  State<PullDownTray> createState() => _PullDownTrayState();
}

class _PullDownTrayState extends State<PullDownTray>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );

  /// Actual full height of the panel, resolved from layout constraints.
  double _extent = 0;
  bool _atTop = true;
  double? _startY;
  double _startPull = 0;

  void _onCollapseSignal() {
    if (_controller.value > 0) _controller.animateTo(0, curve: Curves.easeOut);
  }

  @override
  void initState() {
    super.initState();
    widget.collapseSignal?.addListener(_onCollapseSignal);
  }

  @override
  void didUpdateWidget(PullDownTray oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.collapseSignal != widget.collapseSignal) {
      oldWidget.collapseSignal?.removeListener(_onCollapseSignal);
      widget.collapseSignal?.addListener(_onCollapseSignal);
    }
    // Turning the capability off must not leave the page stuck mid-pull.
    if (widget.enabled && !oldWidget.enabled) {
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    widget.collapseSignal?.removeListener(_onCollapseSignal);
    _controller.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification ||
        notification is ScrollStartNotification) {
      _atTop = notification.metrics.pixels <= 0.5;
    }
    return false;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!widget.enabled) return;
    _startY = event.position.dy;
    _startPull = _controller.value;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!widget.enabled || _startY == null || _extent <= 0) return;
    // Don't steal the gesture while the underlying list is scrolled down;
    // only an over-scroll at the very top owns the pull-down. An expanded
    // tray always owns the gesture so it can be swiped up to dismiss.
    if (!_atTop && _controller.value <= 0) return;
    final dy = event.position.dy - _startY!;
    if (dy > 0) {
      final raw = dy + _startPull * _extent;
      final extent = PullDownTray.dampedExtent(raw, _extent);
      _controller.value = (extent / _extent).clamp(0.0, 1.0);
    } else if (dy < 0 && _controller.value > 0) {
      // Swiping up on the expanded tray pulls the page back linearly.
      final raw = _startPull * _extent + dy;
      _controller.value = (raw.clamp(0.0, _extent) / _extent);
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_startY == null) return;
    final dy = event.position.dy - _startY!;
    _startY = null;
    final open = PullDownTray.shouldCollapse(_startPull, dy)
        ? false
        : PullDownTray.shouldExpand(
            _controller.value * _extent,
            _extent,
            widget.threshold,
          );
    _controller.animateTo(open ? 1.0 : 0.0, curve: Curves.easeOut);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (_startY == null) return;
    _startY = null;
    // On cancel, snap to whichever side the gesture reached.
    final target = _controller.value >= widget.threshold ? 1.0 : 0.0;
    _controller.animateTo(target, curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    return LayoutBuilder(
      builder: (context, constraints) {
        _extent = widget.fillScreen
            ? constraints.maxHeight
            : widget.maxExtent;
        if (_extent <= 0) _extent = widget.maxExtent;

        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final shift = _controller.value * _extent;
            // The Listener wraps the whole stack (not just the page), so once
            // the page has slid away the exposed tray still receives swipes.
            return Listener(
              onPointerDown: _onPointerDown,
              onPointerMove: _onPointerMove,
              onPointerUp: _onPointerUp,
              onPointerCancel: _onPointerCancel,
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Tray fills the entire area behind the page.
                    Positioned.fill(child: SizedBox.expand(child: widget.tray)),
                    // Whole page slides down as one piece (title bar included).
                    Transform.translate(
                      offset: Offset(0, shift),
                      child: widget.child,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
