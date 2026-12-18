import 'package:flutter_test/flutter_test.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/models/plugin_card.dart';
import 'package:todo/models/plugin_grid.dart';
import 'package:todo/models/plugin_tab_sidebar.dart';

void main() {
  group('PluginCard mirrorToHome', () {
    test('defaults to false — generic cards stay in the plugin tab', () {
      final card = PluginCard.fromJson(<String, dynamic>{
        'id': 'review',
        'title': 'Review',
      });
      expect(card.mirrorToHome, isFalse);
    });

    test('parses and serializes an explicit mirror request', () {
      final card = PluginCard.fromJson(<String, dynamic>{
        'id': 'review',
        'title': <String, dynamic>{'en': 'Review', 'zh': '复习'},
        'mirrorToHome': true,
      });
      expect(card.mirrorToHome, isTrue);
      expect(card.toJson()['mirrorToHome'], true);
    });

    test('omits the flag when false so old manifests stay byte-stable', () {
      final card = PluginCard.fromJson(<String, dynamic>{
        'id': 'review',
        'title': 'Review',
      });
      expect(card.toJson().containsKey('mirrorToHome'), isFalse);
    });
  });

  group('PluginCardPayload anchor', () {
    test('parses an optional generic navigation anchor', () {
      final payload = PluginCardPayload.fromJson(<String, dynamic>{
        'anchor': 'progress-card',
        'metrics': <dynamic>[
          <String, dynamic>{'label': 'Due', 'value': 3},
        ],
      });
      expect(payload.anchor, 'progress-card');
    });

    test('anchor is null when absent', () {
      final payload = PluginCardPayload.fromJson(<String, dynamic>{
        'metrics': <dynamic>[
          <String, dynamic>{'label': 'Due', 'value': 3},
        ],
      });
      expect(payload.anchor, isNull);
    });
  });

  group('PluginTabSidebar', () {
    test('absent or empty block means no sidebar', () {
      expect(PluginTabSidebar.fromJson(null).isEmpty, isTrue);
      expect(PluginTabSidebar.fromJson(<String, dynamic>{}).isEmpty, isTrue);
      expect(
        PluginTabSidebar.fromJson(<String, dynamic>{
          'items': <dynamic>[],
        }).isEmpty,
        isTrue,
      );
    });

    test('parses generic nav items with no business semantics', () {
      final sidebar = PluginTabSidebar.fromJson(<String, dynamic>{
        'menuIcon': 'menu',
        'items': <dynamic>[
          <String, dynamic>{
            'id': 'goals-nav',
            'label': <String, dynamic>{'en': 'Goals', 'zh': '目标'},
            'icon': 'today',
            'target': 'goals',
          },
          <String, dynamic>{
            'id': 'card-nav',
            'label': 'Progress',
            'target': 'progress-card',
          },
        ],
      });
      expect(sidebar.isNotEmpty, isTrue);
      expect(sidebar.menuIcon, 'menu');
      expect(sidebar.items.length, 2);
      expect(sidebar.items.first.label.get('zh'), '目标');
      expect(sidebar.items.first.target, 'goals');
      expect(sidebar.items.last.icon, isEmpty);
      expect(sidebar.items.last.target, 'progress-card');
    });

    test('defaults the menu icon to the hamburger', () {
      final sidebar = PluginTabSidebar.fromJson(<String, dynamic>{
        'items': <dynamic>[
          <String, dynamic>{
            'id': 'n',
            'label': 'Nav',
            'target': 'goals',
          },
        ],
      });
      expect(sidebar.menuIcon, kDefaultTabSidebarMenuIcon);
      expect(kDefaultTabSidebarMenuIcon, 'menu');
    });

    test('drops malformed items instead of crashing the host', () {
      final sidebar = PluginTabSidebar.fromJson(<String, dynamic>{
        'items': <dynamic>[
          <String, dynamic>{'id': '', 'label': 'Bad', 'target': 'goals'},
          <String, dynamic>{'id': 'ok', 'label': 'Good'},
          'not-a-map',
          <String, dynamic>{'id': 'good', 'label': 'Good', 'target': 'goals'},
        ],
      });
      expect(sidebar.items.length, 1);
      expect(sidebar.items.single.id, 'good');
    });

    test('value equality lets the host avoid redundant notifier updates', () {
      final a = PluginTabSidebar.fromJson(<String, dynamic>{
        'items': <dynamic>[
          <String, dynamic>{'id': 'n', 'label': 'Nav', 'target': 'goals'},
        ],
      });
      final b = PluginTabSidebar.fromJson(<String, dynamic>{
        'items': <dynamic>[
          <String, dynamic>{'id': 'n', 'label': 'Nav', 'target': 'goals'},
        ],
      });
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('round-trips through JSON', () {
      final sidebar = PluginTabSidebar.fromJson(<String, dynamic>{
        'menuIcon': 'menu',
        'items': <dynamic>[
          <String, dynamic>{
            'id': 'n',
            'label': <String, dynamic>{'en': 'Nav', 'zh': '导航'},
            'icon': 'today',
            'target': 'calendar',
          },
        ],
      });
      final restored = PluginTabSidebar.fromJson(sidebar.toJson());
      expect(restored, sidebar);
    });
  });

  group('PluginGridPayload', () {
    test('absent / empty grid means no section', () {
      expect(
        PluginGridPayload.fromJson(<String, dynamic>{}).isEmpty,
        isTrue,
      );
    });

    test('parses columns and rows with generic, domain-free text', () {
      final grid = PluginGridPayload.fromJson(<String, dynamic>{
        'columns': <dynamic>[
          <String, dynamic>{'label': <String, dynamic>{'en': '09:00', 'zh': '09:00'}},
          <String, dynamic>{'label': '10:00'},
        ],
        'rows': <dynamic>[
          <String, dynamic>{
            'label': <String, dynamic>{'en': 'Mon', 'zh': '周一'},
            'cells': <dynamic>[
              <String, dynamic>{'text': 'Item A', 'tone': 2},
              null,
            ],
          },
        ],
      });
      expect(grid.isEmpty, isFalse);
      expect(grid.columns.length, 2);
      expect(grid.columns.first.label.get('zh'), '09:00');
      expect(grid.rows.single.label.get('en'), 'Mon');
      expect(grid.rows.single.cells.length, 2);
      expect(grid.rows.single.cells.first!.text, 'Item A');
      expect(grid.rows.single.cells.first!.tone, 2);
      expect(grid.rows.single.cells.last, isNull);
    });

    test('tone is an opaque band clamped to non-negative', () {
      final grid = PluginGridPayload.fromJson(<String, dynamic>{
        'columns': <dynamic>[<String, dynamic>{'label': 'c'}],
        'rows': <dynamic>[
          <String, dynamic>{
            'label': 'r',
            'cells': <dynamic>[
              <String, dynamic>{'text': 'x', 'tone': -5},
            ],
          },
        ],
      });
      expect(grid.rows.single.cells.first!.tone, 0);
    });

    test('cell may be a plain string shorthand', () {
      final grid = PluginGridPayload.fromJson(<String, dynamic>{
        'columns': <dynamic>[<String, dynamic>{'label': 'c'}],
        'rows': <dynamic>[
          <String, dynamic>{'label': 'r', 'cells': <dynamic>['plain']},
        ],
      });
      expect(grid.rows.single.cells.first!.text, 'plain');
      expect(grid.rows.single.cells.first!.tone, 0);
    });

    test('parses highlighted row and column indices', () {
      final grid = PluginGridPayload.fromJson(<String, dynamic>{
        'activeColumn': 1,
        'activeRow': '3',
        'columns': <dynamic>[<String, dynamic>{'label': 'c'}],
        'rows': <dynamic>[<String, dynamic>{'label': 'r'}],
      });
      expect(grid.activeColumn, 1);
      expect(grid.activeRow, 3);
    });

    test('parses individual highlighted cells and answers membership', () {
      final grid = PluginGridPayload.fromJson(<String, dynamic>{
        'activeCells': <dynamic>[
          <String, dynamic>{'row': 0, 'column': 1},
          <String, dynamic>{'row': '2', 'column': '3'},
          <String, dynamic>{'row': -1, 'column': 0}, // malformed, dropped
          'not-a-map',
        ],
        'columns': <dynamic>[<String, dynamic>{'label': 'c'}],
        'rows': <dynamic>[<String, dynamic>{'label': 'r'}],
      });
      expect(grid.activeCells.length, 2);
      expect(grid.isCellActive(0, 1), isTrue);
      expect(grid.isCellActive(2, 3), isTrue);
      expect(grid.isCellActive(1, 0), isFalse);
      expect(grid.activeCells.first,
          PluginGridCellRef(row: 0, column: 1));
    });

    test('active indices default to -1 when absent', () {
      final grid = PluginGridPayload.fromJson(<String, dynamic>{
        'columns': <dynamic>[<String, dynamic>{'label': 'c'}],
      });
      expect(grid.activeColumn, -1);
      expect(grid.activeRow, -1);
      expect(grid.activeCells, isEmpty);
      expect(grid.isCellActive(0, 0), isFalse);
    });

    test('parses actions that reuse the generic openForm seam', () {
      final grid = PluginGridPayload.fromJson(<String, dynamic>{
        'columns': <dynamic>[<String, dynamic>{'label': 'c'}],
        'actions': <dynamic>[
          <String, dynamic>{
            'id': 'add',
            'label': 'Add',
            'icon': 'add',
            'openForm': <String, dynamic>{
              'getHandler': 'getForm',
              'saveHandler': 'saveForm',
              'basePayload': <String, dynamic>{'kind': 'cell'},
            },
          },
        ],
      });
      expect(grid.actions.single.label, 'Add');
      expect(grid.actions.single.icon, 'add');
      expect(grid.actions.single.openForm!.getHandler, 'getForm');
    });

    test('anchor is a plain navigation handle', () {
      final grid = PluginGridPayload.fromJson(<String, dynamic>{
        'anchor': 'grid',
        'columns': <dynamic>[<String, dynamic>{'label': 'c'}],
      });
      expect(grid.anchor, 'grid');
    });
  });
}
