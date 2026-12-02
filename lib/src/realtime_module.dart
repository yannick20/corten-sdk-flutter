import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'http_transport.dart';
import 'models.dart';

typedef WebSocketChannelFactory = WebSocketChannel Function(Uri uri);

enum RealtimeStatus { disconnected, connecting, connected }

class RealtimeModule {
  RealtimeModule({
    required String baseUrl,
    required AuthCredentialsProvider auth,
    WebSocketChannelFactory? channelFactory,
  })  : _baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
        _auth = auth,
        _channelFactory = channelFactory ?? WebSocketChannel.connect;

  final String _baseUrl;
  final AuthCredentialsProvider _auth;
  final WebSocketChannelFactory _channelFactory;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _socketSub;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;
  bool _manuallyClosed = false;
  RealtimeStatus _status = RealtimeStatus.disconnected;

  final Map<String, int> _channelRefCounts = <String, int>{};
  final StreamController<RealtimeEvent> _eventsController =
      StreamController<RealtimeEvent>.broadcast();
  final StreamController<PresenceEvent> _presenceController =
      StreamController<PresenceEvent>.broadcast();
  int _presenceListeners = 0;

  RealtimeStatus get status => _status;

  Uri _buildWsUri(String token) {
    final wsBase = _baseUrl
        .replaceFirst(RegExp(r'^https://'), 'wss://')
        .replaceFirst(RegExp(r'^http://'), 'ws://');
    return Uri.parse('$wsBase/v1/realtime?token=${Uri.encodeComponent(token)}');
  }

  bool get _hasActiveListeners =>
      _channelRefCounts.isNotEmpty || _presenceListeners > 0;

  /// Connects the shared WebSocket if not already open.
  Future<void> connect() async {
    if (_channel != null &&
        (_status == RealtimeStatus.connected ||
            _status == RealtimeStatus.connecting)) {
      return;
    }

    final token = _auth.accessToken ?? _auth.apiKey;
    if (token == null || token.isEmpty) {
      throw StateError(
        'Cannot connect to realtime: no user session or apiKey available.',
      );
    }

    _manuallyClosed = false;
    _status = RealtimeStatus.connecting;

    final channel = _channelFactory(_buildWsUri(token));
    _channel = channel;

    try {
      await channel.ready;
    } catch (_) {
      if (_channel == channel) {
        _channel = null;
      }
      _status = RealtimeStatus.disconnected;
      if (!_manuallyClosed && _hasActiveListeners) {
        _scheduleReconnect();
      }
      return;
    }

    if (_channel != channel || _manuallyClosed) {
      unawaited(channel.sink.close());
      return;
    }

    _status = RealtimeStatus.connected;
    _reconnectAttempt = 0;

    // Re-subscribe all active channels on (re)connect.
    for (final collection in _channelRefCounts.keys) {
      _sendRaw({'type': 'subscribe', 'collection': collection});
    }

    _socketSub = channel.stream.listen(
      _onMessage,
      onDone: () => _handleDisconnect(channel),
      onError: (_) => _handleDisconnect(channel),
      cancelOnError: true,
    );
  }

  void _onMessage(dynamic raw) {
    final text = raw is String ? raw : raw.toString();
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    final type = msg['type'];
    if (type == 'event' && !_eventsController.isClosed) {
      _eventsController.add(RealtimeEvent.fromJson(msg));
    } else if (type == 'presence' && !_presenceController.isClosed) {
      _presenceController.add(PresenceEvent.fromJson(msg));
    }
  }

  void _handleDisconnect(WebSocketChannel channel) {
    if (_channel != channel) return;
    _channel = null;
    _socketSub = null;
    _status = RealtimeStatus.disconnected;
    if (!_manuallyClosed && _hasActiveListeners) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_reconnectTimer != null) return;
    final delaySecs = min(1 << _reconnectAttempt, 30);
    _reconnectAttempt += 1;

    _reconnectTimer = Timer(Duration(seconds: delaySecs), () async {
      _reconnectTimer = null;
      if (_manuallyClosed || !_hasActiveListeners) return;
      if (_auth.canAutoRefresh) {
        await _auth.refreshTokens();
      }
      if (_auth.accessToken != null || _auth.apiKey != null) {
        await connect();
      }
    });
  }

  void _sendRaw(Map<String, dynamic> payload) {
    if (_channel != null && _status == RealtimeStatus.connected) {
      _channel!.sink.add(jsonEncode(payload));
    }
  }

  /// Subscribes to a collection or private channel (`conv:{id}`).
  ///
  /// Automatically opens the WebSocket on listen and sends `unsubscribe`
  /// when all listeners for [collection] cancel.
  Stream<RealtimeEvent> subscribe(String collection) {
    late StreamController<RealtimeEvent> controller;
    StreamSubscription<RealtimeEvent>? forwardSub;

    controller = StreamController<RealtimeEvent>(
      onListen: () {
        final prev = _channelRefCounts[collection] ?? 0;
        _channelRefCounts[collection] = prev + 1;

        forwardSub = _eventsController.stream
            .where((ev) => ev.collection == collection)
            .listen(controller.add);

        if (_channel == null) {
          unawaited(connect());
        } else if (prev == 0 && _status == RealtimeStatus.connected) {
          _sendRaw({'type': 'subscribe', 'collection': collection});
        }
      },
      onCancel: () async {
        await forwardSub?.cancel();
        final current = (_channelRefCounts[collection] ?? 1) - 1;
        if (current <= 0) {
          _channelRefCounts.remove(collection);
          _sendRaw({'type': 'unsubscribe', 'collection': collection});
        } else {
          _channelRefCounts[collection] = current;
        }
        if (!_hasActiveListeners) {
          await disconnect();
        }
      },
    );

    return controller.stream;
  }

  /// Broadcast stream of user online/offline events for the current project.
  Stream<PresenceEvent> presenceStream() {
    late StreamController<PresenceEvent> controller;
    StreamSubscription<PresenceEvent>? forwardSub;

    controller = StreamController<PresenceEvent>(
      onListen: () {
        _presenceListeners += 1;
        forwardSub = _presenceController.stream.listen(controller.add);
        if (_channel == null) {
          unawaited(connect());
        }
      },
      onCancel: () async {
        await forwardSub?.cancel();
        _presenceListeners = max(0, _presenceListeners - 1);
        if (!_hasActiveListeners) {
          await disconnect();
        }
      },
    );

    return controller.stream;
  }

  Future<void> disconnect() async {
    _manuallyClosed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _socketSub?.cancel();
    _socketSub = null;
    final ch = _channel;
    _channel = null;
    _status = RealtimeStatus.disconnected;
    if (ch != null) {
      try {
        await ch.sink.close();
      } catch (_) {
        // Already closed.
      }
    }
  }

  Future<void> dispose() async {
    await disconnect();
    await _eventsController.close();
    await _presenceController.close();
  }
}
