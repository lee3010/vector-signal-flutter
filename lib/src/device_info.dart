import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Phone name and operating system version, read once from the native side.
class DeviceInfo {
  final String? deviceModel;
  final String? osVersion;

  const DeviceInfo({this.deviceModel, this.osVersion});

  static const MethodChannel _channel = MethodChannel('vector_signal/native');

  /// Never throws: on platforms without the native part both values are null.
  static Future<DeviceInfo> read() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const DeviceInfo();
    }
    try {
      final info = await _channel.invokeMapMethod<String, String>('deviceInfo');
      return DeviceInfo(
        deviceModel: _clean(info?['deviceModel'], 100),
        osVersion: _clean(info?['osVersion'], 50),
      );
    } catch (_) {
      return const DeviceInfo();
    }
  }

  static String? _clean(String? value, int max) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed.length <= max ? trimmed : trimmed.substring(0, max);
  }
}
