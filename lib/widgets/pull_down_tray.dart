import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A WeChat-mini-program-style pull-down tray.
///
/// The whole [child] (including its own title bar) slides down to reveal a
/// [tray] panel cached behind it. Dragging is damped — the further you pull,
/// the less the panel follows — and releasing only expands when the pull
/// passes [threshold] (a fraction of [maxExtent]); otherwise it snaps back.
///
/// The tray is inert when [enabled] is false: no listener, no panel, no
/// translation. This lets a plugin own the whole capability by toggling.
class PullDownTray extends StatefulWidget {
  const PullDownTray({
    super.key,
    required this.child,
    required this.tray,
    required this.enabled,
    this.collapseSignal,
    this.maxExtent = 320.0,
    this.threshold = 0.45,
  });

  /// The page that moves as one piece (home screen incl. its AppBar).
  final Widget child;

  /// The panel revealed above the page while pulling down.
  final Widget tray;

  /// Whether pull-down is active. Driven by the quick-actions plugin state.
  final bool enabled;

  /// Full height of the revealed panel in logical pixels.
  final double maxExtent;

  /// Fraction of [maxExtent] that must be pulled to expand on release.
  final double threshold;

  /// Bumping this value collapses the tray (used after an action fires).
  final ValueNotifier<int>? collapseSignal;

  /// Damped, clamped panel extent for a raw downward drag distance.
  ///
  /// Exponential damping: the panel approaches [maxExtent] asymptotically,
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

  @override
  State<PullDownTray> createState() => _PullDownTrayState();
}

class _PullDownTrayState extends State<PullDownTray>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );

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
    if (!widget.enabled || _startY == null) return;
    // Don't steal the gesture while the underlying list is scrolled down;
    // only an over-scroll at the very top owns the pull-down.
    if (!_atTop && _controller.value <= 0) return;
    final dy = event.position.dy - _startY!;
    if (dy > 0) {
      final raw = dy + _startPull * widget.maxExtent;
      final extent = PullDownTray.dampedExtent(raw, widget.maxExtent);
      _controller.value = (extent / widget.maxExtent).clamp(0.0, 1.0);
    } else if (dy < 0 && _controller.value > 0) {
      final raw = _startPull * widget.maxExtent + dy;
      _controller.value = (raw.clamp(0.0, widget.maxExtent) / widget.maxExtent);
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_startY == null) return;
    _startY = null;
    final extent = _controller.value * widget.maxExtent;
    final open = PullDownTray.shouldExpand(
      extent,
      widget.maxExtent,
      widget.threshold,
    );
    _controller.animateTo(
      open ? 1.0 : 0.0,
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final shift = _controller.value * widget.maxExtent;
        return Stack(
          fit: StackFit.expand,
          children: [
            // Tray sits behind; only its top `shift` pixels are uncovered.
            Positioned.fill(
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(height: widget.maxExtent, child: widget.tray),
              ),
            ),
            // Whole page slides down as one piece (title bar included).
            Listener(
              onPointerDown: _onPointerDown,
              onPointerMove: _onPointerMove,
              onPointerUp: _onPointerUp,
              onPointerCancel: (_) => _onPointerUp(PointerUpEvent(pointer: 0)),
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: Transform.translate(
                  offset: Offset(0, shift),
                  child: widget.child,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
