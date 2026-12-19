import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/models/plugin.dart';
import 'package:todo/models/plugin_card.dart';

void main() {
  group('generic card payload', () {
    test('parses all generic sections with no business semantics', () {
      final payload = PluginCardPayload.fromJson(<String, dynamic>{
        'metrics': <dynamic>[
          <String, dynamic>{'label': 'Due today', 'value': 12, 'icon': 'today'},
        ],
        'progress': <String, dynamic>{'value': 12, 'total': 300, 'label': 'REVIEWED'},
        'chart': <String, dynamic>{
          'points': <dynamic>[1, 3, 2, 7],
          'label': 'TREND',
        },
        'calendar': <String, dynamic>{
          'month': '2026-12',
          'days': <dynamic>[
            <String, dynamic>{'date': '2026-12-04', 'value': 214},
          ],
          'heatLevels': <dynamic>[30, 60, 120],
        },
        'actions': <dynamic>[
          <String, dynamic>{
            'id': 'start',
            'label': 'Start',
            'handler': 'getForm',
            'openForm': <String, dynamic>{
              'getHandler': 'getForm',
              'saveHandler': 'saveForm',
              'basePayload': <String, dynamic>{'kind': 'vocab'},
            },
          },
        ],
      });

      expect(payload.hasGenericContent, isTrue);
      expect(payload.metrics.single.label, 'Due today');
      expect(payload.metrics.single.value, '12');
      expect(payload.progress!.label, 'REVIEWED');
      expect(payload.chart!.points, <num>[1, 3, 2, 7]);
      expect(payload.calendar!.heatLevels, <num>[30, 60, 120]);
      expect(payload.actions.single.openForm!.getHandler, 'getForm');
      expect(payload.actions.single.openForm!.basePayload['kind'], 'vocab');
    });

    test('legacy {done,total,streakDays} is NOT misread as generic content', () {
      final payload = PluginCardPayload.fromJson(<String, dynamic>{
        'done': 2,
        'total': 5,
        'streakDays': 3,
      });
      expect(payload.hasGenericContent, isFalse);
      expect(payload.progress, isNull);
    });

    test('empty handler result has no generic content', () {
      final payload = PluginCardPayload.fromJson(<String, dynamic>{});
      expect(payload.isEmpty, isTrue);
      expect(payload.hasGenericContent, isFalse);
    });
  });

  group('heat calendar', () {
    test('uses host default levels when none supplied', () {
      final cal = PluginCardCalendar.fromJson(<String, dynamic>{
        'days': <dynamic>[
          <String, dynamic>{'date': '2026-12-01', 'value': 200},
        ],
      })!;
      expect(cal.heatLevels, kDefaultHeatLevels);
      expect(cal.levelOf(0), 0);
      expect(cal.levelOf(29), 1);
      expect(cal.levelOf(30), 2);
      expect(cal.levelOf(60), 3);
      expect(cal.levelOf(120), 3);
    });

    test('honours per-card threshold override', () {
      final cal = PluginCardCalendar.fromJson(<String, dynamic>{
        'days': <dynamic>[
          <String, dynamic>{'date': '2026-12-01', 'value': 5},
        ],
        'heatLevels': <dynamic>[1, 3, 5],
      })!;
      expect(cal.levelOf(1), 2);
      expect(cal.levelOf(3), 3);
    });

    test('defaults to strip layout (historical behaviour)', () {
      final cal = PluginCardCalendar.fromJson(<String, dynamic>{
        'days': <dynamic>[
          <String, dynamic>{'date': '2026-12-01', 'value': 5},
        ],
      })!;
      expect(cal.layout, kCalendarLayoutStrip);
      expect(cal.isMonth, isFalse);
    });

    test('parses month layout with achieved/tracked summary', () {
      final cal = PluginCardCalendar.fromJson(<String, dynamic>{
        'layout': 'month',
        'month': '2026-12',
        'days': <dynamic>[
          <String, dynamic>{'date': '2026-12-19', 'value': 45, 'today': true},
        ],
        'achieved': 8,
        'tracked': 30,
      })!;
      expect(cal.layout, kCalendarLayoutMonth);
      expect(cal.isMonth, isTrue);
      expect(cal.month, '2026-12');
      expect(cal.days.single.date, '2026-12-19');
      expect(cal.days.single.today, isTrue);
      expect(cal.achieved, 8);
      expect(cal.tracked, 30);
    });

    test('a date-only cell (no value) is valid for month layout', () {
      final cal = PluginCardCalendar.fromJson(<String, dynamic>{
        'layout': 'month',
        'days': <dynamic>[
          <String, dynamic>{'date': '2026-12-01'},
        ],
      })!;
      expect(cal.days.single.date, '2026-12-01');
      expect(cal.days.single.value, 0);
    });

    test('a value-only cell (no date) is still valid for strip layout', () {
      final cal = PluginCardCalendar.fromJson(<String, dynamic>{
        'days': <dynamic>[
          <String, dynamic>{'value': 40},
        ],
      })!;
      expect(cal.days.single.date, isEmpty);
      expect(cal.days.single.value, 40);
    });
  });

  group('openForm request', () {
    test('requires both handlers; empty block never pops a form', () {
      expect(PluginOpenForm.fromJson(<String, dynamic>{}), isNull);
      expect(
        PluginOpenForm.fromJson(<String, dynamic>{'getHandler': 'g'}),
        isNull,
      );
      final spec = PluginOpenForm.fromJson(<String, dynamic>{
        'getHandler': 'g',
        'saveHandler': 's',
      });
      expect(spec, isNotNull);
      expect(spec!.basePayload, isEmpty);
    });

    test('round-trips through JSON', () {
      final spec = PluginOpenForm(
        getHandler: 'g',
        saveHandler: 's',
        basePayload: <String, dynamic>{'kind': 'vocab'},
      );
      final decoded = PluginOpenForm.fromJson(jsonDecode(jsonEncode(spec.toJson())));
      expect(decoded!.saveHandler, 's');
      expect(decoded.basePayload['kind'], 'vocab');
    });
  });

  group('tab role declaration', () {
    test('parses primary/secondary/closable and round-trips', () {
      final tab = PluginTab.fromJson(<String, dynamic>{
        'id': 't1',
        'title': 'Tab',
        'role': 'secondary',
        'closable': true,
      }, 'plugin');
      expect(tab.role, PluginTabRole.secondary);
      expect(tab.closable, isTrue);
      final encoded = jsonEncode(tab.toJson());
      expect(encoded, contains('"role":"secondary"'));
      expect(encoded, contains('"closable":true'));
    });

    test('unspecified role stays null for positional fallback', () {
      final tab = PluginTab.fromJson(<String, dynamic>{
        'id': 't1',
        'title': 'Tab',
      }, 'plugin');
      expect(tab.role, isNull);
      expect(tab.closable, isFalse);
    });
  });

  test('manifest parses generic cards contribution', () {
    final json = jsonDecode('''
    {
      "name": "todo-sample",
      "version": "0.1.0",
      "main": "index.js",
      "todoPlugin": {
        "id": "sample",
        "displayName": "Sample",
        "contributes": {
          "cards": [
            { "id": "review", "title": "Review", "handler": "renderCard" }
          ]
        }
      }
    }
    ''') as Map<String, dynamic>;
    final manifest = PluginManifest.fromJson(json);
    expect(manifest.cards.single.id, 'review');
    expect(manifest.cards.single.handler, 'renderCard');
    expect(jsonEncode(manifest.toJson()), contains('"cards"'));
  });
}
