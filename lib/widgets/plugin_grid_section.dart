import 'package:flutter/material.dart';
import 'package:todo/models/plugin_card.dart';
import 'package:todo/models/plugin_grid.dart';
import 'package:todo/widgets/plugin_icons.dart';

/// Renders a generic, domain-free data grid contributed by a plugin.
///
/// The widget is deliberately dumb: it draws column headers, row headers and
/// cells, maps each cell's opaque [PluginGridCell.tone] onto a monochrome
/// swatch, and emphasizes the row/column/cells the plugin flagged. It never
/// knows what the data means (a timetable, a matrix, a comparison — all look
/// the same to the host). Text is already localized by the plugin.
class PluginGridSection extends StatelessWidget {
  const PluginGridSection({
    super.key,
    required this.payload,
    required this.locale,
    required this.onAction,
  });

  final PluginGridPayload payload;
  final String locale;
  final void Function(PluginCardAction action) onAction;

  static const double _cellMinWidth = 84;
  static const double _rowHeaderWidth = 64;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final columnCount = payload.columns.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (payload.title != null && payload.title!.en.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              payload.title!.get(locale),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
        if (payload.actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final action in payload.actions)
                  OutlinedButton.icon(
                    onPressed: () => onAction(action),
                    icon: Icon(
                      pluginIcon(action.icon.isEmpty ? 'bolt' : action.icon),
                      size: 15,
                    ),
                    label: Text(action.label),
                  ),
              ],
            ),
          ),
        if (columnCount == 0)
          // No plugin-supplied columns: render nothing rather than hard-code a
          // user-facing label on the host (all text is plugin-owned).
          const SizedBox(height: 0)
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: _buildTable(scheme, locale, columnCount),
            ),
          ),
      ],
    );
  }

  Widget _buildTable(ColorScheme scheme, String locale, int columnCount) {
    final rows = <TableRow>[];

    // Header row: blank corner + one plugin-supplied column label each.
    rows.add(TableRow(
      children: [
        _corner(scheme),
        for (var c = 0; c < columnCount; c++)
          _columnHeader(scheme, payload.columns[c].label.get(locale), c),
      ],
    ));

    for (var r = 0; r < payload.rows.length; r++) {
      final row = payload.rows[r];
      rows.add(TableRow(children: [
        _rowHeader(scheme, row.label.get(locale), r),
        for (var c = 0; c < columnCount; c++)
          _cell(scheme, r, c, c < row.cells.length ? row.cells[c] : null),
      ]));
    }

    return Table(
      defaultColumnWidth: const FixedColumnWidth(_cellMinWidth),
      columnWidths: <int, TableColumnWidth>{
        0: const FixedColumnWidth(_rowHeaderWidth),
      },
      border: TableBorder.all(color: scheme.outlineVariant, width: 1),
      children: rows,
    );
  }

  Widget _corner(ColorScheme scheme) => Container(
        constraints: const BoxConstraints(minHeight: 38),
        alignment: Alignment.center,
        color: scheme.surfaceContainerHighest,
        child: const SizedBox.shrink(),
      );

  Widget _columnHeader(ColorScheme scheme, String label, int column) {
    final active = column == payload.activeColumn;
    return Container(
      constraints: const BoxConstraints(minHeight: 38),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      color: active
          ? scheme.primary.withValues(alpha: 0.16)
          : scheme.surfaceContainerHighest,
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
          color: active ? scheme.primary : scheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _rowHeader(ColorScheme scheme, String label, int row) {
    final active = row == payload.activeRow;
    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      color: active
          ? scheme.primary.withValues(alpha: 0.16)
          : scheme.surfaceContainerLowest,
      child: Text(
        label,
        maxLines: 2,
        textAlign: TextAlign.center,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
          color: active ? scheme.primary : scheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _cell(ColorScheme scheme, int row, int column, PluginGridCell? cell) {
    final activeRow = row == payload.activeRow;
    final activeColumn = column == payload.activeColumn;
    final activeCell = payload.isCellActive(row, column);
    final text = cell?.text ?? '';
    final tone = cell?.tone ?? 0;

    // Base fill from the plugin's opaque tone band, then overlay emphasis.
    Color background = tone > 0
        ? _toneColor(scheme, tone)
        : (text.isEmpty
            ? scheme.surfaceContainerLowest
            : scheme.surface);
    if (activeRow || activeColumn) {
      background = scheme.primary.withValues(alpha: 0.12);
    }

    final borderColor = activeCell
        ? scheme.primary
        : scheme.outlineVariant.withValues(alpha: 0.6);
    final borderWidth = activeCell ? 2.0 : 0.5;

    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        maxLines: 2,
        textAlign: TextAlign.center,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          height: 1.15,
          fontWeight: activeCell ? FontWeight.w800 : FontWeight.w500,
          color: activeCell
              ? scheme.primary
              : (text.isEmpty ? scheme.outline : scheme.onSurface),
        ),
      ),
    );
  }

  /// Maps an opaque tone band onto a single-hue swatch. Higher bands read
  /// stronger; the host assigns no meaning to the number itself.
  Color _toneColor(ColorScheme scheme, int tone) {
    final level = tone < 1 ? 1 : (tone > 4 ? 4 : tone);
    return switch (level) {
      1 => scheme.primary.withValues(alpha: 0.10),
      2 => scheme.primary.withValues(alpha: 0.22),
      3 => scheme.primary.withValues(alpha: 0.38),
      _ => scheme.primary.withValues(alpha: 0.55),
    };
  }
}
