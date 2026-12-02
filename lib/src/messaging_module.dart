import 'http_transport.dart';
import 'models.dart';
import 'realtime_module.dart';

class MessagingModule {
  MessagingModule({
    required HttpTransport http,
    required RealtimeModule realtime,
  })  : _http = http,
        _realtime = realtime;

  final HttpTransport _http;
  final RealtimeModule _realtime;

  Future<Conversation> createConversation(List<String> participants) async {
    final res = await _http.requestJson(
      method: 'POST',
      path: '/v1/conversations',
      auth: AuthMode.user,
      body: {'participants': participants},
    );
    return Conversation.fromJson(Map<String, dynamic>.from(res as Map));
  }

  Future<List<Conversation>> listConversations() async {
    final res = await _http.requestJson(
      method: 'GET',
      path: '/v1/conversations',
      auth: AuthMode.user,
    );
    return (res as List<dynamic>)
        .map((e) => Conversation.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<ChatMessage> sendMessage(
    String conversationId,
    Map<String, dynamic> data,
  ) async {
    final res = await _http.requestJson(
      method: 'POST',
      path: '/v1/conversations/${Uri.encodeComponent(conversationId)}/messages',
      auth: AuthMode.user,
      body: {'data': data},
    );
    return ChatMessage.fromJson(Map<String, dynamic>.from(res as Map));
  }

  Future<List<ChatMessage>> listMessages(
    String conversationId, {
    int? limit,
    DateTime? before,
  }) async {
    final parts = <String>[];
    if (limit != null) parts.add('limit=$limit');
    if (before != null) {
      parts.add('before=${Uri.encodeQueryComponent(before.toUtc().toIso8601String())}');
    }
    final qs = parts.isEmpty ? '' : '?${parts.join('&')}';
    final res = await _http.requestJson(
      method: 'GET',
      path:
          '/v1/conversations/${Uri.encodeComponent(conversationId)}/messages$qs',
      auth: AuthMode.user,
    );
    return (res as List<dynamic>)
        .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> markRead(String conversationId) async {
    await _http.requestJson(
      method: 'POST',
      path: '/v1/conversations/${Uri.encodeComponent(conversationId)}/read',
      auth: AuthMode.user,
    );
  }

  Future<List<MessageReceipt>> listReceipts(String conversationId) async {
    final res = await _http.requestJson(
      method: 'GET',
      path: '/v1/conversations/${Uri.encodeComponent(conversationId)}/receipts',
      auth: AuthMode.user,
    );
    return (res as List<dynamic>)
        .map(
          (e) => MessageReceipt.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  Future<List<PresenceEntry>> presence(List<String> userIds) async {
    final joined = userIds.map(Uri.encodeQueryComponent).join(',');
    final res = await _http.requestJson(
      method: 'GET',
      path: '/v1/presence?user_ids=$joined',
    );
    return (res as List<dynamic>)
        .map(
          (e) => PresenceEntry.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  /// Live stream of new messages in a private conversation (`conv:{id}`).
  Stream<ChatMessage> conversationMessages(String conversationId) => _realtime
      .subscribe('conv:$conversationId')
      .where((ev) => ev.op == 'message')
      .map((ev) => ChatMessage.fromJson(ev.doc));

  /// Live stream of read receipts in a private conversation (`conv:{id}`).
  Stream<ReceiptEvent> conversationReceipts(String conversationId) => _realtime
      .subscribe('conv:$conversationId')
      .where((ev) => ev.op == 'receipt')
      .map((ev) => ReceiptEvent.fromJson(ev.doc));

  /// Live online/offline presence stream for the current project.
  Stream<PresenceEvent> presenceStream() => _realtime.presenceStream();
}
