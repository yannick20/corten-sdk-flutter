import 'http_transport.dart';
import 'models.dart';

/// Push notifications module (Cloud / Enterprise edition).
class PushModule {
  PushModule({required HttpTransport http}) : _http = http;

  final HttpTransport _http;

  /// Registers or updates the current user's push device (`POST /v1/devices`).
  ///
  /// Typical Flutter usage: pass the FCM token (`PushPlatform.android`) or
  /// APNs device token (`PushPlatform.ios`) obtained from `firebase_messaging`
  /// or your native push plugin.
  Future<void> register(RegisterDeviceRequest device) async {
    await _http.requestJson(
      method: 'POST',
      path: '/v1/devices',
      auth: AuthMode.user,
      body: device.toJson(),
    );
  }

  /// Unregisters a device belonging to the authenticated user (`DELETE /v1/devices/{id}`).
  Future<void> unregister(String deviceId) async {
    await _http.requestJson(
      method: 'DELETE',
      path: '/v1/devices/${Uri.encodeComponent(deviceId)}',
      auth: AuthMode.user,
    );
  }

  /// Enqueues push notifications for targeted users (`POST /v1/push`).
  Future<void> send(SendPushRequest request) async {
    await _http.requestJson(
      method: 'POST',
      path: '/v1/push',
      auth: AuthMode.auto,
      body: request.toJson(),
    );
  }
}
