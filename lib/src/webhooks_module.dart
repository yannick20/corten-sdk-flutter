import 'errors.dart';
import 'http_transport.dart';

/// Outbound webhook endpoint: signed HMAC-SHA256 POST on every data event.
class WebhookEndpoint {
  const WebhookEndpoint({
    required this.id,
    required this.url,
    required this.events,
    required this.active,
    required this.createdAt,
  });

  factory WebhookEndpoint.fromJson(Map<String, dynamic> json) =>
      WebhookEndpoint(
        id: json['id'] as String,
        url: json['url'] as String,
        events:
            (json['events'] as List<Object?>).map((e) => e! as String).toList(),
        active: json['active'] as bool,
        createdAt: json['created_at'] as String,
      );

  final String id;
  final String url;

  /// Event filter: `collection:event`, `collection:*` or `*`.
  final List<String> events;
  final bool active;
  final String createdAt;
}

/// One delivery attempt history record (`webhook_deliveries` row).
class WebhookDelivery {
  const WebhookDelivery({
    required this.id,
    required this.event,
    required this.status,
    required this.attempts,
    required this.lastStatusCode,
    required this.lastError,
    required this.createdAt,
    required this.deliveredAt,
  });

  factory WebhookDelivery.fromJson(Map<String, dynamic> json) =>
      WebhookDelivery(
        id: json['id'] as String,
        event: json['event'] as String,
        status: json['status'] as String,
        attempts: json['attempts'] as int,
        lastStatusCode: json['last_status_code'] as int?,
        lastError: json['last_error'] as String?,
        createdAt: json['created_at'] as String,
        deliveredAt: json['delivered_at'] as String?,
      );

  final String id;
  final String event;
  final String status;
  final int attempts;
  final int? lastStatusCode;
  final String? lastError;
  final String createdAt;
  final String? deliveredAt;
}

/// HMAC secret — returned ONCE (create/rotate), stored encrypted server-side.
class WebhookSecret {
  const WebhookSecret({required this.id, required this.secret});

  factory WebhookSecret.fromJson(Map<String, dynamic> json) => WebhookSecret(
        id: json['id'] as String,
        secret: json['secret'] as String,
      );

  final String id;
  final String secret;
}

/// Input for [WebhooksModule.create].
class CreateWebhookInput {
  const CreateWebhookInput({required this.url, required this.events});

  /// Public https receiver URL (http only for 127.0.0.1/localhost in dev).
  final String url;

  /// Event filter: `collection:event`, `collection:*` or `*`.
  final List<String> events;

  Map<String, dynamic> toJson() => {'url': url, 'events': events};
}

/// Outbound WEBHOOKS module — signed POSTs to your infrastructure on every
/// data event. Console routes (developer JWT via `setConsoleToken`).
///
/// Receiver-side verification: `X-Corten-Signature: t=<unix>,v1=HMAC-SHA256(secret, "<t>.<body>")`.
class WebhooksModule {
  WebhooksModule({
    required HttpTransport http,
    required String? Function() consoleToken,
  })  : _http = http,
        _consoleToken = consoleToken;

  final HttpTransport _http;
  final String? Function() _consoleToken;

  Map<String, String> _consoleHeaders() {
    final token = _consoleToken();
    if (token == null) {
      throw const CortenException(
        status: 401,
        code: 'unauthorized',
        message:
            'Console JWT required — call corten.setConsoleToken() after console login',
      );
    }
    return {'Authorization': 'Bearer $token'};
  }

  /// `GET /console/webhooks?project={id}` — lists the project's endpoints.
  Future<List<WebhookEndpoint>> list(String projectId) async {
    final data = await _http.requestJson(
      method: 'GET',
      path: '/console/webhooks?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
    return (data as List<Object?>)
        .map((e) => WebhookEndpoint.fromJson(e! as Map<String, dynamic>))
        .toList();
  }

  /// `POST /console/webhooks?project={id}` — creates an endpoint
  /// (secret returned ONCE).
  Future<WebhookSecret> create(
      String projectId, CreateWebhookInput input) async {
    final data = await _http.requestJson(
      method: 'POST',
      path: '/console/webhooks?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
      body: input.toJson(),
    );
    return WebhookSecret.fromJson(data as Map<String, dynamic>);
  }

  /// `DELETE /console/webhooks/{id}?project={id}` — deletes an endpoint.
  Future<void> delete(String projectId, String endpointId) async {
    await _http.requestJson(
      method: 'DELETE',
      path:
          '/console/webhooks/${Uri.encodeComponent(endpointId)}?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
  }

  /// `GET /console/webhooks/{id}/deliveries?project={id}` — last 30 deliveries.
  Future<List<WebhookDelivery>> deliveries(
      String projectId, String endpointId) async {
    final data = await _http.requestJson(
      method: 'GET',
      path:
          '/console/webhooks/${Uri.encodeComponent(endpointId)}/deliveries?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
    return (data as List<Object?>)
        .map((e) => WebhookDelivery.fromJson(e! as Map<String, dynamic>))
        .toList();
  }

  /// `POST /console/webhooks/{id}/rotate?project={id}` — rotates the secret
  /// (new one returned ONCE, old invalidated immediately).
  Future<WebhookSecret> rotateSecret(
      String projectId, String endpointId) async {
    final data = await _http.requestJson(
      method: 'POST',
      path:
          '/console/webhooks/${Uri.encodeComponent(endpointId)}/rotate?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
    return WebhookSecret.fromJson(data as Map<String, dynamic>);
  }
}
