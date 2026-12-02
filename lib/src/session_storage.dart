/// Pluggable async session persistence.
///
/// Pass a wrapper around `FlutterSecureStorage` or `SharedPreferences` in
/// Flutter apps; defaults to [MemorySessionStorage].
abstract class SessionStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// In-memory session storage (default for tests and ephemeral sessions).
class MemorySessionStorage implements SessionStorage {
  final Map<String, String> _store = <String, String>{};

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async {
    _store[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _store.remove(key);
  }
}
