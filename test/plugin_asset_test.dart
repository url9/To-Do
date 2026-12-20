import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/services/plugin_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('asset path validation', () {
    test('accepts slash-separated safe segments', () {
      expect(PluginManager.isSafeAssetPath('badges/streak-7.png'), isTrue);
      expect(PluginManager.isSafeAssetPath('assets_2.badge'), isTrue);
      expect(PluginManager.isSafeAssetPath('a-b_c.d'), isTrue);
    });

    test('rejects traversal, absolute and malformed paths', () {
      for (final path in <String>[
        '',
        '/badges/a.png',
        'badges/../secret.png',
        '..',
        'badges//a.png',
        'badges/./a.png',
        r'badges\a.png',
        'badges/a.png?x=1',
        'badges/a b.png',
      ]) {
        expect(PluginManager.isSafeAssetPath(path), isFalse,
            reason: 'must reject "$path"');
      }
    });
  });

  group('resolveAssetBytes', () {
    const pluginId = 'home-cultivation';
    const rel = 'badges/streak-7.png';
    final bytes = utf8.encode('fake-image-bytes');
    final key = 'todo_plugin_asset_${pluginId}_assets_${rel.replaceAll('/', '_')}';

    test('hit: decodes a stored asset', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        key: base64Encode(bytes),
      });
      final manager = PluginManager();
      final resolved = await manager.resolveAssetBytes(pluginId, rel);
      expect(resolved, isNotNull);
      expect(resolved, bytes);
    });

    test('miss: missing pref returns null', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final manager = PluginManager();
      expect(await manager.resolveAssetBytes(pluginId, rel), isNull);
    });

    test('illegal path returns null without touching prefs', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        key: base64Encode(bytes),
      });
      final manager = PluginManager();
      expect(await manager.resolveAssetBytes(pluginId, 'badges/../secret.png'), isNull);
      expect(await manager.resolveAssetBytes(pluginId, '/badges/a.png'), isNull);
    });

    test('corrupt base64 returns null', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        key: '!!!not-base64!!!',
      });
      final manager = PluginManager();
      expect(await manager.resolveAssetBytes(pluginId, rel), isNull);
    });

    test('per-plugin isolation: another plugin cannot read the bytes', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        key: base64Encode(bytes),
      });
      final manager = PluginManager();
      expect(await manager.resolveAssetBytes('other-plugin', rel), isNull);
    });
  });

  group('archive asset lifecycle', () {
    late Directory tmpDir;
    late PluginManager manager;

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      manager = PluginManager();
      tmpDir = Directory.systemTemp.createTempSync('plugin_asset_test_');
    });

    tearDown(() {
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    });

    String makeArchive({
      required String id,
      required String imageContent,
    }) {
      final archive = Archive();
      archive.addFile(ArchiveFile.string(
        'home-cultivation/package.json',
        jsonEncode(<String, dynamic>{
          'name': id,
          'version': '1.0.0',
          'main': 'index.js',
          'todoPlugin': <String, dynamic>{
            'id': id,
            'displayName': id,
          },
        }),
      ));
      archive.addFile(ArchiveFile.string('home-cultivation/index.js', 'module.exports = {};'));
      archive.addFile(ArchiveFile.bytes(
        'home-cultivation/assets/badges/streak-7.png',
        utf8.encode(imageContent),
      ));
      final encoded = ZipEncoder().encode(archive);
      final path = '${tmpDir.path}/$id.zip';
      File(path).writeAsBytesSync(encoded);
      return path;
    }

    test('install extracts asset; reinstall refreshes bytes', () async {
      final path = makeArchive(id: 'p1', imageContent: 'v1');
      final record = await manager.installArchive(path);
      expect(record.manifest.id, 'p1');
      expect(record.files['assets/badges/streak-7.png'], PluginManager.assetMarker);
      expect(
        utf8.decode((await manager.resolveAssetBytes('p1', 'badges/streak-7.png'))!),
        'v1',
      );

      // Reinstall with new image content under the same id.
      final path2 = makeArchive(id: 'p1', imageContent: 'v2-longer');
      await manager.installArchive(path2);
      expect(
        utf8.decode((await manager.resolveAssetBytes('p1', 'badges/streak-7.png'))!),
        'v2-longer',
      );
    });

    test('uninstall clears all asset prefs for that plugin', () async {
      final path = makeArchive(id: 'p2', imageContent: 'secret');
      final record = await manager.installArchive(path);
      expect(await manager.resolveAssetBytes('p2', 'badges/streak-7.png'), isNotNull);

      await manager.remove(record);
      expect(await manager.resolveAssetBytes('p2', 'badges/streak-7.png'), isNull);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((k) => k.startsWith('todo_plugin_asset_p2_')),
        isEmpty,
      );
    });
  });
}
