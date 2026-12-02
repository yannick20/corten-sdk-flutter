import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'errors.dart';

enum AuthMode { auto, user, apiKey, none }

abstract class AuthCredentialsProvider {
  String? get accessToken;
  String? get apiKey;
  bool get canAutoRefresh;
  Future<bool> refreshTokens();
}

class HttpTransport {
  HttpTransport({
    required String baseUrl,
    http.Client? httpClient,
  })  : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), ''),
        _client = httpClient ?? http.Client(),
        _ownsClient = httpClient == null;

  final String baseUrl;
  final http.Client _client;
  final bool _ownsClient;
  late AuthCredentialsProvider _auth;

  void attachAuth(AuthCredentialsProvider provider) {
    _auth = provider;
  }

  String? _resolveBearer(AuthMode mode) {
    switch (mode) {
      case AuthMode.none:
        return null;
      case AuthMode.apiKey:
        final key = _auth.apiKey;
        if (key == null || key.isEmpty) {
          throw const CortenException(
            status: 401,
            code: 'missing_api_key',
            message: 'apiKey is required for this operation',
          );
        }
        return key;
      case AuthMode.user:
        final token = _auth.accessToken;
        if (token == null || token.isEmpty) {
          throw const CortenException(
            status: 401,
            code: 'unauthorized',
            message: 'User session required — call auth.login() first',
          );
        }
        return token;
      case AuthMode.auto:
        return _auth.accessToken ?? _auth.apiKey;
    }
  }

  Future<dynamic> requestJson({
    required String method,
    required String path,
    Object? body,
    AuthMode auth = AuthMode.auto,
    Map<String, String>? extraHeaders,
    bool isRetry = false,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final headers = <String, String>{...?extraHeaders};

    final bearer = _resolveBearer(auth);
    if (bearer != null) {
      headers['Authorization'] = 'Bearer $bearer';
    }

    String? encodedBody;
    if (body != null) {
      headers['Content-Type'] = 'application/json';
      encodedBody = jsonEncode(body);
    }

    final req = http.Request(method, uri)..headers.addAll(headers);
    if (encodedBody != null) req.body = encodedBody;

    final streamed = await _client.send(req);
    final res = await http.Response.fromStream(streamed);

    if (_shouldRefresh(res.statusCode, auth, isRetry)) {
      final refreshed = await _auth.refreshTokens();
      if (refreshed) {
        return requestJson(
          method: method,
          path: path,
          body: body,
          auth: auth,
          extraHeaders: extraHeaders,
          isRetry: true,
        );
      }
    }

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw CortenException.fromResponse(res);
    }

    if (res.statusCode == 204 || res.statusCode == 202 || res.body.isEmpty) {
      return null;
    }

    final decoded = jsonDecode(res.body);
    if (decoded is Map<String, dynamic> && decoded.containsKey('data')) {
      return decoded['data'];
    }
    return decoded;
  }

  Future<Uint8List> requestBytes({
    required String path,
    AuthMode auth = AuthMode.auto,
    bool isRetry = false,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final headers = <String, String>{};
    final bearer = _resolveBearer(auth);
    if (bearer != null) headers['Authorization'] = 'Bearer $bearer';

    final res = await _client.get(uri, headers: headers);

    if (_shouldRefresh(res.statusCode, auth, isRetry)) {
      final refreshed = await _auth.refreshTokens();
      if (refreshed) {
        return requestBytes(path: path, auth: auth, isRetry: true);
      }
    }

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw CortenException.fromResponse(res);
    }
    return res.bodyBytes;
  }

  Future<Map<String, dynamic>> uploadMultipart({
    required String path,
    required Uint8List bytes,
    required String filename,
    required String mimeType,
    AuthMode auth = AuthMode.auto,
    bool isRetry = false,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final req = http.MultipartRequest('POST', uri);

    final bearer = _resolveBearer(auth);
    if (bearer != null) req.headers['Authorization'] = 'Bearer $bearer';

    req.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: filename,
        contentType: MediaType.parse(mimeType),
      ),
    );

    final streamed = await _client.send(req);
    final res = await http.Response.fromStream(streamed);

    if (_shouldRefresh(res.statusCode, auth, isRetry)) {
      final refreshed = await _auth.refreshTokens();
      if (refreshed) {
        return uploadMultipart(
          path: path,
          bytes: bytes,
          filename: filename,
          mimeType: mimeType,
          auth: auth,
          isRetry: true,
        );
      }
    }

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw CortenException.fromResponse(res);
    }

    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    return Map<String, dynamic>.from(decoded['data'] as Map);
  }

  bool _shouldRefresh(int status, AuthMode auth, bool isRetry) =>
      status == 401 &&
      !isRetry &&
      (auth == AuthMode.auto || auth == AuthMode.user) &&
      _auth.accessToken != null &&
      _auth.canAutoRefresh;

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
