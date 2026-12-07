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

    testWidgets('normal: one total until payday with its breakdown', (
      tester,
    ) async {
      await pump(
        tester,
        SafeToSpendCard(
          calc: _calc(),
          payPerPayout: 20000,
          onToggleVisibility: () {},
          onTapBreakdown: () {},
        ),
      );
      final label = tester.widget<Text>(find.text('SAFE TO SPEND UNTIL DEC 15'));
      expect(label.overflow, isNull);
      expect(find.text('₱11,700'), findsOneWidget);
      expect(find.text('₱18,000'), findsOneWidget);
      expect(find.text('−₱4,000'), findsOneWidget);
      expect(find.text('Savings (1 goal)'), findsOneWidget);
      expect(find.text('−₱1,800'), findsOneWidget);
      expect(find.text('−₱500'), findsOneWidget);
      expect(find.text('Next payday: Dec 15 · ₱20,000'), findsOneWidget);
      // No daily amount anywhere.
      expect(find.textContaining('/ day'), findsNothing);
      expect(find.textContaining('For the next'), findsNothing);
      expect(find.textContaining('Good to spend for the day'), findsNothing);
      expect(tester.takeException(), isNull);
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
          'Your bills and savings are ₱1,000 more than your cash before payday.',
        ),
        findsOneWidget,
      );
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
        find.text('Add the amounts of your 8 bills to see your safe-to-spend.'),
        findsOneWidget,
      );
      expect(find.text('₱100,000'), findsNothing);
      await tester.tap(find.text('Add bill amounts'));
      expect(opened, isTrue);
    });

    testWidgets('a paused goal is counted in the savings row', (tester) async {
      await pump(
        tester,
        SafeToSpendCard(
          calc: SafeToSpendCalculation(
            cash: 18000,
            billsDue: 4000,
            billsCount: 2,
            savings: 1800,
            goalReserves: const [
              GoalReserve(
                title: 'Phone',
                savePerPayday: 1800,
                savedSinceLastPayday: 0,
                paydaysLeft: 5,
              ),
            ],
            pausedGoals: 1,
            plannedExpenses: 500,
            nextPayday: DateTime(2026, 12, 15),
            daysUntilPayday: 10,
            paydaySchedule: '15th & 30th',
            paydayFrequency: 'semi-monthly',
          ),
        ),
      );
      expect(find.text('Savings (1 goal) · 1 paused'), findsOneWidget);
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
