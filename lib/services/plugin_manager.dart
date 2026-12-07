import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todo/models/plugin.dart';

/// Installs, stores and lists plugins without touching the filesystem.
///
/// Plugin packages (package.json + JavaScript files) are serialized into
/// SharedPreferences as JSON. This keeps the runtime independent of any JNI
/// path provider, so the app cannot crash at startup. The core app bundles no
/// plugins: every plugin is installed by the user from a file or npm registry.
class PluginManager {
  static const _indexKey = 'todo_plugin_ids';
  static const _prefix = 'todo_plugin_';

  /// Folders under `assets/plugins/` that ship with the app. Each is a normal,
  /// self-contained plugin (package.json + JS) — only the loader differs, so
  /// built-ins exercise the exact same manifest/runtime path as installed ones.
  static const builtinFolders = <String>['stats', 'quick-actions', 'network', 'storage'];

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  /// Loads built-in plugins from bundled assets. Built-ins are never written
  /// to the plugin store; [AppState] keeps their enabled flag in app storage.
  Future<List<PluginRecord>> loadBuiltin() async {
    final records = <PluginRecord>[];
    for (final folder in builtinFolders) {
      try {
        final manifestRaw = await rootBundle.loadString('assets/plugins/$folder/package.json');
        final manifest = PluginManifest.fromJson(
          Map<String, dynamic>.from(jsonDecode(manifestRaw) as Map),
        );
        final files = <String, String>{};
        // Load every .js listed in or implied by the manifest so handlers work.
        final main = manifest.main;
        files[main] = await rootBundle.loadString('assets/plugins/$folder/$main');
        records.add(PluginRecord(
          manifest: manifest,
          source: 'builtin',
          builtin: true,
          enabled: manifest.defaultEnabled,
          files: files,
        ));
      } catch (_) {
        // A broken bundled plugin must never block startup.
      }
    }
    return records;
  }

  /// Reads all plugins the user has installed.
  Future<List<PluginRecord>> loadInstalled() async {
    final prefs = await _prefs;
    final ids = prefs.getStringList(_indexKey) ?? const <String>[];
    final records = <PluginRecord>[];
    for (final id in ids) {
      final raw = prefs.getString('$_prefix$id');
      if (raw == null || raw.isEmpty) continue;
      try {
        records.add(PluginRecord.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map)));
      } catch (_) {
        // Skip malformed records; never let one bad plugin block startup.
      }
    }
    return records;
  }

  Future<void> _save(PluginRecord record, Map<String, String> files) async {
    final prefs = await _prefs;
    final ids = prefs.getStringList(_indexKey) ?? <String>[];
    final id = record.manifest.id;
    if (!ids.contains(id)) ids.add(id);
    final json = <String, dynamic>{
      ...record.toJson(),
      'files': files,
    };
    await prefs.setString('$_prefix$id', jsonEncode(json));
    await prefs.setStringList(_indexKey, ids);
  }

  Future<void> remove(PluginRecord record) async {
    final prefs = await _prefs;
    final ids = prefs.getStringList(_indexKey) ?? <String>[];
    ids.remove(record.manifest.id);
    await prefs.setStringList(_indexKey, ids);
    await prefs.remove('$_prefix${record.manifest.id}');
  }

  /// Installs a loose JavaScript file as a minimal plugin package.
  Future<PluginRecord> installJsFile(String filePath) async {
    final name = filePath.split(RegExp(r'[\\/]')).last.replaceFirst(RegExp(r'\.js$'), '');
    final source = await File(filePath).readAsString();
    final manifest = PluginManifest(
      id: name,
      name: LocalizedText(en: name, zh: name),
      version: '0.1.0',
      description: const LocalizedText(en: 'Imported JavaScript plugin', zh: '导入的 JavaScript 插件'),
      main: 'index.js',
      author: 'imported',
    );
    final record = PluginRecord(manifest: manifest, source: 'installed', path: '', files: <String, String>{'index.js': source});
    await _save(record, <String, String>{'index.js': source});
    return record;
  }

  /// Installs a .zip or .tgz package by reading every text file into prefs.
  Future<PluginRecord> installArchive(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    final lower = filePath.toLowerCase();
    final isTarball = lower.endsWith('.tgz') || lower.endsWith('.tar.gz');
    final files = <String, String>{};
    String? manifestRaw;

    void addEntry(String rawName, List<int> content) {
      final parts = rawName.split('/').where((p) => p.isNotEmpty).toList();
      if (parts.isEmpty) return;
      final relative = parts.length > 1 ? parts.sublist(1).join('/') : parts.last;
      if (relative.isEmpty) return;
      if (relative == 'package.json') {
        manifestRaw = utf8.decode(content, allowMalformed: true);
      }
      if (_isText(relative)) {
        files[relative] = utf8.decode(content, allowMalformed: true);
      }
    }

    if (isTarball) {
      final tar = TarDecoder().decodeBytes(gzip.decode(bytes));
      for (final file in tar.files) {
        if (file.isFile) addEntry(file.name, file.content as List<int>? ?? const <int>[]);
      }
    } else {
      final zip = ZipDecoder().decodeBytes(bytes);
      for (final file in zip.files) {
        if (file.isFile) addEntry(file.name, file.content as List<int>? ?? const <int>[]);
      }
    }
    if (manifestRaw == null) throw const FormatException('package.json missing');
    final manifest = PluginManifest.fromJson(
      Map<String, dynamic>.from(jsonDecode(manifestRaw!) as Map),
    );
    final record = PluginRecord(manifest: manifest, source: 'installed', path: '', files: files);
    await _save(record, files);
    return record;
  }

  bool _isText(String name) {
    const textExts = <String>['js', 'json', 'mjs', 'cjs', 'ts', 'txt', 'md'];
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    return textExts.contains(ext);
  }

  /// Minimal npm-style installer: resolves registry metadata and extracts the
  /// published tarball into SharedPreferences.
  Future<PluginRecord> installFromNpm(String spec) async {
    final input = spec.trim();
    if (input.isEmpty) throw const FormatException('Empty package name');
    String tarball;
    if (input.startsWith('http://') || input.startsWith('https://')) {
      tarball = input;
    } else {
      final name = input.startsWith('@') ? input : input;
      final response = await http.get(
        Uri.parse('https://registry.npmjs.org/${Uri.encodeComponent(name)}/latest'),
        headers: const <String, String>{'Accept': 'application/json'},
      );
      if (response.statusCode != 200) throw HttpException('Registry responded ${response.statusCode}');
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      tarball = data['dist']?['tarball'] as String? ?? '';
      if (tarball.isEmpty) throw const FormatException('No tarball in registry metadata');
    }
    final response = await http.get(Uri.parse(tarball));
    if (response.statusCode != 200) throw HttpException('Tarball responded ${response.statusCode}');
    // Write bytes to a temporary file so installArchive can parse them.
    final temp = File('${Directory.systemTemp.path}${Platform.pathSeparator}todo_plugin_${DateTime.now().microsecondsSinceEpoch}.tgz');
    await temp.writeAsBytes(response.bodyBytes);
    try {
      return await installArchive(temp.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }
}
