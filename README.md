# `corten_sdk_flutter`

Official Flutter & Dart SDK for [Corten](https://github.com/yannick20/corten-backend) — real-time BaaS forged in Rust.

- **Pure Dart**: works on Flutter iOS, Android, Web, macOS, Linux, Windows and Dart server
- **Stream-first API**: `db.collection(...).snapshots()`, `auth.onAuthStateChange`, `messaging.conversationMessages(...)` drop straight into Flutter `StreamBuilder`
- **Transparent JWT auto-refresh** on `401` with concurrency mutex
- **Multiplexed WebSocket realtime** with exponential backoff & auto re-subscribe
- **Pluggable `SessionStorage`** (wrap `FlutterSecureStorage` or `SharedPreferences`)

## Installation

```yaml
dependencies:
  corten_sdk_flutter:
    git:
      url: https://github.com/yannick20/corten-sdk-flutter.git
```

## Quickstart

```dart
import 'dart:typed_data';
import 'package:corten_sdk_flutter/corten_sdk_flutter.dart';

Future<void> main() async {
  final corten = Corten.init(
    url: 'http://localhost:8080',
    apiKey: 'corten_your_project_key',
  );

  // 1. Auth
  await corten.auth.login(
    email: 'alice@example.com',
    password: 'SuperSecret123!',
    device: const DeviceMetadata(deviceName: 'iPhone 15', platform: 'ios'),
  );

  // 2. Documents + chainable queries
  final todos = corten.db.collection('todos');
  await todos.add({'text': 'Try Corten Flutter SDK', 'done': false, 'priority': 5});

  final pending = await todos
      .where('done', WhereOp.eq, false)
      .where('priority', WhereOp.gte, 3)
      .orderBy('created_at', direction: SortDirection.desc)
      .limit(20)
      .get();

  // 3. Real-time StreamBuilder snapshot
  final sub = todos.snapshots().listen((docs) {
    print('Live todos: ${docs.length}');
  });

  // 4. Messaging, receipts & presence
  final conv = await corten.messaging.createConversation([bobUserId]);
  await corten.messaging.sendMessage(conv.id, {'text': 'Hello from Flutter!'});
  await corten.messaging.markRead(conv.id);
  final online = await corten.messaging.presence([bobUserId]);

  // 5. Encrypted storage
  final uploaded = await corten.storage.upload(
    Uint8List.fromList([1, 2, 3]),
    filename: 'hello.bin',
  );
  final bytes = await corten.storage.download(uploaded.fileId);

  // 6. Push device registration (Cloud / Enterprise edition)
  await corten.push.register(
    const RegisterDeviceRequest(
      platform: PushPlatform.ios,
      token: '<apns-or-fcm-token>',
      appId: 'com.example.app',
    ),
  );

  await sub.cancel();
  await corten.dispose();
}
```

## Flutter `StreamBuilder` Example

```dart
StreamBuilder<List<CortenDocument>>(
  stream: corten.db.collection('todos').snapshots(),
  builder: (context, snapshot) {
    final docs = snapshot.data ?? const [];
    return ListView.builder(
      itemCount: docs.length,
      itemBuilder: (_, i) => ListTile(
        title: Text(docs[i].data['text'] as String),
      ),
    );
  },
)
```

## Development

```bash
dart pub get
dart analyze --fatal-infos
dart test                     # unit tests (no server required)
dart test test/e2e_test.dart  # live integration test against localhost:8080
```

## License

Apache-2.0
