import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/files/device_files.dart';
import 'package:kasyaba/core/utils/calendar_day.dart';

void main() {
  group('calendar days from the server', () {
    test('a stored day is read as written', () {
      expect(calendarDay('2026-11-29T00:00:00.000Z'), DateTime(2026, 11, 29));
      expect(calendarDay('2026-11-29'), DateTime(2026, 11, 29));
    });

    test('an exact moment is read on the phone\'s calendar', () {
      const raw = '2026-11-28T16:01:37.126Z';
      final local = DateTime.parse(raw).toLocal();
      expect(calendarDay(raw), DateTime(local.year, local.month, local.day));
    });

    test('an entry written before its date was planned ahead', () {
      final day = DateTime(2026, 11, 29);
      expect(
        wasPlannedAhead(DateTime(2026, 11, 28, 20).toIso8601String(), day),
        isTrue,
      );
      expect(
        wasPlannedAhead(DateTime(2026, 11, 29, 0, 5).toIso8601String(), day),
        isFalse,
      );
      expect(wasPlannedAhead(null, day), isFalse);
    });
  });

  group('device files', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('saving hands the file to Android and returns its name', () async {
      MethodCall? seen;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(DeviceFiles.channel, (call) async {
        seen = call;
        return call.method == 'saveTextFile' ? 'backup.json' : null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(DeviceFiles.channel, null),
      );

      const files = DeviceFiles();
      final name = await files.saveText(
        filename: 'backup.json',
        mimeType: 'application/json',
        content: '{}',
      );

      expect(name, 'backup.json');
      expect(seen!.arguments, {
        'name': 'backup.json',
        'mimeType': 'application/json',
        'content': '{}',
      });
      // Closing the picker returns null rather than an error.
      expect(await files.pickText(), isNull);
    });
  });
}
