import 'dart:typed_data';

import 'http_transport.dart';
import 'models.dart';

/// Encrypted object storage module (`AES-256-GCM` per project on MinIO/S3).
class StorageModule {
  StorageModule({required HttpTransport http}) : _http = http;

  final HttpTransport _http;

  /// Uploads raw bytes (`POST /v1/storage/upload`) and returns metadata + signed URL.
  Future<UploadResult> upload(
    Uint8List bytes, {
    required String filename,
    String mimeType = 'application/octet-stream',
  }) async {
    final data = await _http.uploadMultipart(
      path: '/v1/storage/upload',
      bytes: bytes,
      filename: filename,
      mimeType: mimeType,
    );
    return UploadResult.fromJson(data);
  }

  /// Downloads decrypted bytes (`GET /v1/storage/files/{id}`).
  ///
  /// If [signedToken] is supplied, no `Authorization` header is needed.
  Future<Uint8List> download(String fileId, {String? signedToken}) {
    final qs = signedToken != null
        ? '?token=${Uri.encodeQueryComponent(signedToken)}'
        : '';
    return _http.requestBytes(
      path: '/v1/storage/files/${Uri.encodeComponent(fileId)}$qs',
      auth: signedToken != null ? AuthMode.none : AuthMode.auto,
    );
  }

  /// Resolves a relative `signed_url` returned by [upload] into an absolute [Uri].
  Uri resolveSignedUrl(String signedUrl) {
    if (signedUrl.startsWith('http://') || signedUrl.startsWith('https://')) {
      return Uri.parse(signedUrl);
    }
    final normalized = signedUrl.startsWith('/') ? signedUrl : '/$signedUrl';
    return Uri.parse('${_http.baseUrl}$normalized');
  }

  /// Deletes a file from S3 and database metadata (`DELETE /v1/storage/files/{id}`).
  Future<void> delete(String fileId) async {
    await _http.requestJson(
      method: 'DELETE',
      path: '/v1/storage/files/${Uri.encodeComponent(fileId)}',
    );
  }
}
