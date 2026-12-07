import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Backend boundary for secret storage.
///
/// The production backend is backed by the platform keystore
/// (`flutter_secure_storage`: Android EncryptedSharedPreferences / iOS
/// Keychain). Splitting the backend out keeps the secret semantics testable
/// with an in-memory fake and no platform channel.
abstract class SecureStoreBackend {
  Future<void> write(String key, String value);
  Future<String?> read(String key);
  Future<void> delete(String key);

  /// All stored keys (opaque; the service filters by its own prefix).
  Future<Set<String>> keys();
}

/// Platform-backed implementation. Secrets never touch SharedPreferences or
/// the app-state JSON; they live only in the OS keystore.
class FlutterSecureStoreBackend implements SecureStoreBackend {
  FlutterSecureStoreBackend([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  final FlutterSecureStorage _storage;

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<Set<String>> keys() async => (await _storage.readAll()).keys.toSet();
}

/// Per-plugin secret storage with a write-only contract.
///
/// The bridge exposes `secrets.set/remove/list`, never `get`: a plugin can
/// store a credential and reference it through a declared remote, but cannot
/// read the plaintext back out. That keeps a compromised plugin from exfiltrating
/// another secret it happens to know the name of, and stops secret values from
/// ever entering the injectable snapshot or `exportData`.
class SecureStoreService {
  SecureStoreService({SecureStoreBackend? backend})
      : _backend = backend ?? FlutterSecureStoreBackend();

  final SecureStoreBackend _backend;

  static const String _prefix = 'todo.secret.';

  String _key(String pluginId, String name) => '$_prefix$pluginId.$name';

  Future<void> set(String pluginId, String name, String value) async {
    if (pluginId.isEmpty || name.isEmpty) return;
    await _backend.write(_key(pluginId, name), value);
  }

  Future<void> remove(String pluginId, String name) async {
    if (pluginId.isEmpty || name.isEmpty) return;
    await _backend.delete(_key(pluginId, name));
  }

  /// Reads one secret for host-side use (remote header injection). Never
  /// exposed to plugin JavaScript.
  Future<String?> get(String pluginId, String name) =>
      _backend.read(_key(pluginId, name));

  /// Names of all secrets set by [pluginId] (no values).
  Future<Set<String>> names(String pluginId) async {
    final prefix = '$_prefix$pluginId.';
    final all = await _backend.keys();
    return all
        .where((key) => key.startsWith(prefix))
        .map((key) => key.substring(prefix.length))
        .where((name) => name.isNotEmpty)
        .toSet();
  }

  /// Resolves a map of header -> secret-name for a remote call. Missing
  /// secrets are simply omitted so the request fails loudly upstream rather
  /// than sending a blank credential.
  Future<Map<String, String>> resolve(
    String pluginId,
    Map<String, String> headerToSecret,
  ) async {
    final out = <String, String>{};
    for (final entry in headerToSecret.entries) {
      final value = await get(pluginId, entry.value);
      if (value != null) out[entry.key] = value;
    }
    return out;
  }
}
