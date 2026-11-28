import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/files/device_files.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/calendar_day.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/features/dashboard/widgets/hero_safe_spend_card.dart';
import 'package:kasyaba/app/theme/app_theme.dart';

DailySafeSpendCalculation _calc(double numerator, int days) =>
    DailySafeSpendCalculation(
      totalLiquidBalance: numerator,
      unpaidBillsDue: 0,
      unpaidBillsCount: 0,
      scheduledGoalContributions: 0,
      activeGoalsCount: 0,
      daysUntilPayday: days,
      nextPayday: DateTime(2026, 11, 28 + days),
      numerator: numerator,
      dailySafeSpend: numerator / days,
      paydaySchedule: '15th & 30th',
      paydayFrequency: 'semi-monthly',
    );

TransactionEntry _expense(
  double amount, {
  bool isBill = false,
  bool plannedAhead = false,
  String status = 'posted',
  String account = 'cash',
  DateTime? date,
}) => TransactionEntry(
  id: '$amount-$isBill-$plannedAhead-$status',
  title: 'Entry',
  amount: amount,
  isExpense: true,
  date: date ?? DateTime(2026, 11, 28),
  categoryName: 'Food',
  accountId: account,
  status: status,
  isBill: isBill,
  plannedAhead: plannedAhead,
);

void main() {
  final today = DateTime(2026, 11, 28, 15);

  group('left of today\'s limit', () {
    test('today\'s spending is taken off once', () {
      // 12,500.50 over 2 days, then 150.25 spent.
      final allowance = calculateTodayAllowance(_calc(12350.25, 2), [
        _expense(150.25),
      ], now: today);

      expect(allowance.limit, closeTo(6250.25, 0.001));
      expect(allowance.left, closeTo(6100.00, 0.001));
    });

    test('bills and expenses planned ahead were already set aside', () {
      final allowance = calculateTodayAllowance(_calc(8835.25, 1), [
        _expense(2500, isBill: true),
        _expense(1000, plannedAhead: true),
      ], now: today);

      expect(allowance.spent, 0);
      expect(allowance.left, closeTo(8835.25, 0.001));
    });

    test('other days, planned entries and left-out wallets do not count', () {
      final allowance = calculateTodayAllowance(
        _calc(1000, 2),
        [
          _expense(100, date: DateTime(2026, 11, 27)),
          _expense(200, status: 'planned'),
          _expense(300, account: 'savings'),
        ],
        excludedAccountIds: {'savings'},
        now: today,
      );

      expect(allowance.spent, 0);
      expect(allowance.limit, 500);
    });

    testWidgets('the Home label is never cut off with an ellipsis', (
      tester,
    ) async {
      // Wide, because the test font is far wider than the app's real one.
      tester.view.physicalSize = const Size(700, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme().dark,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: HeroSafeSpendCard(
                totalBalance: 12350.25,
                safeSpendCalc: _calc(12350.25, 1),
                today: const TodayAllowance(limit: 6250.25, spent: 150.25),
                isVisible: true,
                onToggleVisibility: () {},
                onExpense: () {},
                onIncome: () {},
                onTapBreakdown: () {},
              ),
            ),
          ),
        ),
      );

      final label = tester.widget<Text>(find.text('SAFE TO SPEND TODAY'));
      expect(label.overflow, isNull);
      expect(tester.takeException(), isNull);
      expect(find.text('₱6,100.00 left'), findsOneWidget);
      expect(find.text('For the next 1 day, until Nov 29 payday'), findsOneWidget);
    });
  });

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
