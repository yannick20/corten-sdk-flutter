@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:corten_sdk_flutter/corten_sdk_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

Future<T> _waitFor<T>(
  T? Function() check, {
  Duration timeout = const Duration(seconds: 4),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    final result = check();
    if (result != null) return result;
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
  throw StateError('Timed out waiting for condition');
}

void main() {
  final runE2e = Platform.environment['CORTEN_RUN_E2E'] == '1';
  final baseUrl =
      Platform.environment['CORTEN_URL'] ?? 'http://localhost:8080';

  String? developerId;
  var apiKey = Platform.environment['CORTEN_TEST_API_KEY'] ?? '';

  group(
    'corten_sdk_flutter live e2e against corten-server',
    skip: !runE2e ? 'Set CORTEN_RUN_E2E=1 to run against live corten-server' : null,
    () {
      setUpAll(() async {
        final health = await http.get(Uri.parse('$baseUrl/healthz'));
        expect(health.statusCode, 200);

        if (apiKey.isEmpty) {
          final email =
              'flutter-e2e-${DateTime.now().millisecondsSinceEpoch}@test.local';
          const password = 'FlutterPassword123!';

          final signup = await http.post(
            Uri.parse('$baseUrl/console/auth/signup'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email,
              'password': password,
              'name': 'Flutter SDK E2E',
            }),
          );
          expect(signup.statusCode, 201);

          final activate = Process.runSync('docker', [
            'exec',
            'corten-postgres',
            'psql',
            '-U',
            'corten',
            '-d',
            'corten',
            '-t',
            '-A',
            '-c',
            "UPDATE developers SET status = 'active', verify_compte = true WHERE email = '$email' RETURNING id;",
          ]);
          expect(activate.exitCode, 0);
          developerId = activate.stdout.toString().split('\n').first.trim();

          final login = await http.post(
            Uri.parse('$baseUrl/console/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email,
              'password': password,
              'device_name': 'flutter-e2e',
              'platform': 'dart',
            }),
          );
          expect(login.statusCode, 200);
          final consoleJwt =
              (jsonDecode(login.body) as Map<String, dynamic>)['data']['access_token']
                  as String;

          final proj = await http.post(
            Uri.parse('$baseUrl/console/projects'),
            headers: {
              'Authorization': 'Bearer $consoleJwt',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'name': 'flutter-sdk-e2e'}),
          );
          expect(proj.statusCode, 201);
          apiKey =
              (jsonDecode(proj.body) as Map<String, dynamic>)['data']['api_key']
                  as String;
        }
      });

      tearDownAll(() {
        if (developerId != null && developerId!.isNotEmpty) {
          Process.runSync('docker', [
            'exec',
            'corten-postgres',
            'psql',
            '-U',
            'corten',
            '-d',
            'corten',
            '-c',
            "DELETE FROM developers WHERE id = '$developerId';",
          ]);
        }
      });

      test('exercises auth, db + snapshots, messaging + receipts + presence, storage and push', () async {
        final alice = Corten.init(url: baseUrl, apiKey: apiKey);
        final bob = Corten.init(url: baseUrl, apiKey: apiKey);
        final server = Corten.init(url: baseUrl, apiKey: apiKey);

        try {
          // 1. Healthz
          expect(await alice.healthz(), 'ok');

          // 2. Auth
          final ts = DateTime.now().millisecondsSinceEpoch;
          final aliceTokens = await alice.auth.signup(
            email: 'alice-$ts@flutter.test',
            password: 'AlicePass123!',
          );
          final bobTokens = await bob.auth.signup(
            email: 'bob-$ts@flutter.test',
            password: 'BobPass123!',
          );

          final rotated = await alice.auth.refresh(
            const DeviceMetadata(deviceName: 'Pixel 9', platform: 'android'),
          );
          expect(rotated.refreshToken, isNot(aliceTokens.refreshToken));

          final sessions = await alice.auth.sessions();
          expect(sessions, isNotEmpty);

          // 3. DATA + query builder + live StreamBuilder snapshots()
          final todos = alice.db.collection('todos');
          final snapshots = <List<CortenDocument>>[];
          final snapSub = todos.snapshots().listen(snapshots.add);

          await _waitFor(() => snapshots.isNotEmpty ? true : null);

          final created = await todos.add({
            'text': 'Build Flutter SDK',
            'done': false,
            'priority': 5,
          });
          await _waitFor(
            () => snapshots.any((list) => list.any((d) => d.id == created.id))
                ? true
                : null,
          );

          final fetched = await todos.get(created.id);
          expect(fetched.data['priority'], 5);

          final queried = await todos
              .where('priority', WhereOp.gte, 4)
              .where('text', WhereOp.contains, 'Flutter')
              .orderBy('created_at', direction: SortDirection.desc)
              .limit(10)
              .get();
          expect(queried.any((d) => d.id == created.id), isTrue);

          final updated = await todos.update(created.id, {
            'text': 'Ship Flutter SDK',
            'done': true,
            'priority': 5,
          });
          expect(updated.data['done'], isTrue);

          await todos.delete(created.id);
          await _waitFor(
            () => snapshots.last.every((d) => d.id != created.id) ? true : null,
          );
          await snapSub.cancel();

          // 4. MESSAGING + RECEIPTS + PRESENCE
          final conv = await alice.messaging.createConversation([bobTokens.userId]);
          final liveMsgs = <String>[];
          final liveReceipts = <String>[];

          final bobMsgSub = bob.messaging
              .conversationMessages(conv.id)
              .listen((m) => liveMsgs.add(m.data['text'] as String));
          final aliceRecSub = alice.messaging
              .conversationReceipts(conv.id)
              .listen((r) => liveReceipts.add(r.userId));

          await _waitFor(
            () => alice.realtime.status == RealtimeStatus.connected &&
                    bob.realtime.status == RealtimeStatus.connected
                ? true
                : null,
          );
          await Future<void>.delayed(const Duration(milliseconds: 150));

          final pres = await alice.messaging.presence([
            aliceTokens.userId,
            bobTokens.userId,
          ]);
          expect(pres.every((p) => p.online), isTrue);

          await alice.messaging.sendMessage(conv.id, {
            'text': 'Hello from Flutter SDK!',
          });
          await _waitFor(
            () => liveMsgs.contains('Hello from Flutter SDK!') ? true : null,
          );

          await bob.messaging.markRead(conv.id);
          await _waitFor(
            () => liveReceipts.contains(bobTokens.userId) ? true : null,
          );

          final receipts = await alice.messaging.listReceipts(conv.id);
          expect(
            receipts.any((r) => r.userId == bobTokens.userId && r.readAt != null),
            isTrue,
          );

          await bobMsgSub.cancel();
          await aliceRecSub.cancel();

          // 5. STORAGE (upload chiffré -> download déchiffré -> URL signée -> delete)
          final payload = Uint8List.fromList(
            utf8.encode('Encrypted content from corten_sdk_flutter'),
          );
          final uploaded = await alice.storage.upload(
            payload,
            filename: 'flutter.txt',
            mimeType: 'text/plain',
          );
          expect(uploaded.sizeBytes, payload.length);

          final downloaded = await alice.storage.download(uploaded.fileId);
          expect(utf8.decode(downloaded), 'Encrypted content from corten_sdk_flutter');

          final signedUri = alice.storage.resolveSignedUrl(uploaded.signedUrl);
          final signedToken = signedUri.queryParameters['token']!;
          final signedBytes = await alice.storage.download(
            uploaded.fileId,
            signedToken: signedToken,
          );
          expect(utf8.decode(signedBytes), 'Encrypted content from corten_sdk_flutter');

          await alice.storage.delete(uploaded.fileId);

          // 6. PUSH
          await alice.push.register(
            const RegisterDeviceRequest(
              platform: PushPlatform.ios,
              token: 'fake-apns-token-flutter-e2e',
              appId: 'dev.corten.flutter.e2e',
            ),
          );
          await server.push.send(
            SendPushRequest(
              userIds: [aliceTokens.userId],
              title: 'Flutter SDK E2E',
              body: 'Queued via corten_sdk_flutter',
            ),
          );

          // 7. Logout
          await alice.auth.logout();
          await bob.auth.logout();
          expect(alice.auth.currentSession, isNull);
        } finally {
          await alice.dispose();
          await bob.dispose();
          await server.dispose();
        }
      });
    },
  );
}
