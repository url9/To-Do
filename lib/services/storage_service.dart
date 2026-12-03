import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local persistence backed by SharedPreferences.
///
/// SharedPreferences uses a regular MethodChannel that is always registered,
/// so the app never depends on a JNI-backed plugin at startup. A single JSON
/// blob keeps the app easy to back up and portable.
class StorageService {
  StorageService({this.key = 'app_state'});

  final String key;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<Map<String, dynamic>?> load() async {
    try {
      final prefs = await _prefs;
      final raw = prefs.getString(key);
      if (raw == null || raw.trim().isEmpty) return null;
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(Map<String, dynamic> data) async {
    final prefs = await _prefs;
    await prefs.setString(key, jsonEncode(data));
  }

  Future<String?> exportData() async {
    final result = await FilePicker.platform.saveFile(
      dialogTitle: 'Export To Do data',
      fileName: 'to-do-backup.json',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (result == null) return null;
    final prefs = await _prefs;
    final raw = prefs.getString(key);
    if (raw == null) return null;
    await File(result).writeAsString(raw);
    return result;
  }

  Future<Map<String, dynamic>?> importData() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (result == null || result.files.single.path == null) return null;
    final raw = await File(result.files.single.path!).readAsString();
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }
}
