import 'package:flutter/material.dart';

/// Stable icon-name → IconData registry shared by the declarative form sheet
/// and any other host surface that renders a plugin-supplied icon name.
///
/// Plugin manifests, home cards, quick actions and form `icon` fields all use
/// these names as their serialized value. Keeping one registry in the host (a)
/// lets plugins pick icons without shipping Flutter code and (b) guarantees an
/// unknown name degrades to a safe fallback instead of crashing the host.
IconData pluginIcon(String name) => switch (name) {
      'add' => Icons.add,
      'wb_sunny' => Icons.wb_sunny_outlined,
      'star' => Icons.star_border,
      'calendar_month' => Icons.calendar_month_outlined,
      'checklist' => Icons.checklist,
      'bolt' => Icons.bolt,
      'auto_graph' => Icons.auto_graph,
      'today' => Icons.today,
      'book' => Icons.book_outlined,
      'fitness_center' => Icons.fitness_center_outlined,
      'language' => Icons.language,
      'code' => Icons.code,
      'sports_soccer' => Icons.sports_soccer_outlined,
      'music_note' => Icons.music_note_outlined,
      'flag' => Icons.flag_outlined,
      'workspace_premium' => Icons.workspace_premium_outlined,
      'menu' => Icons.menu,
      _ => Icons.bolt,
    };

/// The fixed set offered by the form sheet's `icon` picker. Order is stable so
/// a plugin can rely on the value names across app versions.
const List<String> kPluginIconNames = <String>[
  'bolt',
  'star',
  'wb_sunny',
  'today',
  'calendar_month',
  'checklist',
  'book',
  'fitness_center',
  'language',
  'code',
  'sports_soccer',
  'music_note',
  'auto_graph',
  'flag',
  'workspace_premium',
  'add',
  'menu',
];
