/// Official Flutter & Dart SDK for Corten — real-time BaaS forged in Rust.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'src/auth_module.dart';
import 'src/cron_module.dart';
import 'src/data_module.dart';
import 'src/functions_module.dart';
import 'src/http_transport.dart';
import 'src/inapp_module.dart';
import 'src/messaging_module.dart';
import 'src/push_module.dart';
import 'src/realtime_module.dart';
import 'src/session_storage.dart';
import 'src/storage_module.dart';
import 'src/webhooks_module.dart';

export 'src/auth_module.dart';
export 'src/cron_module.dart';
export 'src/data_module.dart';
export 'src/errors.dart';
export 'src/functions_module.dart';
export 'src/inapp_module.dart';
export 'src/messaging_module.dart';
export 'src/models.dart';
export 'src/push_module.dart';
export 'src/realtime_module.dart';
export 'src/session_storage.dart';
export 'src/storage_module.dart';
export 'src/webhooks_module.dart';

/// Main Corten client exposing `auth`, `db`, `realtime`, `messaging`, `push` and `storage`.
class CortenClient {
  CortenClient({
    required String url,
    String? apiKey,
    bool autoRefresh = true,
    SessionStorage? sessionStorage,
    String storageKey = 'corten',
    http.Client? httpClient,
    WebSocketChannelFactory? webSocketFactory,
  }) : _http = HttpTransport(baseUrl: url, httpClient: httpClient) {
    if (url.trim().isEmpty) {
      throw ArgumentError.value(url, 'url', 'must not be empty');
    }

    auth = AuthModule(
      http: _http,
      apiKey: apiKey,
      autoRefresh: autoRefresh,
      storage: sessionStorage ?? MemorySessionStorage(),
      storagePrefix: storageKey,
    );
    _http.attachAuth(auth);

    realtime = RealtimeModule(
      baseUrl: url,
      auth: auth,
      channelFactory: webSocketFactory,
    );
    db = DataModule(http: _http, realtime: realtime);
    messaging = MessagingModule(http: _http, realtime: realtime);
    push = PushModule(http: _http);
    storage = StorageModule(http: _http);
    cron = CronModule(http: _http, consoleToken: () => _consoleJwt);
    inapp = InAppModule(http: _http, consoleToken: () => _consoleJwt);
    webhooks = WebhooksModule(http: _http, consoleToken: () => _consoleJwt);
    functions = FunctionsModule(http: _http, consoleToken: () => _consoleJwt);
  }

  final HttpTransport _http;

  late final AuthModule auth;
  late final DataModule db;
  late final RealtimeModule realtime;
  late final MessagingModule messaging;
  late final PushModule push;
  late final StorageModule storage;
  late final CronModule cron;

  /// In-app messaging campaigns (console + data plane).
  late final InAppModule inapp;

  /// Outbound signed webhooks (console).
  late final WebhooksModule webhooks;
  late final FunctionsModule functions;

  String? _consoleJwt;

  /// Sets the developer Console JWT (level 1) — required by the `cron`, `webhooks` and
  /// `functions` modules (`/console/*` routes).
  void setConsoleToken(String? token) {
    _consoleJwt = token;
  }

  /// Checks server availability (`GET /healthz`).
  Future<String> healthz() async {
    final bytes = await _http.requestBytes(
      path: '/healthz',
      auth: AuthMode.none,
    );
    return utf8.decode(bytes).trim();
  }

  /// Closes the shared WebSocket connection without disposing controllers.
  Future<void> disconnect() => realtime.disconnect();

  /// Releases HTTP client, WebSocket and stream controllers.
  Future<void> dispose() async {
    await realtime.dispose();
    await auth.dispose();
    _http.close();
  }
}

/// Convenience factory matching Corten's cross-SDK API (`Corten.init(...)`).
abstract final class Corten {
  static CortenClient init({
    required String url,
    String? apiKey,
    bool autoRefresh = true,
    SessionStorage? sessionStorage,
    String storageKey = 'corten',
    http.Client? httpClient,
    WebSocketChannelFactory? webSocketFactory,
  }) =>
      CortenClient(
        url: url,
        apiKey: apiKey,
        autoRefresh: autoRefresh,
        sessionStorage: sessionStorage,
        storageKey: storageKey,
        httpClient: httpClient,
        webSocketFactory: webSocketFactory,
      );
}
