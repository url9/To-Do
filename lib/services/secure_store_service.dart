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
///
/// The keystore is a platform capability: on a platform where the secure
/// storage plugin is not registered (or the OS keystore is unavailable) every
/// operation degrades to a no-op instead of throwing. [available] reports that
/// state and [probe] establishes it once at startup, so a plugin can check
/// `capabilities.has('secrets')` before it promises the user a credential.
class SecureStoreService {
  SecureStoreService({SecureStoreBackend? backend})
      : _backend = backend ?? FlutterSecureStoreBackend();

  final SecureStoreBackend _backend;
  bool _available = true;

  static const String _prefix = 'todo.secret.';

  /// False once the backend proved unusable on this platform. Kept in sync by
  /// [probe] and by every failed operation.
  bool get available => _available;

  /// Checks the backend once without writing anything. Safe at startup.
  Future<bool> probe() async {
    try {
      await _backend.keys();
      _available = true;
    } catch (_) {
      _available = false;
    }
    return _available;
  }

  String _key(String pluginId, String name) => '$_prefix$pluginId.$name';

  /// Writes a secret. Returns false (and marks the store unavailable) instead
  /// of throwing when the platform keystore cannot be reached.
  Future<bool> set(String pluginId, String name, String value) async {
    if (pluginId.isEmpty || name.isEmpty) return false;
    try {
      await _backend.write(_key(pluginId, name), value);
      return true;
    } catch (_) {
      _available = false;
      return false;
    }
  }

  Future<bool> remove(String pluginId, String name) async {
    if (pluginId.isEmpty || name.isEmpty) return false;
    try {
      await _backend.delete(_key(pluginId, name));
      return true;
    } catch (_) {
      _available = false;
      return false;
    }
  }

  /// Reads one secret for host-side use (remote header injection). Never
  /// exposed to plugin JavaScript.
  Future<String?> get(String pluginId, String name) async {
    try {
      return await _backend.read(_key(pluginId, name));
    } catch (_) {
      _available = false;
      return null;
    }
  }

  /// Names of all secrets set by [pluginId] (no values). Empty when the
  /// keystore is unavailable.
  Future<Set<String>> names(String pluginId) async {
    final prefix = '$_prefix$pluginId.';
    final Set<String> all;
    try {
      all = await _backend.keys();
    } catch (_) {
      _available = false;
      return <String>{};
    }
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
