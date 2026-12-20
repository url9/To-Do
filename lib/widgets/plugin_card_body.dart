import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:todo/l10n/app_localizations.dart';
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
    if (payload.badges != null) {
      sections.add(_BadgesBlock(pluginId: pluginId, badges: payload.badges!));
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

/// Generic calendar block. Two presentation modes, both domain-free:
///  - `strip` (default): a compact four-level heat strip. Thresholds come from
///    the payload (or the host default); a value maps to one of four monochrome
///    opacities. This is the historical behaviour and is byte-for-byte unchanged.
///  - `month`: a month grid with day numbers, heat-tinted cells, an outlined
///    today and an achieved/tracked summary. All data comes from the plugin.
class _CalendarBlock extends StatelessWidget {
  const _CalendarBlock({required this.calendar});

  final PluginCardCalendar calendar;

  @override
  Widget build(BuildContext context) {
    return calendar.isMonth
        ? _MonthCalendar(calendar: calendar)
        : _StripCalendar(calendar: calendar);
  }
}

/// The historical compact heat strip. Kept as its own widget so the default
/// path stays exactly as it was before month layout existed.
class _StripCalendar extends StatelessWidget {
  const _StripCalendar({required this.calendar});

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

/// A month grid rendered inside a generic card. Layout mirrors the standalone
/// calendar section (weekday headers, leading blanks, outlined today) but at
/// card density. Day numbers come from each cell's `date`; cells without a date
/// fill the grid in order. No business value is read from the payload.
class _MonthCalendar extends StatelessWidget {
  const _MonthCalendar({required this.calendar});

  final PluginCardCalendar calendar;

  static const _zhWeekdays = ['一', '二', '三', '四', '五', '六', '日'];
  static const _enWeekdays = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
  static const _zhSundayFirst = ['日', '一', '二', '三', '四', '五', '六'];
  static const _enSundayFirst = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];

  List<String> _weekdayLabels(bool startsMonday, bool isZh) => startsMonday
      ? (isZh ? _zhWeekdays : _enWeekdays)
      : (isZh ? _zhSundayFirst : _enSundayFirst);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isZh = l10n.localeName.toLowerCase().startsWith('zh');
    final startsMonday = context.read<AppState>().weekStartsOnMonday;
    final labels = _weekdayLabels(startsMonday, isZh);

    final monthDate = _parseMonth(calendar.month);
    final leading = monthDate == null
        ? 0
        : (startsMonday
            ? monthDate.weekday - 1
            : monthDate.weekday % 7);
    final cells = <PluginCardCalendarDay?>[
      for (var i = 0; i < leading; i++) null,
      ...calendar.days,
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }

    final showSummary = calendar.achieved != null || calendar.tracked != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (calendar.month.isNotEmpty || showSummary)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                if (calendar.month.isNotEmpty)
                  Text(calendar.month,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700)),
                const Spacer(),
                if (showSummary)
                  Text(
                    l10n.achievedSummary(
                        calendar.achieved ?? 0, calendar.tracked ?? 0),
                    style: TextStyle(
                        fontSize: 11, color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        Row(
          children: [
            for (final label in labels)
              Expanded(
                child: Center(
                  child: Text(label,
                      style: TextStyle(
                          fontSize: 10, color: scheme.onSurfaceVariant)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var row = 0; row < cells.length / 7; row++)
          Row(
            children: [
              for (var col = row * 7; col < row * 7 + 7; col++)
                Expanded(
                  child: _MonthCell(
                    day: col < cells.length ? cells[col] : null,
                    scheme: scheme,
                    heatLevels: calendar.heatLevels,
                  ),
                ),
            ],
          ),
      ],
    );
  }

  DateTime? _parseMonth(String month) {
    final parts = month.split('-');
    if (parts.length != 2) return null;
    final year = int.tryParse(parts[0]);
    final mon = int.tryParse(parts[1]);
    if (year == null || mon == null || mon < 1 || mon > 12) return null;
    return DateTime(year, mon, 1);
  }
}

/// One day cell of a card month grid: optional heat tint, day number from the
/// cell's date, an outlined today, and a dimmed future. No business meaning.
class _MonthCell extends StatelessWidget {
  const _MonthCell({
    required this.day,
    required this.scheme,
    required this.heatLevels,
  });

  final PluginCardCalendarDay? day;
  final ColorScheme scheme;
  final List<num> heatLevels;

  @override
  Widget build(BuildContext context) {
    if (day == null) return const SizedBox(height: 30);

    final date = day!.date;
    final dayNumber = int.tryParse(date.length >= 10 ? date.substring(8, 10) : '');
    final level = _levelOf(day!.value);
    final future = day!.future;
    final background = future
        ? scheme.outlineVariant.withValues(alpha: 0.2)
        : (level == 0
            ? Colors.transparent
            : scheme.primary.withValues(alpha: level == 1 ? 0.18 : 0.42));
    final outline = day!.today
        ? Border.all(color: scheme.primary, width: 1.6)
        : Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5));

    return Center(
      child: Container(
        width: 28,
        height: 28,
        margin: const EdgeInsets.symmetric(vertical: 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: background,
          shape: BoxShape.circle,
          border: outline,
        ),
        child: Text(
          dayNumber == null ? '' : '$dayNumber',
          style: TextStyle(
            fontSize: 11,
            fontWeight: day!.today ? FontWeight.w800 : FontWeight.w600,
            color: future
                ? scheme.outlineVariant
                : (level >= 2 ? scheme.onPrimary : scheme.onSurface),
          ),
        ),
      ),
    );
  }

  int _levelOf(num value) {
    if (value <= 0) return 0;
    final levels = heatLevels.isEmpty ? kDefaultHeatLevels : heatLevels;
    var level = 1;
    for (final threshold in levels) {
      if (value >= threshold) level++;
    }
    return level > 3 ? 3 : level;
  }
}

/// Grayscale matrix applied to a locked badge image. A single image asset is
/// enough: locked state is a host-side visual treatment, not a second file.
const List<double> kBadgeLockedGrayMatrix = <double>[
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
];

/// A generic badges/gallery block: an optional header, a horizontal strip of
/// unlocked tiles, and a grouped wall of all tiles. The host renders only the
/// structure; every label, image, state and progress text comes from the
/// plugin payload. The header falls back to a host l10n default when the plugin
/// omits [PluginCardBadges.title].
class _BadgesBlock extends StatelessWidget {
  const _BadgesBlock({required this.pluginId, required this.badges});

  final String pluginId;
  final PluginCardBadges badges;

  List<PluginCardBadge> get _unlocked => badges.groups
      .expand((group) => group.badges)
      .where((badge) => badge.unlocked)
      .toList();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final header = badges.title ?? l10n.badgesTitle;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('🏅 $header',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(l10n.badgesCount(badges.unlockedCount),
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
          ],
        ),
        if (_unlocked.isNotEmpty) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _unlocked.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) =>
                  _BadgeImage(pluginId: pluginId, badge: _unlocked[index], size: 56),
            ),
          ),
        ],
        for (final group in badges.groups) ...[
          const SizedBox(height: 14),
          if (group.title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(group.title,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final badge in group.badges)
                _BadgeTile(pluginId: pluginId, badge: badge),
            ],
          ),
        ],
      ],
    );
  }
}

