import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/models/plugin_card.dart';
import 'package:todo/providers/app_state.dart';
import 'package:todo/widgets/plugin_form_launcher.dart';
import 'package:todo/widgets/plugin_icons.dart';
import 'package:todo/widgets/progress_ring.dart';

/// Renders the generic sections of a [PluginCardPayload] using only the
/// monochrome theme. Every label and value comes from the plugin; the host
/// attaches no domain meaning. Used by home cards and by tab `cards`.
class PluginCardBody extends StatelessWidget {
  const PluginCardBody({
    super.key,
    required this.pluginId,
    required this.payload,
    this.onChanged,
  });

  final String pluginId;
  final PluginCardPayload payload;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final sections = <Widget>[];
    final progress = payload.progress;
    if (progress != null) sections.add(_ProgressBlock(progress: progress));

    if (payload.metrics.isNotEmpty) {
      sections.add(_MetricsBlock(metrics: payload.metrics));
    }
    if (payload.chart != null) {
      sections.add(_ChartBlock(chart: payload.chart!));
    }
    if (payload.calendar != null) {
      sections.add(_CalendarBlock(calendar: payload.calendar!));
    }
    if (payload.actions.isNotEmpty) {
      sections.add(_ActionsBlock(
        pluginId: pluginId,
        actions: payload.actions,
        onChanged: onChanged,
      ));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          sections[i],
        ],
      ],
    );
  }
}

class _ProgressBlock extends StatelessWidget {
  const _ProgressBlock({required this.progress});

  final PluginCardProgress progress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = progress.total;
    final ratio = total <= 0 ? 0.0 : progress.value / total;
    return Row(
      children: [
        ProgressRing(
          progress: ratio.toDouble(),
          size: 72,
          strokeWidth: 7,
          child: Text('${(ratio * 100).round()}%',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (progress.label.isNotEmpty)
                Text(progress.label,
                    style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                        letterSpacing: 1)),
              Text('${progress.value} / ${progress.total}',
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetricsBlock extends StatelessWidget {
  const _MetricsBlock({required this.metrics});

  final List<PluginCardMetric> metrics;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final metric in metrics)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              border: Border.all(color: scheme.outlineVariant),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (metric.icon.isNotEmpty) ...[
                      Icon(pluginIcon(metric.icon), size: 14,
                          color: scheme.onSurfaceVariant),
                      const SizedBox(width: 5),
                    ],
                    Text(metric.label,
                        style: TextStyle(
                            fontSize: 11, color: scheme.onSurfaceVariant)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(metric.value,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
      ],
    );
  }
}

/// Single-colour trend line. Points are unitless; no business meaning.
class _ChartBlock extends StatelessWidget {
  const _ChartBlock({required this.chart});

  final PluginCardChart chart;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (chart.label.isNotEmpty)
          Text(chart.label,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        SizedBox(
          height: 72,
          child: CustomPaint(
            size: Size.infinite,
            painter: _TrendPainter(points: chart.points, color: scheme.primary,
                guide: scheme.outlineVariant),
          ),
        ),
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter({
    required this.points,
    required this.color,
    required this.guide,
  });

  final List<num> points;
  final Color color;
  final Color guide;

  @override
  void paint(Canvas canvas, Size size) {
    final baseline = size.height - 1;
    canvas.drawLine(
      Offset.zero,
      Offset(size.width, 0),
      Paint()..color = guide..strokeWidth = 1,
    );
    if (points.length < 2) return;
    final min = points.reduce(math.min);
    final max = points.reduce(math.max);
    final span = (max - min).toDouble();
    final step = size.width / (points.length - 1);
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final y = span <= 0
          ? baseline / 2
          : baseline - ((points[i] - min) / span) * (size.height - 6) - 3;
      final offset = Offset(step * i, y.toDouble());
      if (i == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _TrendPainter old) =>
      old.points != points || old.color != color || old.guide != guide;
}

/// Four-level heat calendar. Thresholds come from the payload (or the host
/// default); the host only maps a value to one of four monochrome opacities.
class _CalendarBlock extends StatelessWidget {
  const _CalendarBlock({required this.calendar});

  final PluginCardCalendar calendar;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const cell = 26.0;
    const gap = 6.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (calendar.month.isNotEmpty)
          Text(calendar.month,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final day in calendar.days)
              Container(
                width: cell,
                height: cell,
                decoration: BoxDecoration(
                  color: _levelColor(scheme, calendar.levelOf(day.value),
                      day.future),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Color _levelColor(ColorScheme scheme, int level, bool future) {
    if (future) return scheme.outlineVariant.withValues(alpha: 0.3);
    return switch (level) {
      0 => scheme.outlineVariant,
      1 => scheme.primary.withValues(alpha: 0.25),
      2 => scheme.primary.withValues(alpha: 0.55),
      _ => scheme.primary,
    };
  }
}

/// Generic action buttons. Each action either carries an inline form request
/// or invokes a handler; a handler result may itself contain `openForm`.
class _ActionsBlock extends StatelessWidget {
  const _ActionsBlock({
    required this.pluginId,
    required this.actions,
    this.onChanged,
  });

  final String pluginId;
  final List<PluginCardAction> actions;
  final VoidCallback? onChanged;

  Future<void> _run(BuildContext context, PluginCardAction action) async {
    final state = context.read<AppState>();
    if (action.openForm != null) {
      await openPluginForm(
        context,
        pluginId: pluginId,
        spec: action.openForm!,
        onSubmitted: onChanged,
      );
      return;
    }
    if (action.handler.isEmpty) return;
    final result = await state.invokePlugin(
      pluginId, action.handler, action.payload);
    if (!context.mounted) return;
    final opened = await maybeOpenFormFromResult(
      context,
      pluginId: pluginId,
      result: result,
      onSubmitted: onChanged,
    );
    if (!opened) onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final action in actions)
          OutlinedButton.icon(
            onPressed: () => _run(context, action),
            icon: action.icon.isEmpty
                ? const Icon(Icons.arrow_forward, size: 16)
                : Icon(pluginIcon(action.icon), size: 16),
            label: Text(action.label),
          ),
      ],
    );
  }
}
