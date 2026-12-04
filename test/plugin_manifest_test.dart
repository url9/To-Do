import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:todo/models/plugin.dart';

void main() {
  test('parses a standard package.json with todoPlugin section', () {
    final json = jsonDecode('''
    {
      "name": "todo-sample",
      "version": "0.1.0",
      "main": "index.js",
      "todoPlugin": {
        "id": "sample",
        "displayName": { "en": "Sample", "zh": "示例" },
        "contributes": {
          "tabs": [
            { "id": "sample", "title": { "en": "Sample", "zh": "示例" }, "icon": "bolt" }
          ],
          "goals": [
            {
              "id": "focus",
              "category": "focus",
              "weeklyMinutes": 600,
              "title": { "en": "Deep work", "zh": "深度专注" },
              "hint": { "en": "Build", "zh": "动手" }
            }
          ]
        }
      }
    }
    ''') as Map<String, dynamic>;
    final manifest = PluginManifest.fromJson(json);
    expect(manifest.id, 'sample');
    expect(manifest.name.get('zh'), '示例');
    expect(manifest.goals.single.weeklyMinutes, 600);
    expect(manifest.actions, isEmpty);
    expect(manifest.tabs.single.id, 'sample');
    expect(manifest.tabs.single.icon, 'bolt');
    expect(manifest.tabs.single.pluginId, 'sample');
    expect(manifest.tabHandler, isNull);
    expect(jsonEncode(manifest.toJson()), contains('tabs'));
    expect(jsonEncode(manifest.toJson()), isNot(contains('"tab"')));
  });

  test('parses the tab handler contribution and round-trips it', () {
    final json = jsonDecode('''
    {
      "name": "todo-sample",
      "version": "0.2.0",
      "main": "index.js",
      "todoPlugin": {
        "id": "sample",
        "displayName": { "en": "Sample", "zh": "示例" },
        "contributes": {
          "tab": { "handler": "tabView" },
          "goals": []
        }
      }
    }
    ''') as Map<String, dynamic>;
    final manifest = PluginManifest.fromJson(json);
    expect(manifest.tabHandler, 'tabView');
    final encoded = jsonEncode(manifest.toJson());
    expect(encoded, contains('"tab"'));
    expect(encoded, contains('tabView'));
  });
}