/// One 74px badge cell: a 48px image above the plugin-supplied title and a
/// small caption (unlocked date, or the plugin-supplied progress label).
class _BadgeTile extends StatelessWidget {
  const _BadgeTile({required this.pluginId, required this.badge});

  final String pluginId;
  final PluginCardBadge badge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final caption = badge.unlocked
        ? (badge.unlockedAt ?? '')
        : (badge.progress?.label ?? '');
    return SizedBox(
      width: 74,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _BadgeImage(pluginId: pluginId, badge: badge, size: 48),
          const SizedBox(height: 4),
          Text(badge.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
          if (caption.isNotEmpty)
            Text(caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 9, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// Loads a badge image from the host asset store. Missing, malformed or
/// corrupt bytes degrade to a circular icon tile instead of crashing. Locked
/// badges reuse the same asset with a grayscale + opacity treatment.
class _BadgeImage extends StatelessWidget {
  const _BadgeImage({
    required this.pluginId,
    required this.badge,
    required this.size,
  });

  final String pluginId;
  final PluginCardBadge badge;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget image = badge.image.isEmpty
        ? _badgeIcon(scheme)
        : FutureBuilder<Uint8List?>(
            future: context
                .read<AppState>()
                .pluginManager
                .resolveAssetBytes(pluginId, badge.image),
            builder: (context, snapshot) {
              final bytes = snapshot.data;
              if (snapshot.connectionState != ConnectionState.done ||
                  bytes == null ||
                  bytes.isEmpty) {
                return _badgeIcon(scheme);
              }
              return Image.memory(
                bytes,
                width: size,
                height: size,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => _badgeIcon(scheme),
              );
            },
          );

    if (!badge.unlocked) {
      image = Opacity(
        opacity: 0.45,
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix(kBadgeLockedGrayMatrix),
          child: image,
        ),
      );
    }
    return ClipOval(child: image);
  }

  Widget _badgeIcon(ColorScheme scheme) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          shape: BoxShape.circle,
        ),
        child: Icon(
          pluginIcon(badge.icon),
          size: size * 0.55,
          color: scheme.onSecondaryContainer,
        ),
      );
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
