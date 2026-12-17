import 'package:flutter_test/flutter_test.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/models/plugin_card.dart';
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
}
