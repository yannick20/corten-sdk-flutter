import 'dart:async';
import 'dart:convert';

import 'http_transport.dart';
import 'models.dart';
import 'session_storage.dart';

class AuthModule implements AuthCredentialsProvider {
  AuthModule({
    required HttpTransport http,
    required String? apiKey,
    required bool autoRefresh,
    required SessionStorage storage,
    required String storagePrefix,
  })  : _http = http,
        _apiKey = apiKey,
        _autoRefresh = autoRefresh,
        _storage = storage,
        _storageKey = '$storagePrefix:session';

  final HttpTransport _http;
  final String? _apiKey;
  final bool _autoRefresh;
  final SessionStorage _storage;
  final String _storageKey;

  TokenPair? _session;
  Future<bool>? _refreshInFlight;
  final StreamController<AuthState> _authController =
      StreamController<AuthState>.broadcast();

  /// Stream of authentication state changes — ideal for Flutter `StreamBuilder`.
  Stream<AuthState> get onAuthStateChange => _authController.stream;

  /// Current in-memory session (call [restoreSession] at app startup if using persistent storage).
  TokenPair? get currentSession => _session;

  @override
  String? get accessToken => _session?.accessToken;

  @override
  String? get apiKey => _apiKey;

  @override
  bool get canAutoRefresh =>
      _autoRefresh && _session != null && _apiKey != null && _apiKey.isNotEmpty;

  /// Loads a previously persisted session from [SessionStorage].
  Future<TokenPair?> restoreSession() async {
    final raw = await _storage.read(_storageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      _session = TokenPair.fromJson(decoded);
      return _session;
    } catch (_) {
      await _storage.delete(_storageKey);
      return null;
    }
  }

  Future<void> _persist(TokenPair? pair, AuthChangeEvent event) async {
    _session = pair;
    if (pair != null) {
      await _storage.write(_storageKey, jsonEncode(pair.toJson()));
    } else {
      await _storage.delete(_storageKey);
    }
    if (!_authController.isClosed) {
      _authController.add(AuthState(event: event, session: pair));
    }
  }

  Future<void> setSession(TokenPair? pair) => _persist(
        pair,
        pair != null ? AuthChangeEvent.signedIn : AuthChangeEvent.signedOut,
      );

  /// Refreshes the JWT with a concurrency mutex so parallel 401s trigger only one rotation.
  @override
  Future<bool> refreshTokens([DeviceMetadata? device]) {
    if (_session == null || _apiKey == null || _apiKey.isEmpty) {
      return Future<bool>.value(false);
    }
    final existing = _refreshInFlight;
    if (existing != null) return existing;

    final future = () async {
      try {
        final data = await _http.requestJson(
          method: 'POST',
          path: '/v1/auth/refresh',
          auth: AuthMode.apiKey,
          body: <String, dynamic>{
            'refresh_token': _session!.refreshToken,
            if (device != null) ...device.toJson(),
          },
        );
        final pair = TokenPair.fromJson(Map<String, dynamic>.from(data as Map));
        await _persist(pair, AuthChangeEvent.tokenRefreshed);
        return true;
      } catch (_) {
        await _persist(null, AuthChangeEvent.signedOut);
        return false;
      } finally {
        _refreshInFlight = null;
      }
    }();

    _refreshInFlight = future;
    return future;
  }

  Future<TokenPair> signup({
    required String email,
    required String password,
  }) async {
    final data = await _http.requestJson(
      method: 'POST',
      path: '/v1/auth/signup',
      auth: AuthMode.apiKey,
      body: {'email': email, 'password': password},
    );
    final pair = TokenPair.fromJson(Map<String, dynamic>.from(data as Map));
    await _persist(pair, AuthChangeEvent.signedIn);
    return pair;
  }

  Future<TokenPair> login({
    required String email,
    required String password,
    DeviceMetadata? device,
  }) async {
    final data = await _http.requestJson(
      method: 'POST',
      path: '/v1/auth/login',
      auth: AuthMode.apiKey,
      body: <String, dynamic>{
        'email': email,
        'password': password,
        if (device != null) ...device.toJson(),
      },
    );
    final pair = TokenPair.fromJson(Map<String, dynamic>.from(data as Map));
    await _persist(pair, AuthChangeEvent.signedIn);
    return pair;
  }

