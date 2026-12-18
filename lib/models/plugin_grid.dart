// Generic, domain-free tabular section contributed by a plugin through its
// tabView payload. The host renders only the generic grid shell: column
// headers, row headers, cells with monochrome tone bands, an emphasized row and
// column, and action buttons. Every label, value, index and action comes from
// the plugin handler, so the host never knows a business term (timetable,
// course, weekday, ...). This file contains only parsing; rendering lives in
// widgets/plugin_grid_section.dart.

import 'plugin.dart';
import 'plugin_card.dart';

/// One column header. [label] is plugin-supplied and already localized.
class PluginGridColumn {
  const PluginGridColumn({required this.label});

  final LocalizedText label;

  static PluginGridColumn? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    return PluginGridColumn(label: LocalizedText.fromJson(map['label'] ?? ''));
  }
}

/// One cell. [text] is plugin-supplied; [tone] is an opaque band index the
/// host maps onto its monochrome palette. The host attaches no meaning to the
/// number — 0 means "no band", higher numbers pick progressively stronger
/// swatches. A plugin may map any category it likes onto any band.
class PluginGridCell {
  const PluginGridCell({required this.text, this.tone = 0});

  final String text;
  final int tone;

  static PluginGridCell? fromJson(dynamic raw) {
    if (raw == null) return null;
    if (raw is String) {
      return raw.isEmpty ? null : PluginGridCell(text: raw);
    }
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final text = map['text'] as String? ?? '';
    if (text.isEmpty) return null;
    final rawTone = map['tone'];
    final tone = rawTone is num ? rawTone.round() : 0;
    return PluginGridCell(text: text, tone: tone < 0 ? 0 : tone);
  }
}

/// One row: a plugin-supplied label plus cells aligned to the columns.
class PluginGridRow {
  const PluginGridRow({required this.label, required this.cells});

  final LocalizedText label;
  final List<PluginGridCell?> cells;

  static PluginGridRow? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final cells = (map['cells'] as List? ?? const <dynamic>[])
        .map(PluginGridCell.fromJson)
        .toList();
    return PluginGridRow(
      label: LocalizedText.fromJson(map['label'] ?? ''),
      cells: cells,
    );
  }
}

/// A generic cell coordinate the plugin asks the host to emphasize. [row] and
/// [column] are zero-based indices into [PluginGridPayload.rows] and
/// [.columns]. The host only draws an emphasis ring; it attaches no meaning to
/// which cell was chosen.
class PluginGridCellRef {
  const PluginGridCellRef({required this.row, required this.column});

  final int row;
  final int column;

  static PluginGridCellRef? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final row = _index(map['row']);
    final column = _index(map['column']);
    if (row < 0 || column < 0) return null;
    return PluginGridCellRef(row: row, column: column);
  }

  static int _index(dynamic raw) {
    if (raw is num) return raw.round();
    if (raw is String) return int.tryParse(raw) ?? -1;
    return -1;
  }

  @override
  bool operator ==(Object other) =>
      other is PluginGridCellRef &&
      other.row == row &&
      other.column == column;

  @override
  int get hashCode => Object.hash(row, column);
}

/// The full generic `grid` payload returned by a tabView handler.
///
/// [activeColumn] / [activeRow] are plain indices (-1 = none) chosen by the
/// plugin: the host simply emphasizes that column/row. [activeCells] holds
/// individual cells to emphasize on top of that. Row and column order, counts
/// and all text are entirely plugin-controlled — the host never sorts,
/// deduplicates or interprets any value.
class PluginGridPayload {
  const PluginGridPayload({
    this.title,
    this.anchor,
    this.columns = const <PluginGridColumn>[],
    this.rows = const <PluginGridRow>[],
    this.activeColumn = -1,
    this.activeRow = -1,
    this.activeCells = const <PluginGridCellRef>[],
    this.actions = const <PluginCardAction>[],
  });

  /// Optional section title, plugin-supplied and already localized.
  final LocalizedText? title;

  /// Optional navigation anchor. A tab sidebar item whose `target` equals this
  /// value scrolls to this section. Purely a navigation handle.
  final String? anchor;
  final List<PluginGridColumn> columns;
  final List<PluginGridRow> rows;
  final int activeColumn;
  final int activeRow;
  final List<PluginGridCellRef> activeCells;
  final List<PluginCardAction> actions;

  bool get isEmpty => columns.isEmpty && rows.isEmpty && actions.isEmpty;

  /// True when this (row, column) coordinate was flagged by the plugin.
  bool isCellActive(int row, int column) =>
      activeCells.any((ref) => ref.row == row && ref.column == column);

  factory PluginGridPayload.fromJson(Map<String, dynamic> json) {
    final columns = (json['columns'] as List? ?? const <dynamic>[])
        .map(PluginGridColumn.fromJson)
        .whereType<PluginGridColumn>()
        .toList();
    final rows = (json['rows'] as List? ?? const <dynamic>[])
        .map(PluginGridRow.fromJson)
        .whereType<PluginGridRow>()
        .toList();
    final actions = (json['actions'] as List? ?? const <dynamic>[])
        .map(PluginCardAction.fromJson)
        .whereType<PluginCardAction>()
        .toList();
    final activeCells = (json['activeCells'] as List? ?? const <dynamic>[])
        .map(PluginGridCellRef.fromJson)
        .whereType<PluginGridCellRef>()
        .toList();
    final titleRaw = json['title'];
    return PluginGridPayload(
      title: titleRaw == null ? null : LocalizedText.fromJson(titleRaw),
      anchor: json['anchor'] as String?,
      columns: columns,
      rows: rows,
      activeColumn: _index(json['activeColumn']),
      activeRow: _index(json['activeRow']),
      activeCells: activeCells,
      actions: actions,
    );
  }

  static int _index(dynamic raw) {
    if (raw is num) return raw.round();
    if (raw is String) return int.tryParse(raw) ?? -1;
    return -1;
  }
}
