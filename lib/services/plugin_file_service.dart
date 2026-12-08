import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

/// A file the plugin may reference by opaque id. Bytes never enter the JS
/// heap: the host keeps the path and the plugin only ever holds [id].
class PluginFileHandle {
  PluginFileHandle({
    required this.id,
    required this.path,
    required this.name,
    required this.size,
    required this.mime,
    required this.temp,
    required this.expiresAt,
  });

  final String id;
  final String path;
  final String name;
  final int size;
  final String mime;

  /// True for files the host created via `fs.temp` (safe to delete on expiry);
  /// false for user-picked originals, which are never deleted by the host.
  final bool temp;
  DateTime expiresAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'size': size,
        'mime': mime,
      };
}

/// Host-only resolution of a handle to its on-disk location.
///
/// The gateway streams a `bodyFile` upload straight from this path, so a large
/// file never has to be read into memory just to be sent.
class PluginFilePath {
  const PluginFilePath({
    required this.path,
    required this.length,
    required this.name,
    required this.mime,
  });

  final String path;
  final int length;
  final String name;
  final String mime;
}

/// Resolves a picker request to a list of absolute file paths, or null when
/// the user cancels. Injectable so the service is unit-testable headlessly.
typedef FilePickerFn = Future<List<String>?> Function(Map<String, dynamic> opts);

/// File-handle registry for the plugin API.
///
/// This is the only sanctioned way for a plugin to touch device files. The
/// plugin receives opaque ids; the host reads/writes bytes. Handles are short
/// lived (5 minutes, refreshed on use) and scoped per plugin, so a plugin can
/// never enumerate the filesystem or reach another plugin's files.
class PluginFileService {
  PluginFileService({Directory? root, FilePickerFn? picker})
      : _root = root ?? Directory('${Directory.systemTemp.path}/todo_plugin_files'),
        _picker = picker;

  static const Duration handleTtl = Duration(minutes: 5);

  final Directory _root;
  final FilePickerFn? _picker;
  final Map<String, Map<String, PluginFileHandle>> _handles =
      <String, Map<String, PluginFileHandle>>{};
  int _seq = 0;
  bool _available = true;

  /// False once the platform picker proved unusable (its plugin is not
  /// registered on this platform). A plugin should check
  /// `capabilities.has('files')` instead of assuming `fs.pick` always works.
  bool get available => _available;

  Map<String, PluginFileHandle> _bucket(String pluginId) =>
      _handles.putIfAbsent(pluginId, () => <String, PluginFileHandle>{});

  String _safe(String value) => value.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');

  Directory _dirFor(String pluginId) =>
      Directory('${_root.path}/${_safe(pluginId)}');

