import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/files/device_files.dart';
import 'package:kasyaba/core/utils/calendar_day.dart';
import 'package:kasyaba/core/utils/deterministic_math.dart';
import 'package:kasyaba/features/dashboard/widgets/safe_to_spend_card.dart';
import 'package:kasyaba/app/theme/app_theme.dart';

SafeToSpendCalculation _calc({
  double cash = 18000,
  double bills = 4000,
  double savings = 1800,
  double planned = 500,
}) => SafeToSpendCalculation(
  cash: cash,
  billsDue: bills,
  billsCount: 2,
  savings: savings,
  goalReserves: const [
    GoalReserve(
      title: 'Phone',
      savePerPayday: 1800,
      savedSinceLastPayday: 0,
      paydaysLeft: 5,
    ),
  ],
  plannedExpenses: planned,
  nextPayday: DateTime(2026, 12, 15),
  daysUntilPayday: 10,
  paydaySchedule: '15th & 30th',
  paydayFrequency: 'semi-monthly',
);

void main() {
  group('the safe-to-spend card (Home and the setup result)', () {
    Future<void> pump(WidgetTester tester, Widget card) async {
      // Wide, because the test font is far wider than the app's real one.
      tester.view.physicalSize = const Size(700, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme().dark,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: card,
            ),
          ),
        ),
      );
    }

    testWidgets('normal: the daily budget, with what is spent and left today', (
      tester,
    ) async {
      await pump(
        tester,
        SafeToSpendCard(
          calc: _calc(),
          onToggleVisibility: () {},
          onTapBreakdown: () {},
        ),
      );
      // ₱11,700 over the 10 days until payday.
      expect(find.text('DAILY BUDGET'), findsOneWidget);
      expect(find.text('₱1,170'), findsOneWidget);
      expect(find.text('/ day'), findsOneWidget);
      expect(
        find.text(
          'Try not to spend more than this today, so your money lasts until '
          'your next pay (Dec 15).',
        ),
        findsOneWidget,
      );
      expect(find.text('Spent today ₱0'), findsOneWidget);
      expect(find.text('₱1,170 left'), findsOneWidget);
      expect(find.text('All your money'), findsOneWidget);
      expect(find.text('₱18,000'), findsOneWidget);
      expect(find.text('How?'), findsOneWidget);
      // The breakdown lines live behind "How?".
      expect(find.text('Bills before your next pay'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('spending today does not shrink the budget, only what is left', (
      tester,
    ) async {
      // The ₱250 is already out of the ₱18,000, so it is added back first.
      await pump(tester, SafeToSpendCard(calc: _calc(), spentToday: 250));
      expect(find.text('₱1,195'), findsOneWidget);
      expect(find.text('Spent today ₱250'), findsOneWidget);
      expect(find.text('₱945 left'), findsOneWidget);
    });

    testWidgets('going over the day budget shows how much over', (tester) async {
      await pump(tester, SafeToSpendCard(calc: _calc(), spentToday: 1500));
      // (11,700 + 1,500) ÷ 10 = ₱1,320 a day; ₱180 over.
      expect(find.text('₱1,320'), findsOneWidget);
      expect(find.text('₱0 left'), findsNothing);
      expect(find.text('₱180 over'), findsOneWidget);
    });

    testWidgets('short: ₱0 and how much more the bills and savings are', (
      tester,
    ) async {
      await pump(
        tester,
        SafeToSpendCard(calc: _calc(cash: 3000, bills: 4000, savings: 0, planned: 0)),
      );
      expect(find.text('₱0'), findsOneWidget);
      expect(
        find.text(
          'Your bills and savings are ₱1,000 more than your cash before your next pay.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Spent today'), findsNothing);
      expect(find.textContaining('Risky'), findsNothing);
    });

    testWidgets('missing bill amounts: no number and a button to add them', (
      tester,
    ) async {
      var opened = false;
      await pump(
        tester,
        SafeToSpendCard(
          calc: _calc(cash: 100000, bills: 0, savings: 0, planned: 0),
          missingBillAmounts: 8,
          onAddBillAmounts: () => opened = true,
        ),
      );
      expect(
        find.text('Add the amounts of your 8 bills to see your daily budget.'),
        findsOneWidget,
      );
      expect(find.text('₱100,000'), findsNothing);
      await tester.tap(find.text('Add bill amounts'));
      expect(opened, isTrue);
    });

    testWidgets('pay skipped in setup: asks for the pay, with no number', (
      tester,
    ) async {
      var opened = false;
      await pump(
        tester,
        SafeToSpendCard(
          calc: _calc(),
          needsPay: true,
          onSetPay: () => opened = true,
        ),
      );
      expect(
        find.text('Add your pay and when you get it to see your daily budget.'),
        findsOneWidget,
      );
      expect(find.text('/ day'), findsNothing);
      expect(find.text('How?'), findsNothing);
      await tester.tap(find.text('Set up my pay'));
      expect(opened, isTrue);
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
