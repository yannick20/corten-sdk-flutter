import 'errors.dart';
import 'http_transport.dart';

/// A deployed Edge Function (`edge_functions` row).
class EdgeFunction {
  const EdgeFunction({
    required this.id,
    required this.name,
    required this.version,
    required this.verifyJwt,
    required this.timeoutMs,
    required this.secretKeys,
    required this.enabled,
    required this.createdAt,
    required this.updatedAt,
  });

  factory EdgeFunction.fromJson(Map<String, dynamic> json) => EdgeFunction(
        id: json['id'] as String,
        name: json['name'] as String,
        version: json['version'] as int,
        verifyJwt: json['verify_jwt'] as bool,
        timeoutMs: json['timeout_ms'] as int,
        secretKeys: (json['secret_keys'] as List<Object?>).cast<String>(),
        enabled: json['enabled'] as bool,
        createdAt: json['created_at'] as String,
        updatedAt: json['updated_at'] as String,
      );

  final String id;
  final String name;
  final int version;
  final bool verifyJwt;
  final int timeoutMs;
  /// Secret keys only — values are sealed AES-256-GCM, never readable again.
  final List<String> secretKeys;
  final bool enabled;
  final String createdAt;
  final String updatedAt;
}

/// Result of an Edge Function invocation.
class InvokeFunctionResult {
  const InvokeFunctionResult({
    required this.status,
    required this.body,
    required this.durationMs,
    required this.logs,
  });

  factory InvokeFunctionResult.fromJson(Map<String, dynamic> json) =>
      InvokeFunctionResult(
        status: json['status'] as int,
        body: json['body'],
        durationMs: json['duration_ms'] as int,
        logs: (json['logs'] as List<Object?>).cast<String>(),
      );

  final int status;
  final Object? body;
  final int durationMs;
  /// Captured `console.log` / `console.warn` / `console.error` output.
  final List<String> logs;
}

/// Input for [FunctionsModule.deploy].
class DeployFunctionInput {
  const DeployFunctionInput({
    required this.code,
    this.verifyJwt = true,
    this.timeoutMs = 5000,
    this.enabled = true,
  });

  /// JS source exposing `function handler(req, ctx) { ... }`.
  final String code;
  final bool verifyJwt;
  final int timeoutMs;
  final bool enabled;

  Map<String, dynamic> toJson() => {
        'code': code,
        'verify_jwt': verifyJwt,
        'timeout_ms': timeoutMs,
        'enabled': enabled,
      };
}

/// EDGE FUNCTIONS module (Cloud / Enterprise only — routes absent from the
/// Community binary: 404 in self-hosted).
///
/// JavaScript runs inside a Boa sandbox embedded in corten-server: isolated
/// per invocation, strict timeout, per-project AES-256-GCM sealed secrets
/// exposed via `ctx.env`. Console routes require the developer Console JWT —
/// set it with `corten.setConsoleToken(...)`.
class FunctionsModule {
  FunctionsModule({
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

  /// `GET /console/functions?project={id}` — lists the project's functions.
  Future<List<EdgeFunction>> list(String projectId) async {
    final data = await _http.requestJson(
      method: 'GET',
      path: '/console/functions?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
    return (data as List<Object?>)
        .map((e) => EdgeFunction.fromJson(e! as Map<String, dynamic>))
        .toList();
  }

  /// `PUT /console/functions/{name}?project={id}` — deploys (creates or updates).
  Future<EdgeFunction> deploy(
    String projectId,
    String name,
    DeployFunctionInput input,
  ) async {
    final data = await _http.requestJson(
      method: 'PUT',
      path:
          '/console/functions/${Uri.encodeComponent(name)}?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
      body: input.toJson(),
    );
    return EdgeFunction.fromJson(data as Map<String, dynamic>);
  }

  /// `DELETE /console/functions/{name}?project={id}` — deletes a function.
  Future<void> delete(String projectId, String name) async {
    await _http.requestJson(
      method: 'DELETE',
      path:
          '/console/functions/${Uri.encodeComponent(name)}?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
  }

  /// `PUT /console/functions/{name}/secrets?project={id}` — seals project secrets.
  Future<void> setSecrets(
    String projectId,
    String name,
    Map<String, String> secrets,
  ) async {
    await _http.requestJson(
      method: 'PUT',
      path:
          '/console/functions/${Uri.encodeComponent(name)}/secrets?project=${Uri.encodeComponent(projectId)}',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
      body: {'secrets': secrets},
    );
  }

  /// `GET /console/functions/{name}/logs?project={id}` — invocation history.
  Future<List<InvokeFunctionResult>> logs(
    String projectId,
    String name, {
    int limit = 50,
  }) async {
    final data = await _http.requestJson(
      method: 'GET',
      path:
          '/console/functions/${Uri.encodeComponent(name)}/logs?project=${Uri.encodeComponent(projectId)}&limit=$limit',
      auth: AuthMode.none,
      extraHeaders: _consoleHeaders(),
    );
    return (data as List<Object?>)
        .map((e) => InvokeFunctionResult.fromJson(e! as Map<String, dynamic>))
        .toList();
  }

  /// `POST /v1/functions/{name}` — invokes the project function.
  /// With `verify_jwt: true` (default), a user session (`auth.login`) is required.
  Future<InvokeFunctionResult> invoke(
    String name, {
    Object? body,
    Map<String, String>? query,
  }) async {
    final qs = query == null || query.isEmpty
        ? ''
        : '?${query.entries.map((e) => '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}').join('&')}';
    final data = await _http.requestJson(
      method: 'POST',
      path: '/v1/functions/${Uri.encodeComponent(name)}$qs',
      auth: AuthMode.auto,
      body: body ?? <String, dynamic>{},
    );
    return InvokeFunctionResult.fromJson(data as Map<String, dynamic>);
  }
}
