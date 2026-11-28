import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Saves and opens text files through the phone's own file screens, so the
/// person decides where a file goes (Downloads, Drive and so on). The native
/// side lives in `MainActivity.kt`.
class DeviceFiles {
  const DeviceFiles();

  static const channel = MethodChannel('com.kasyaba.app/files');

  /// Returns the saved file's name, or null when the person cancelled.
  Future<String?> saveText({
    required String filename,
    required String mimeType,
    required String content,
  }) => channel.invokeMethod<String>('saveTextFile', {
    'name': filename,
    'mimeType': mimeType,
    'content': content,
  });

  /// Returns the chosen file's text, or null when the person cancelled.
  Future<String?> pickText() => channel.invokeMethod<String>('pickTextFile');
}

final deviceFilesProvider = Provider<DeviceFiles>((ref) => const DeviceFiles());
