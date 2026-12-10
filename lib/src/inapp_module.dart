import 'errors.dart';
import 'http_transport.dart';

/// In-app campaign: message displayed inside the app when its trigger fires.
class InAppCampaign {
  const InAppCampaign({
    required this.id,
    required this.name,
    required this.trigger,
    required this.audience,
    required this.content,
    required this.frequencyCap,
    required this.active,
    required this.createdAt,
    required this.impressions,
    required this.clicks,
  });

  factory InAppCampaign.fromJson(Map<String, dynamic> json) => InAppCampaign(
        id: json['id'] as String,
        name: json['name'] as String,
        trigger: json['trigger'] as Map<String, dynamic>,
        audience: json['audience'] as Map<String, dynamic>,
        content: json['content'] as Map<String, dynamic>,
        frequencyCap: json['frequency_cap'] as int,
        active: json['active'] as bool,
        createdAt: json['created_at'] as String,
        impressions: json['impressions'] as int,
        clicks: json['clicks'] as int,
      );

  final String id;
  final String name;

  /// When to show the message (event match, screen, etc.).
  final Map<String, dynamic> trigger;

  /// Targeting rules.
  final Map<String, dynamic> audience;

  /// Message payload (title, body, image...).
  final Map<String, dynamic> content;

  /// Max displays per user.
  final int frequencyCap;
  final bool active;
  final String createdAt;
  final int impressions;
  final int clicks;
}

/// One in-app message ready to render, as returned by the data plane.
class InAppMessage {
  const InAppMessage({
    required this.id,
    required this.name,
    required this.trigger,
    required this.content,
  });

  factory InAppMessage.fromJson(Map<String, dynamic> json) => InAppMessage(
        id: json['id'] as String,
        name: json['name'] as String,
        trigger: json['trigger'] as Map<String, dynamic>,
        content: json['content'] as Map<String, dynamic>,
      );

  final String id;
  final String name;
  final Map<String, dynamic> trigger;
  final Map<String, dynamic> content;
}

/// Input for [InAppModule.create].
class CreateInAppCampaignInput {
  const CreateInAppCampaignInput({
    required this.name,
    required this.trigger,
    required this.audience,
    required this.content,
    this.frequencyCap = 1,
  });

  final String name;

  /// When to show the message (event match, screen, etc.).
  final Map<String, dynamic> trigger;

  /// Targeting rules.
  final Map<String, dynamic> audience;

  /// Message payload (title, body, image...).
  final Map<String, dynamic> content;

  /// Max displays per user.
  final int frequencyCap;

  Map<String, dynamic> toJson() => {
        'name': name,
        'trigger': trigger,
        'audience': audience,
        'content': content,
        'frequency_cap': frequencyCap,
      };
}

/// IN-APP messaging module — campaigns displayed inside the app.
///
/// Console routes (developer JWT via `setConsoleToken`) manage campaigns;
/// data-plane routes (`/v1/inapp*`) use the standard user session.
class InAppModule {
  InAppModule({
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

  /// `GET /console/inapp?project={id}` — lists the project's campaigns.
  Future<List<InAppCampaign>> list(String projectId) async {
    final data = await _http.requestJson(
      method: 'GET',
      path: '/console/inapp?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
    return (data as List<Object?>)
        .map((e) => InAppCampaign.fromJson(e! as Map<String, dynamic>))
        .toList();
  }

  /// `POST /console/inapp?project={id}` — creates a campaign.
  Future<InAppCampaign> create(
      String projectId, CreateInAppCampaignInput input) async {
    final data = await _http.requestJson(
      method: 'POST',
      path: '/console/inapp?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
      body: input.toJson(),
    );
    return InAppCampaign.fromJson(data as Map<String, dynamic>);
  }

  /// `DELETE /console/inapp/{id}?project={id}` — deletes a campaign.
  Future<void> delete(String projectId, String campaignId) async {
    await _http.requestJson(
      method: 'DELETE',
      path:
          '/console/inapp/${Uri.encodeComponent(campaignId)}?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
  }

  /// `POST /console/inapp/{id}/toggle` — enables or disables a campaign.
  Future<void> toggle(
    String projectId,
    String campaignId, {
    required bool active,
  }) async {
    await _http.requestJson(
      method: 'POST',
      path: '/console/inapp/${Uri.encodeComponent(campaignId)}/toggle',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
      body: {'active': active},
    );
  }

  /// `GET /v1/inapp` — in-app messages for the current user
  /// (standard user auth, data plane).
  Future<List<InAppMessage>> messages() async {
    final data = await _http.requestJson(
      method: 'GET',
      path: '/v1/inapp',
    );
    return (data as List<Object?>)
        .map((e) => InAppMessage.fromJson(e! as Map<String, dynamic>))
        .toList();
  }

  /// `POST /v1/inapp/track` — reports an impression/click for a campaign
  /// (standard user auth, data plane).
  Future<void> track(String campaignId) async {
    await _http.requestJson(
      method: 'POST',
      path: '/v1/inapp/track',
      body: {'campaign_id': campaignId},
    );
  }
}
