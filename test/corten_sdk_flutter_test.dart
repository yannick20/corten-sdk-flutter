import 'dart:async';
import 'dart:convert';

import 'package:corten_sdk_flutter/corten_sdk_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _FakeWebSocketSink implements WebSocketSink {
  _FakeWebSocketSink(this.sent, this.onClose);

  final List<String> sent;
  final Future<void> Function() onClose;
  final Completer<void> _done = Completer<void>();
  bool closed = false;

  @override
  void add(dynamic data) {
    sent.add(data.toString());
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<dynamic> addStream(Stream<dynamic> stream) => stream.forEach(add);

  @override
  Future<dynamic> close([int? closeCode, String? closeReason]) async {
    if (!closed) {
      closed = true;
      await onClose();
      if (!_done.isCompleted) _done.complete();
    }
  }

  @override
  Future<dynamic> get done => _done.future;
}

class _FakeWebSocketChannel
    with StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  _FakeWebSocketChannel(this.uri) {
    _sink = _FakeWebSocketSink(sent, () async {
      await _incoming.close();
    });
  }

  final Uri uri;
  final List<String> sent = <String>[];
  final StreamController<dynamic> _incoming = StreamController<dynamic>();
  late final _FakeWebSocketSink _sink;

  void emit(Map<String, dynamic> payload) {
    _incoming.add(jsonEncode(payload));
  }

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  int? get closeCode => _sink.closed ? 1000 : null;

  @override
  String? get closeReason => _sink.closed ? 'closed' : null;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => Future<void>.value();
}

