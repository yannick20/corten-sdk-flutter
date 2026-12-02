import 'dart:convert';
import 'package:http/http.dart' as http;

/// Structured API exception returned by `corten-server` (`{ error, message }`).
class CortenException implements Exception {
  const CortenException({
    required this.status,
    required this.code,
    required this.message,
    this.retryAfter,
  });

  /// HTTP status code (400, 401, 402, 403, 404, 409, 429, 500…).
  final int status;

  /// Machine-readable error code returned by Corten.
  final String code;

  /// Human-readable description.
  final String message;

  /// Present on `429 Too Many Requests`: seconds until the quota resets.
  final int? retryAfter;

  factory CortenException.fromResponse(http.Response response) {
    var code = 'http_${response.statusCode}';
    var message =
        response.reasonPhrase ?? 'Request failed (${response.statusCode})';

    if (response.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          if (decoded['error'] is String) code = decoded['error'] as String;
          if (decoded['message'] is String) {
            message = decoded['message'] as String;
          }
        }
      } catch (_) {
        // Non-JSON body: keep reasonPhrase.
      }
    }

    final retryHeader = response.headers['retry-after'];
    final retryAfter = retryHeader != null ? int.tryParse(retryHeader) : null;

    return CortenException(
      status: response.statusCode,
      code: code,
      message: message,
      retryAfter: retryAfter,
    );
  }

  @override
  String toString() {
    final retry = retryAfter != null ? ', retryAfter: ${retryAfter}s' : '';
    return 'CortenException($status $code: $message$retry)';
  }
}
