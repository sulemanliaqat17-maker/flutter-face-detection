import 'dart:convert';

import 'package:flutter/services.dart';

/// Writes labelled training samples into the phone's Downloads folder so the
/// anti-spoof models can be retrained on real device frames.
class SampleSaver {
  static const MethodChannel _channel = MethodChannel('face_samples/save');

  static Future<String?> saveJpeg(String name, Uint8List bytes) {
    return _channel.invokeMethod<String>(
        'saveJpeg', <String, dynamic>{'name': name, 'bytes': bytes});
  }

  /// Writes a UTF-8 text file and replaces any earlier file of the same name,
  /// so one session leaves one frame log instead of a file per flush.
  static Future<String?> saveText(String name, String text) {
    return _channel.invokeMethod<String>(
        'saveText',
        <String, dynamic>{
          'name': name,
          'bytes': Uint8List.fromList(utf8.encode(text)),
        });
  }

  /// Where this device's samples live, so the UI can show it before a tap.
  static Future<String> directory() async =>
      await _channel.invokeMethod<String>('samplesDir') ??
      'Download/FaceSamples';

  /// Crops already salvaged per label (real/far/screen/print), read back from
  /// storage so the counters survive an app restart.
  static Future<Map<String, int>> counts() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'countSamples');
    if (raw == null) return const {};
    return {
      for (final e in raw.entries)
        if (e.key is String && e.value is int) e.key as String: e.value as int,
    };
  }
}