void main() {
  group('buildDocsQueryString', () {
    test('encodes all Corten V1 filter operators, sort, limit and offset', () {
      final qs = buildDocsQueryString(
        'tasks',
        filters: const [
          WhereFilter(field: 'done', op: WhereOp.eq, value: false),
          WhereFilter(field: 'status', op: WhereOp.inList, value: ['open', 'wip']),
          WhereFilter(field: 'priority', op: WhereOp.gte, value: 3),
          WhereFilter(field: 'priority', op: WhereOp.lt, value: 10),
          WhereFilter(field: 'title', op: WhereOp.contains, value: 'rust'),
        ],
        sortField: 'created_at',
        sortDirection: SortDirection.desc,
        limit: 25,
        offset: 50,
      );

      expect(qs, contains('collection=tasks'));
      expect(qs, contains('f.done=false'));
      expect(qs, contains('f.status.in=open,wip'));
      expect(qs, contains('f.priority.gte=3'));
      expect(qs, contains('f.priority.lt=10'));
      expect(qs, contains('f.title.contains=rust'));
      expect(qs, contains('sort=created_at:desc'));
      expect(qs, contains('limit=25'));
      expect(qs, contains('offset=50'));
    });
  });


  group('CronModule & FunctionsModule', () {
    test('creates a cron job via console route with console JWT and query param', () async {
      http.Request? captured;
      final mockClient = MockClient((req) async {
        captured = req;
        return http.Response(
          jsonEncode({
            'data': {
              'id': 'job-1',
              'name': 'nightly',
              'schedule': '0 3 * * *',
              'target_type': 'http',
              'target_url': 'https://example.com/hook',
              'target_function': null,
              'http_method': 'POST',
              'has_headers': true,
              'payload': <String, dynamic>{},
              'timeout_ms': 10000,
              'max_retries': 3,
              'enabled': true,
              'next_run_at': '2026-12-04T03:00:00Z',
              'last_run_at': null,
              'last_status': null,
              'created_at': '2026-12-03T00:00:00Z',
              'updated_at': '2026-12-03T00:00:00Z',
            },
          }),
          201,
          headers: {'content-type': 'application/json'},
        );
      });

      final corten = Corten.init(
        url: 'http://example.test',
        apiKey: 'corten_k',
        httpClient: mockClient,
      );
      corten.setConsoleToken('console_jwt');

      final job = await corten.cron.create(
        'proj-1',
        const CreateCronJobInput(
          name: 'nightly',
          schedule: '0 3 * * *',
          targetUrl: 'https://example.com/hook',
          headers: {'X-Secret': 'v'},
        ),
      );

      expect(job.id, 'job-1');
      expect(captured!.method, 'POST');
      expect(captured!.url.toString(), 'http://example.test/console/cron?project=proj-1');
      expect(captured!.headers['Authorization'], 'Bearer console_jwt');
      expect(jsonDecode(captured!.body)['headers'], <String, String>{'X-Secret': 'v'});
      await corten.dispose();
    });

    test('throws CortenException before any HTTP call when console token missing', () async {
      final mockClient = MockClient((_) async => http.Response('{}', 200));
      final corten = Corten.init(
        url: 'http://example.test',
        apiKey: 'corten_k',
        httpClient: mockClient,
      );

      await expectLater(
        corten.functions.list('proj-1'),
        throwsA(
          isA<CortenException>()
              .having((e) => e.status, 'status', 401)
              .having((e) => e.code, 'code', 'unauthorized'),
        ),
      );
      await corten.dispose();
    });

    test('deploys an edge function and invokes it with api_key auth', () async {
      final requests = <http.Request>[];
      var call = 0;
      final mockClient = MockClient((req) async {
        requests.add(req);
        call += 1;
        if (call == 1) {
          return http.Response(
            jsonEncode({
              'data': {
                'id': 'fn-1',
                'name': 'hello',
                'version': 1,
                'verify_jwt': true,
                'timeout_ms': 5000,
                'secret_keys': <String>[],
                'enabled': true,
                'created_at': '2026-12-03T00:00:00Z',
                'updated_at': '2026-12-03T00:00:00Z',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({
            'data': {
              'status': 200,
              'body': {'echo': 'hi'},
              'duration_ms': 3,
              'logs': ['invoked'],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final corten = Corten.init(
        url: 'http://example.test',
        apiKey: 'corten_k',
        httpClient: mockClient,
      );
      corten.setConsoleToken('console_jwt');

      final fn = await corten.functions.deploy(
        'proj-1',
        'hello',
        const DeployFunctionInput(
          code: 'function handler(req, ctx) { return { status: 200, body: req.body }; }',
        ),
      );
      expect(fn.version, 1);
      expect(requests[0].method, 'PUT');
      expect(requests[0].url.toString(), 'http://example.test/console/functions/hello?project=proj-1');
      expect(requests[0].headers['Authorization'], 'Bearer console_jwt');

      final res = await corten.functions.invoke('hello', body: {'name': 'hi'});
      expect(res.body, {'echo': 'hi'});
      expect(res.logs, ['invoked']);
      expect(requests[1].method, 'POST');
      expect(requests[1].url.toString(), 'http://example.test/v1/functions/hello');
      expect(requests[1].headers['Authorization'], 'Bearer corten_k');
      await corten.dispose();
    });
  });

  group('CortenException & Retry-After', () {
    test('parses structured error body and Retry-After header on 429', () async {
      final mockClient = MockClient((req) async {
        return http.Response(
          jsonEncode({'error': 'too_many_requests', 'message': 'quota exceeded'}),
          429,
          headers: {
            'content-type': 'application/json',
            'retry-after': '3600',
          },
        );
      });

      final corten = Corten.init(
        url: 'http://example.test',
        apiKey: 'corten_k',
        httpClient: mockClient,
      );

      await expectLater(
        corten.db.collection('todos').list(),
        throwsA(
          isA<CortenException>()
              .having((e) => e.status, 'status', 429)
              .having((e) => e.code, 'code', 'too_many_requests')
              .having((e) => e.message, 'message', 'quota exceeded')
              .having((e) => e.retryAfter, 'retryAfter', 3600),
        ),
      );
      await corten.dispose();
    });
  });

  group('Auto-refresh mutex on 401', () {
    test('deduplicates concurrent 401 refreshes into a single /v1/auth/refresh call', () async {
      var refreshCalls = 0;

      final mockClient = MockClient((req) async {
        if (req.url.path == '/v1/auth/refresh') {
          refreshCalls += 1;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return http.Response(
            jsonEncode({
              'data': {
                'access_token': 'fresh-jwt',
                'refresh_token': 'fresh-refresh',
                'expires_in': 900,
                'user_id': 'u-1',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }

        final auth = req.headers['Authorization'];
        if (auth == 'Bearer expired-jwt') {
          return http.Response(
            jsonEncode({'error': 'unauthorized', 'message': 'expired'}),
            401,
            headers: {'content-type': 'application/json'},
          );
        }

        if (auth == 'Bearer fresh-jwt') {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 'd-1',
                  'collection': 'todos',
                  'data': {'ok': true},
                  'owner_id': 'u-1',
                  'created_at': '2026-12-01T00:00:00Z',
                  'updated_at': '2026-12-01T00:00:00Z',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }

        return http.Response('unexpected', 500);
      });

      final storage = MemorySessionStorage();
      final corten = Corten.init(
        url: 'http://example.test',
        apiKey: 'corten_k',
        sessionStorage: storage,
        httpClient: mockClient,
      );

      await corten.auth.setSession(
        const TokenPair(
          accessToken: 'expired-jwt',
          refreshToken: 'old-refresh',
          expiresIn: 900,
          userId: 'u-1',
        ),
      );

      final results = await Future.wait([
        corten.db.collection('todos').list(),
        corten.db.collection('todos').list(),
        corten.db.collection('todos').list(),
      ]);

      expect(refreshCalls, 1);
      expect(results[0], hasLength(1));
      expect(results[1], hasLength(1));
      expect(results[2], hasLength(1));
      expect(corten.auth.currentSession?.accessToken, 'fresh-jwt');

      // Session restored cleanly in a fresh client sharing storage.
      final restored = Corten.init(
        url: 'http://example.test',
        apiKey: 'corten_k',
        sessionStorage: storage,
        httpClient: mockClient,
      );
      final pair = await restored.auth.restoreSession();
      expect(pair?.refreshToken, 'fresh-refresh');

      await corten.dispose();
      await restored.dispose();
    });
  });

  group('Realtime WebSocket multiplexing', () {
    test('multiplexes channels over a single socket and disconnects when idle', () async {
      _FakeWebSocketChannel? createdChannel;

      final corten = Corten.init(
        url: 'https://api.corten.dev',
        apiKey: 'corten_k',
        webSocketFactory: (uri) {
          createdChannel = _FakeWebSocketChannel(uri);
          return createdChannel!;
        },
      );

      final events = <RealtimeEvent>[];
      final presence = <PresenceEvent>[];

      final subDocs = corten.realtime.subscribe('todos').listen(events.add);
      final subPres = corten.realtime.presenceStream().listen(presence.add);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(createdChannel, isNotNull);
      expect(
        createdChannel!.uri.toString(),
        'wss://api.corten.dev/v1/realtime?token=corten_k',
      );
      expect(
        createdChannel!.sent,
        [jsonEncode({'type': 'subscribe', 'collection': 'todos'})],
      );

      createdChannel!.emit({
        'type': 'event',
        'collection': 'todos',
        'op': 'created',
        'doc': {'id': '1'},
      });
      createdChannel!.emit({
        'type': 'presence',
        'user_id': 'u-2',
        'online': true,
      });

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(events, hasLength(1));
      expect(events.first.op, 'created');
      expect(presence, hasLength(1));
      expect(presence.first.online, isTrue);

      await subDocs.cancel();
      expect(
        createdChannel!.sent,
        contains(jsonEncode({'type': 'unsubscribe', 'collection': 'todos'})),
      );
      expect(createdChannel!.closeCode, isNull); // presence listener still active

      await subPres.cancel();
      expect(createdChannel!.closeCode, 1000);
      expect(corten.realtime.status, RealtimeStatus.disconnected);

      await corten.dispose();
    });

    test('throws CortenException when user session is missing on user-only endpoint', () async {
      final corten = Corten.init(
        url: 'http://example.test',
        apiKey: 'corten_k',
        httpClient: MockClient((_) async => http.Response('', 500)),
      );
      await expectLater(
        corten.auth.sessions(),
        throwsA(isA<CortenException>().having((e) => e.status, 'status', 401)),
      );
      await corten.dispose();
    });
  });
}