  Future<Directory> _ensureDir(String pluginId) async {
    final dir = _dirFor(pluginId);
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  String _newId() => 'f_${DateTime.now().microsecondsSinceEpoch}_${_seq++}';

  Future<PluginFileHandle> _register(
    String pluginId,
    String path, {
    String? name,
    required bool temp,
  }) async {
    final file = File(path);
    final length = await file.length();
    final resolvedName = name ?? path.split('/').last;
    final handle = PluginFileHandle(
      id: _newId(),
      path: path,
      name: resolvedName,
      size: length,
      mime: _mimeFor(resolvedName),
      temp: temp,
      expiresAt: DateTime.now().add(handleTtl),
    );
    _bucket(pluginId)[handle.id] = handle;
    return handle;
  }

  /// Drops expired handles, deleting only host-created temp files.
  Future<void> _sweep(String pluginId) async {
    final bucket = _bucket(pluginId);
    final now = DateTime.now();
    final expired = bucket.values.where((h) => h.expiresAt.isBefore(now)).toList();
    for (final handle in expired) {
      bucket.remove(handle.id);
      if (handle.temp) {
        try {
          final file = File(handle.path);
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    }
  }

  Future<Map<String, dynamic>> pick(String pluginId, Map<String, dynamic> opts) async {
    await _sweep(pluginId);
    final List<String>? paths;
    try {
      paths = await (_picker ?? _defaultPick)(opts);
    } on MissingPluginException {
      // No picker plugin registered for this platform: report it instead of
      // throwing into the sandbox.
      _available = false;
      return <String, dynamic>{
        'cancelled': true,
        'files': <dynamic>[],
        'error': 'file picker unavailable',
      };
    } catch (e) {
      return <String, dynamic>{
        'cancelled': true,
        'files': <dynamic>[],
        'error': '$e',
      };
    }
    if (paths == null) return <String, dynamic>{'cancelled': true, 'files': <dynamic>[]};
    final maxBytes = (opts['maxBytes'] as num?)?.toInt();
    final out = <Map<String, dynamic>>[];
    for (final path in paths) {
      try {
        final handle = await _register(pluginId, path, temp: false);
        if (maxBytes != null && handle.size > maxBytes) {
          _bucket(pluginId).remove(handle.id);
          continue;
        }
        out.add(handle.toJson());
      } catch (_) {}
    }
    return <String, dynamic>{'cancelled': false, 'files': out};
  }

  Map<String, dynamic>? info(String pluginId, String id) =>
      _bucket(pluginId)[id]?.toJson();

  List<Map<String, dynamic>> snapshot(String pluginId) {
    final now = DateTime.now();
    return _bucket(pluginId)
        .values
        .where((h) => !h.expiresAt.isBefore(now))
        .map((h) => h.toJson())
        .toList();
  }

  Future<Map<String, dynamic>> read(
    String pluginId,
    String id,
    Map<String, dynamic> opts,
  ) async {
    final handle = _bucket(pluginId)[id];
    if (handle == null) return <String, dynamic>{'error': 'unknown file handle'};
    handle.expiresAt = DateTime.now().add(handleTtl);
    try {
      final file = File(handle.path);
      final total = await file.length();
      final offset = (opts['offset'] as num?)?.toInt() ?? 0;
      final length = (opts['length'] as num?)?.toInt();
      final start = offset.clamp(0, total);
      final end = length == null ? total : (start + length).clamp(start, total);
      // Only the requested range is read from disk, so a range read on a large
      // file stays cheap instead of loading the whole file first.
      final builder = BytesBuilder(copy: false);
      await for (final chunk in file.openRead(start, end)) {
        builder.add(chunk);
      }
      final slice = builder.takeBytes();
      final as = (opts['as'] as String?) ?? 'base64';
      return <String, dynamic>{
        'encoding': as,
        'size': slice.length,
        'data': as == 'utf8' ? utf8.decode(slice, allowMalformed: true) : base64Encode(slice),
      };
    } catch (e) {
      return <String, dynamic>{'error': '$e'};
    }
  }

  /// Host-only: resolves a handle to its path and current size without reading
  /// a single byte, refreshing the TTL. The gateway uses this to stream a
  /// `bodyFile` upload from disk. Returns null when the handle is unknown or
  /// the file can no longer be stat'ed.
  Future<PluginFilePath?> resolvePath(String pluginId, String id) async {
    final handle = _bucket(pluginId)[id];
    if (handle == null) return null;
    handle.expiresAt = DateTime.now().add(handleTtl);
    try {
      final length = await File(handle.path).length();
      return PluginFilePath(
        path: handle.path,
        length: length,
        name: handle.name,
        mime: handle.mime,
      );
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> temp(String pluginId, Map<String, dynamic> opts) async {
    final name = (opts['name'] as String?)?.trim();
    final data = opts['data'] as String?;
    if (name == null || name.isEmpty || data == null) {
      return <String, dynamic>{'error': 'name and data are required'};
    }
    try {
      final dir = await _ensureDir(pluginId);
      final safeName = _safe(name);
      final path = '${dir.path}/${DateTime.now().microsecondsSinceEpoch}_$safeName';
      await File(path).writeAsBytes(base64Decode(data), flush: true);
      final handle = await _register(pluginId, path, name: name, temp: true);
      return handle.toJson();
    } catch (e) {
      return <String, dynamic>{'error': '$e'};
    }
  }

  Future<bool> remove(String pluginId, String id) async {
    final handle = _bucket(pluginId).remove(id);
    if (handle == null) return false;
    if (handle.temp) {
      try {
        final file = File(handle.path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    return true;
  }

  Future<List<String>?> _defaultPick(Map<String, dynamic> opts) async {
    final accept = (opts['accept'] as List? ?? const <dynamic>[])
        .map((e) => '$e')
        .where((e) => e.isNotEmpty)
        .toList();
    var type = FileType.any;
    List<String>? extensions;
    if (accept.isNotEmpty) {
      if (accept.any((a) => a.startsWith('image/'))) {
        type = FileType.image;
      } else {
        type = FileType.custom;
        extensions = accept
            .map((a) => a.startsWith('.') ? a.substring(1) : a)
            .where((a) => !a.contains('/'))
            .toList();
        if (extensions.isEmpty) {
          type = FileType.any;
          extensions = null;
        }
      }
    }
    final result = await FilePicker.platform.pickFiles(
      allowMultiple: opts['multiple'] == true,
      type: type,
      allowedExtensions: extensions,
      withData: false,
    );
    if (result == null) return null;
    return result.files.map((f) => f.path).whereType<String>().toList();
  }

  static const Map<String, String> _mimeByExt = <String, String>{
    'pdf': 'application/pdf',
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'ppt': 'application/vnd.ms-powerpoint',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'xls': 'application/vnd.ms-excel',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'md': 'text/markdown',
    'txt': 'text/plain',
    'html': 'text/html',
    'epub': 'application/epub+zip',
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'webp': 'image/webp',
    'gif': 'image/gif',
    'mp3': 'audio/mpeg',
    'wav': 'audio/wav',
    'm4a': 'audio/mp4',
  };

  static String _mimeFor(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return 'application/octet-stream';
    return _mimeByExt[name.substring(dot + 1).toLowerCase()] ??
        'application/octet-stream';
  }
}
