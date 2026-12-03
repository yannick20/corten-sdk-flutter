import 'errors.dart';
import 'http_transport.dart';

/// Cron job target: HTTP webhook or Edge Function (Cloud only).
enum CronTargetType { http, function }

/// A scheduled cron job (`cron_jobs` row).
class CronJob {
  const CronJob({
    required this.id,
    required this.name,
    required this.schedule,
    required this.targetType,
    required this.targetUrl,
    required this.targetFunction,
    required this.httpMethod,
    required this.hasHeaders,
    required this.payload,
    required this.timeoutMs,
    required this.maxRetries,
    required this.enabled,
    required this.nextRunAt,
    required this.lastRunAt,
    required this.lastStatus,
    required this.createdAt,
    required this.updatedAt,
  });

  factory CronJob.fromJson(Map<String, dynamic> json) => CronJob(
        id: json['id'] as String,
        name: json['name'] as String,
        schedule: json['schedule'] as String,
        targetType: CronTargetType.values.firstWhere(
          (t) => t.name == json['target_type'],
          orElse: () => CronTargetType.http,
        ),
        targetUrl: json['target_url'] as String?,
        targetFunction: json['target_function'] as String?,
        httpMethod: json['http_method'] as String,
        hasHeaders: json['has_headers'] as bool,
        payload: json['payload'],
        timeoutMs: json['timeout_ms'] as int,
        maxRetries: json['max_retries'] as int,
        enabled: json['enabled'] as bool,
        nextRunAt: json['next_run_at'] as String,
        lastRunAt: json['last_run_at'] as String?,
        lastStatus: json['last_status'] as String?,
        createdAt: json['created_at'] as String,
        updatedAt: json['updated_at'] as String,
      );

  final String id;
  final String name;
  /// Standard 5-field cron expression (UTC), e.g. `0 3 * * *`.
  final String schedule;
  final CronTargetType targetType;
  final String? targetUrl;
  final String? targetFunction;
  final String httpMethod;
  final bool hasHeaders;
  final Object? payload;
  final int timeoutMs;
  final int maxRetries;
  final bool enabled;
  final String nextRunAt;
  final String? lastRunAt;
  final String? lastStatus;
  final String createdAt;
  final String updatedAt;
}

/// One execution record of a cron job (`cron_runs` row).
class CronRun {
  const CronRun({
    required this.id,
    required this.jobId,
    required this.status,
    required this.attempt,
    required this.httpStatus,
    required this.durationMs,
    required this.responsePreview,
    required this.errorMessage,
    required this.startedAt,
    required this.finishedAt,
  });

  factory CronRun.fromJson(Map<String, dynamic> json) => CronRun(
        id: json['id'] as String,
        jobId: json['job_id'] as String,
        status: json['status'] as String,
        attempt: json['attempt'] as int,
        httpStatus: json['http_status'] as int?,
        durationMs: json['duration_ms'] as int?,
        responsePreview: json['response_preview'] as String?,
        errorMessage: json['error_message'] as String?,
        startedAt: json['started_at'] as String,
        finishedAt: json['finished_at'] as String?,
      );

  final String id;
  final String jobId;
  final String status;
  final int attempt;
  final int? httpStatus;
  final int? durationMs;
  final String? responsePreview;
  final String? errorMessage;
  final String startedAt;
  final String? finishedAt;
}

/// Input for [CronModule.create].
class CreateCronJobInput {
  const CreateCronJobInput({
    required this.name,
    required this.schedule,
    this.targetType = CronTargetType.http,
    this.targetUrl,
    this.targetFunction,
    this.httpMethod = 'POST',
    this.headers,
    this.payload,
    this.timeoutMs = 10000,
    this.maxRetries = 3,
    this.enabled = true,
  });

  final String name;
  final String schedule;
  final CronTargetType targetType;
  final String? targetUrl;
  final String? targetFunction;
  final String httpMethod;
  /// Sealed AES-256-GCM server-side, never readable again.
  final Map<String, String>? headers;
  final Object? payload;
  final int timeoutMs;
  final int maxRetries;
  final bool enabled;

  Map<String, dynamic> toJson() => {
        'name': name,
        'schedule': schedule,
        'target_type': targetType.name,
        'http_method': httpMethod,
        'timeout_ms': timeoutMs,
        'max_retries': maxRetries,
        'enabled': enabled,
        if (targetUrl != null) 'target_url': targetUrl,
        if (targetFunction != null) 'target_function': targetFunction,
        if (headers != null) 'headers': headers,
        if (payload != null) 'payload': payload,
      };
}

