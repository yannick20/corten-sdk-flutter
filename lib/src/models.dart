/// Device metadata attached on login/refresh to identify sessions.
class DeviceMetadata {
  const DeviceMetadata({this.deviceName, this.platform});

  final String? deviceName;
  final String? platform;

  Map<String, dynamic> toJson() => {
        if (deviceName != null) 'device_name': deviceName,
        if (platform != null) 'platform': platform,
      };
}

/// Pair of JWT access token (15 min) + rotating refresh token (30 days).
class TokenPair {
  const TokenPair({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.userId,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final String userId;

  factory TokenPair.fromJson(Map<String, dynamic> json) => TokenPair(
        accessToken: json['access_token'] as String,
        refreshToken: json['refresh_token'] as String,
        expiresIn: (json['expires_in'] as num).toInt(),
        userId: json['user_id'] as String,
      );

  Map<String, dynamic> toJson() => {
        'access_token': accessToken,
        'refresh_token': refreshToken,
        'expires_in': expiresIn,
        'user_id': userId,
      };
}

/// Active user session returned by `GET /v1/auth/sessions`.
class SessionInfo {
  const SessionInfo({
    required this.id,
    this.deviceName,
    this.platform,
    required this.createdAt,
    this.lastUsedAt,
  });

  final String id;
  final String? deviceName;
  final String? platform;
  final DateTime createdAt;
  final DateTime? lastUsedAt;

  factory SessionInfo.fromJson(Map<String, dynamic> json) => SessionInfo(
        id: json['id'] as String,
        deviceName: json['device_name'] as String?,
        platform: json['platform'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
        lastUsedAt: json['last_used_at'] != null
            ? DateTime.parse(json['last_used_at'] as String)
            : null,
      );
}

enum AuthChangeEvent { signedIn, tokenRefreshed, signedOut }

class AuthState {
  const AuthState({required this.event, required this.session});

  final AuthChangeEvent event;
  final TokenPair? session;
}

/// JSONB document stored in a Corten collection.
class CortenDocument {
  const CortenDocument({
    required this.id,
    required this.collection,
    required this.data,
    this.ownerId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String collection;
  final Map<String, dynamic> data;
  final String? ownerId;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory CortenDocument.fromJson(Map<String, dynamic> json) => CortenDocument(
        id: json['id'] as String,
        collection: json['collection'] as String,
        data: Map<String, dynamic>.from(json['data'] as Map),
        ownerId: json['owner_id'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: DateTime.parse(json['updated_at'] as String),
      );
}

enum WhereOp {
  eq,
  inList,
  lt,
  lte,
  gt,
  gte,
  contains,
}

class WhereFilter {
  const WhereFilter({
    required this.field,
    required this.op,
    required this.value,
  });

  final String field;
  final WhereOp op;
  final Object value;
}

enum SortDirection { asc, desc }

/// Real-time event emitted on a collection or private conversation channel.
class RealtimeEvent {
  const RealtimeEvent({
    required this.collection,
    required this.op,
    required this.doc,
  });

  final String collection;

  /// `created`, `updated`, `deleted`, `message`, `receipt`.
  final String op;
  final Map<String, dynamic> doc;

  factory RealtimeEvent.fromJson(Map<String, dynamic> json) => RealtimeEvent(
        collection: json['collection'] as String,
        op: json['op'] as String,
        doc: Map<String, dynamic>.from(json['doc'] as Map),
      );
}

/// Online/offline presence event broadcast over WebSocket.
class PresenceEvent {
  const PresenceEvent({required this.userId, required this.online});

  final String userId;
  final bool online;

  factory PresenceEvent.fromJson(Map<String, dynamic> json) => PresenceEvent(
        userId: json['user_id'] as String,
        online: json['online'] as bool,
      );
}

/// Conversation between >= 2 users in a project.
class Conversation {
  const Conversation({
    required this.id,
    required this.participants,
    required this.createdAt,
  });

  final String id;
  final List<String> participants;
  final DateTime createdAt;

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
        id: json['id'] as String,
        participants: (json['participants'] as List<dynamic>)
            .map((e) => e.toString())
            .toList(),
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

/// Persisted message in a conversation.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.data,
    required this.createdAt,
  });

  final String id;
  final String conversationId;
  final String senderId;
  final Map<String, dynamic> data;
  final DateTime createdAt;

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: json['id'] as String,
        conversationId: json['conversation_id'] as String,
        senderId: json['sender_id'] as String,
        data: Map<String, dynamic>.from(json['data'] as Map),
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

/// Delivery / read receipt returned by `GET /v1/conversations/{id}/receipts`.
class MessageReceipt {
  const MessageReceipt({
    required this.messageId,
    required this.userId,
    this.deliveredAt,
    this.readAt,
  });

  final String messageId;
  final String userId;
  final DateTime? deliveredAt;
  final DateTime? readAt;

  factory MessageReceipt.fromJson(Map<String, dynamic> json) => MessageReceipt(
        messageId: json['message_id'] as String,
        userId: json['user_id'] as String,
        deliveredAt: json['delivered_at'] != null
            ? DateTime.parse(json['delivered_at'] as String)
            : null,
        readAt: json['read_at'] != null
            ? DateTime.parse(json['read_at'] as String)
            : null,
      );
}

/// Real-time receipt event received on `conv:{id}` when a recipient marks read.
class ReceiptEvent {
  const ReceiptEvent({
    required this.userId,
    required this.marked,
    required this.readAt,
  });

  final String userId;
  final int marked;
  final DateTime readAt;

  factory ReceiptEvent.fromJson(Map<String, dynamic> json) => ReceiptEvent(
        userId: json['user_id'] as String,
        marked: (json['marked'] as num).toInt(),
        readAt: DateTime.parse(json['read_at'] as String),
      );
}

/// Presence snapshot entry returned by `GET /v1/presence`.
class PresenceEntry {
  const PresenceEntry({required this.userId, required this.online});

  final String userId;
  final bool online;

  factory PresenceEntry.fromJson(Map<String, dynamic> json) => PresenceEntry(
        userId: json['user_id'] as String,
        online: json['online'] as bool,
      );
}

enum PushPlatform { ios, android, web }

/// Device registration payload for `POST /v1/devices`.
class RegisterDeviceRequest {
  const RegisterDeviceRequest({
    required this.platform,
    this.token,
    this.endpoint,
    this.keys,
    this.appId,
  });

  final PushPlatform platform;
  final String? token;
  final String? endpoint;
  final Map<String, String>? keys;
  final String? appId;

  Map<String, dynamic> toJson() => {
        'platform': platform.name,
        if (token != null) 'token': token,
        if (endpoint != null) 'endpoint': endpoint,
        if (keys != null) 'keys': keys,
        if (appId != null) 'app_id': appId,
      };
}

/// Push dispatch payload for `POST /v1/push` (Cloud / Enterprise).
class SendPushRequest {
  const SendPushRequest({
    required this.userIds,
    required this.title,
    required this.body,
    this.data,
  });

  final List<String> userIds;
  final String title;
  final String body;
  final Map<String, dynamic>? data;

  Map<String, dynamic> toJson() => {
        'user_ids': userIds,
        'title': title,
        'body': body,
        'data': data ?? const <String, dynamic>{},
      };
}

/// Metadata returned by `POST /v1/storage/upload`.
class UploadResult {
  const UploadResult({
    required this.fileId,
    required this.name,
    required this.sizeBytes,
    required this.signedUrl,
  });

  final String fileId;
  final String name;
  final int sizeBytes;
  final String signedUrl;

  factory UploadResult.fromJson(Map<String, dynamic> json) => UploadResult(
        fileId: json['file_id'] as String,
        name: json['name'] as String,
        sizeBytes: (json['size_bytes'] as num).toInt(),
        signedUrl: json['signed_url'] as String,
      );
}