  Future<TokenPair> refresh([DeviceMetadata? device]) async {
    final current = _session?.refreshToken;
    if (current == null) {
      throw StateError('No refresh token available');
    }
    final data = await _http.requestJson(
      method: 'POST',
      path: '/v1/auth/refresh',
      auth: AuthMode.apiKey,
      body: <String, dynamic>{
        'refresh_token': current,
        if (device != null) ...device.toJson(),
      },
    );
    final pair = TokenPair.fromJson(Map<String, dynamic>.from(data as Map));
    await _persist(pair, AuthChangeEvent.tokenRefreshed);
    return pair;
  }

  Future<void> logout() async {
    final token = _session?.refreshToken;
    await _persist(null, AuthChangeEvent.signedOut);
    if (token != null) {
      await _http.requestJson(
        method: 'POST',
        path: '/v1/auth/logout',
        auth: AuthMode.none,
        body: {'refresh_token': token},
      );
    }
  }

  Future<void> logoutAll() async {
    await _http.requestJson(
      method: 'POST',
      path: '/v1/auth/logout-all',
      auth: AuthMode.user,
    );
    await _persist(null, AuthChangeEvent.signedOut);
  }

  Future<List<SessionInfo>> sessions() async {
    final data = await _http.requestJson(
      method: 'GET',
      path: '/v1/auth/sessions',
      auth: AuthMode.user,
    );
    return (data as List<dynamic>)
        .map((e) => SessionInfo.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> revokeSession(String sessionId) async {
    await _http.requestJson(
      method: 'DELETE',
      path: '/v1/auth/sessions/${Uri.encodeComponent(sessionId)}',
      auth: AuthMode.user,
    );
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _http.requestJson(
      method: 'POST',
      path: '/v1/auth/password',
      auth: AuthMode.user,
      body: {
        'current_password': currentPassword,
        'new_password': newPassword,
      },
    );
    await _persist(null, AuthChangeEvent.signedOut);
  }

  Future<void> forgotPassword(String email) async {
    await _http.requestJson(
      method: 'POST',
      path: '/v1/auth/forgot',
      auth: AuthMode.apiKey,
      body: {'email': email},
    );
  }

  Future<void> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    await _http.requestJson(
      method: 'POST',
      path: '/v1/auth/reset',
      auth: AuthMode.none,
      body: {'token': token, 'new_password': newPassword},
    );
  }

  Future<TokenPair> loginWithGoogle(
    String idToken, {
    DeviceMetadata? device,
  }) async {
    final data = await _http.requestJson(
      method: 'POST',
      path: '/v1/auth/oauth/google',
      auth: AuthMode.apiKey,
      body: <String, dynamic>{
        'id_token': idToken,
        if (device != null) ...device.toJson(),
      },
    );
    final pair = TokenPair.fromJson(Map<String, dynamic>.from(data as Map));
    await _persist(pair, AuthChangeEvent.signedIn);
    return pair;
  }

  Future<TokenPair> loginWithApple(
    String idToken, {
    DeviceMetadata? device,
  }) async {
    final data = await _http.requestJson(
      method: 'POST',
      path: '/v1/auth/oauth/apple',
      auth: AuthMode.apiKey,
      body: <String, dynamic>{
        'id_token': idToken,
        if (device != null) ...device.toJson(),
      },
    );
    final pair = TokenPair.fromJson(Map<String, dynamic>.from(data as Map));
    await _persist(pair, AuthChangeEvent.signedIn);
    return pair;
  }

  Future<TokenPair> loginWithGitHub(
    String code, {
    DeviceMetadata? device,
  }) async {
    final data = await _http.requestJson(
      method: 'POST',
      path: '/v1/auth/oauth/github',
      auth: AuthMode.apiKey,
      body: <String, dynamic>{
        'code': code,
        if (device != null) ...device.toJson(),
      },
    );
    final pair = TokenPair.fromJson(Map<String, dynamic>.from(data as Map));
    await _persist(pair, AuthChangeEvent.signedIn);
    return pair;
  }

  Future<void> dispose() async {
    await _authController.close();
  }
}