/// Input for [CronModule.update] — absent fields are left unchanged.
class UpdateCronJobInput {
  const UpdateCronJobInput({
    this.schedule,
    this.targetType,
    this.targetUrl,
    this.targetFunction,
    this.httpMethod,
    this.headers,
    this.payload,
    this.timeoutMs,
    this.maxRetries,
    this.enabled,
  });

  final String? schedule;
  final CronTargetType? targetType;
  final String? targetUrl;
  final String? targetFunction;
  final String? httpMethod;
  final Map<String, String>? headers;
  final Object? payload;
  final int? timeoutMs;
  final int? maxRetries;
  final bool? enabled;

  Map<String, dynamic> toJson() => {
        if (schedule != null) 'schedule': schedule,
        if (targetType != null) 'target_type': targetType!.name,
        if (targetUrl != null) 'target_url': targetUrl,
        if (targetFunction != null) 'target_function': targetFunction,
        if (httpMethod != null) 'http_method': httpMethod,
        if (headers != null) 'headers': headers,
        if (payload != null) 'payload': payload,
        if (timeoutMs != null) 'timeout_ms': timeoutMs,
        if (maxRetries != null) 'max_retries': maxRetries,
        if (enabled != null) 'enabled': enabled,
      };
}

/// CRON JOBS & SCHEDULED TASKS module (Community + Cloud editions).
///
/// Console routes require the developer Console JWT — set it with
/// `corten.setConsoleToken(...)` after a `/console/auth/login` call.
class CronModule {
  CronModule({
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

  /// `GET /console/cron?project={id}` — lists the project's cron jobs.
  Future<List<CronJob>> list(String projectId) async {
    final data = await _http.requestJson(
      method: 'GET',
      path: '/console/cron?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
    return (data as List<Object?>)
        .map((e) => CronJob.fromJson(e! as Map<String, dynamic>))
        .toList();
  }

  /// `POST /console/cron?project={id}` — creates a cron job.
  Future<CronJob> create(String projectId, CreateCronJobInput input) async {
    final data = await _http.requestJson(
      method: 'POST',
      path: '/console/cron?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
      body: input.toJson(),
    );
    return CronJob.fromJson(data as Map<String, dynamic>);
  }

  /// `PUT /console/cron/{id}?project={id}` — updates a cron job.
  Future<CronJob> update(String projectId, String jobId, UpdateCronJobInput input) async {
    final data = await _http.requestJson(
      method: 'PUT',
      path:
          '/console/cron/${Uri.encodeComponent(jobId)}?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
      body: input.toJson(),
    );
    return CronJob.fromJson(data as Map<String, dynamic>);
  }

  /// `DELETE /console/cron/{id}?project={id}` — deletes a cron job and its history.
  Future<void> delete(String projectId, String jobId) async {
    await _http.requestJson(
      method: 'DELETE',
      path:
          '/console/cron/${Uri.encodeComponent(jobId)}?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
  }

  /// `POST /console/cron/{id}/trigger?project={id}` — immediate manual run.
  Future<CronRun> trigger(String projectId, String jobId) async {
    final data = await _http.requestJson(
      method: 'POST',
      path:
          '/console/cron/${Uri.encodeComponent(jobId)}/trigger?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
    return CronRun.fromJson(data as Map<String, dynamic>);
  }

  /// `GET /console/cron/{id}/runs?project={id}` — execution history.
  Future<List<CronRun>> runs(String projectId, String jobId, {int limit = 20}) async {
    final data = await _http.requestJson(
      method: 'GET',
      path:
          '/console/cron/${Uri.encodeComponent(jobId)}/runs?project=${Uri.encodeComponent(projectId)}&limit=$limit',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
    return (data as List<Object?>)
        .map((e) => CronRun.fromJson(e! as Map<String, dynamic>))
        .toList();
  }

  /// `GET /v1/cron` — server api_key variant of [list].
  Future<List<CronJob>> listServer() async {
    final data = await _http.requestJson(
      method: 'GET',
      path: '/v1/cron',
      auth: AuthMode.apiKey,
    );
    return (data as List<Object?>)
        .map((e) => CronJob.fromJson(e! as Map<String, dynamic>))
        .toList();
  }

  /// `POST /v1/cron/{name}/trigger` — triggers a job by name (server api_key).
  Future<CronRun> triggerServer(String name) async {
    final data = await _http.requestJson(
      method: 'POST',
      path: '/v1/cron/${Uri.encodeComponent(name)}/trigger',
      auth: AuthMode.apiKey,
    );
    return CronRun.fromJson(data as Map<String, dynamic>);
  }
}
