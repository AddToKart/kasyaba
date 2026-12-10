import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/kasya_history_provider.dart';
import 'package:kasyaba/core/storage/secure_storage_service.dart';
import 'package:kasyaba/core/utils/kasya_verdict.dart';
import 'package:kasyaba/features/kasyaba/screens/kasya_history_screen.dart';

import 'support/qa_harness.dart';

KasyaHistoryEntry _entry(
  String item,
  double amount,
  KasyaVerdict verdict, {
  DateTime? checkedAt,
  DateTime? date,
}) => KasyaHistoryEntry(
  id: '$item-$amount-${checkedAt?.millisecondsSinceEpoch}',
  item: item,
  amount: amount,
  verdict: verdict,
  date: date ?? DateTime(2026, 12, 10),
  checkedAt: checkedAt ?? DateTime(2026, 12, 5),
);

Future<QaHarness> _open(
  WidgetTester tester,
  List<KasyaHistoryEntry> entries,
) async {
  final harness = QaHarness();
  await harness.pumpScreen(
    tester,
    const KasyaHistoryScreen(),
    overrides: [
      kasyaHistoryProvider.overrideWith(
        (ref) => _Seeded(ref.watch(secureStorageProvider), entries),
      ),
    ],
    viewport: const Size(800, 2400),
  );
  return harness;
}

class _Seeded extends KasyaHistoryNotifier {
  _Seeded(SecureStorageService storage, List<KasyaHistoryEntry> entries)
    : super(storage, null) {
    state = entries;
  }
}

void main() {
  group('helpers', () {
    test('months are newest first, and a month has only its own checks', () {
      final entries = [
        _entry('A', 1, KasyaVerdict.kasya, checkedAt: DateTime(2026, 10, 3)),
        _entry('B', 2, KasyaVerdict.kasya, checkedAt: DateTime(2026, 12, 3)),
        _entry('C', 3, KasyaVerdict.kasya, checkedAt: DateTime(2026, 12, 9)),
      ];
      expect(historyMonths(entries), [DateTime(2026, 12), DateTime(2026, 10)]);
      expect(
        historyIn(entries, DateTime(2026, 12)).map((e) => e.item),
        ['C', 'B'],
      );
    });

    test('pages hold ten checks', () {
      expect(historyPages(0), 1);
      expect(historyPages(10), 1);
      expect(historyPages(11), 2);
      expect(historyPages(30), 3);
    });

    test('the line under a check says what to do', () {
      final today = DateTime(2026, 12, 5);
      expect(
        historyNote(_entry('A', 1, KasyaVerdict.kasya, date: DateTime(2026, 12, 10)), today),
        'You plan to buy it on Dec 10',
      );
      expect(
        historyNote(_entry('A', 1, KasyaVerdict.medyoKasya, date: DateTime(2026, 12, 15)), today),
        'Check again on Dec 15',
      );
      expect(
        historyNote(_entry('A', 1, KasyaVerdict.hindiKasya, date: DateTime(2026, 12, 5)), today),
        'Check again before you buy',
      );
      expect(
        historyNote(_entry('A', 1, KasyaVerdict.kasya, date: DateTime(2026, 12, 5)), today),
        'You can buy it today',
      );
    });

    test('an icon fits what was bought', () {
      expect(purchaseIcon('Phone'), Icons.smartphone_rounded);
      expect(purchaseIcon('Laptop'), Icons.laptop_mac_rounded);
      expect(purchaseIcon('Rice cooker'), Icons.kitchen_rounded);
      expect(purchaseIcon('Something else'), Icons.shopping_bag_outlined);
    });
  });

  group('storage', () {
    test('checks are kept per account and come back after a restart', () async {
      final storage = QaFakeSecureStorage();
      final first = KasyaHistoryNotifier(storage, 'user-1');
      await first.add(_entry('Phone', 9000, KasyaVerdict.medyoKasya));
      await first.add(_entry('Laptop', 30000, KasyaVerdict.hindiKasya));
      expect(first.state.map((e) => e.item), ['Laptop', 'Phone']);

      final again = KasyaHistoryNotifier(storage, 'user-1');
      await Future<void>.delayed(Duration.zero);
      expect(again.state.map((e) => e.item), ['Laptop', 'Phone']);
      expect(again.state.last.verdict, KasyaVerdict.medyoKasya);

      final other = KasyaHistoryNotifier(storage, 'user-2');
      await Future<void>.delayed(Duration.zero);
      expect(other.state, isEmpty);
    });

    test('only the latest 500 are kept', () async {
      final notifier = KasyaHistoryNotifier(QaFakeSecureStorage(), 'user-1');
      for (var i = 0; i < KasyaHistoryNotifier.maxEntries + 3; i++) {
        await notifier.add(_entry('Item $i', 1, KasyaVerdict.kasya));
      }
      expect(notifier.state, hasLength(KasyaHistoryNotifier.maxEntries));
      expect(notifier.state.first.item, 'Item ${KasyaHistoryNotifier.maxEntries + 2}');
    });

    test('nothing is saved without a signed-in account', () async {
      final storage = QaFakeSecureStorage();
      final notifier = KasyaHistoryNotifier(storage, null);
      await notifier.add(_entry('Phone', 9000, KasyaVerdict.kasya));
      expect(storage.values.keys.where((k) => k.startsWith('kasya_history')), isEmpty);
    });

    test('a broken saved list is ignored', () async {
      final storage = QaFakeSecureStorage(
        initialValues: {'kasya_history_user-1': '[{"verdict": 9}, "x"]'},
      );
      final notifier = KasyaHistoryNotifier(storage, 'user-1');
      await Future<void>.delayed(Duration.zero);
      expect(notifier.state, isEmpty);
    });
  });

  group('History page', () {
    testWidgets('shows the month, the counts and each check', (tester) async {
      await _open(tester, [
        _entry('Rice cooker', 1800, KasyaVerdict.kasya, date: DateTime(2027, 12, 10)),
        _entry('Phone', 9000, KasyaVerdict.medyoKasya, date: DateTime(2027, 12, 15)),
        _entry('Laptop', 30000, KasyaVerdict.hindiKasya, date: DateTime(2027, 12, 24)),
      ]);
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Things you checked with KasyaBa?'), findsOneWidget);
      expect(find.text('DECEMBER 2026'), findsOneWidget);
      expect(find.text('3 checks'), findsOneWidget);
      for (final v in ['kasya', 'medyoKasya', 'hindiKasya']) {
        expect(
          tester.widget<Text>(find.byKey(ValueKey('history-count-$v'))).data,
          '1',
        );
      }
      expect(find.text('Rice cooker · ₱1,800.00'), findsOneWidget);
      expect(find.text('Phone · ₱9,000.00'), findsOneWidget);
      expect(find.text('Laptop · ₱30,000.00'), findsOneWidget);
      expect(find.text('Kasya'), findsNWidgets(2));
      expect(find.text('Medyo kasya'), findsNWidgets(2));
      expect(find.text('Hindi kasya'), findsNWidgets(2));
      expect(find.text('You plan to buy it on Dec 10'), findsOneWidget);
      expect(find.text('Check again on Dec 15'), findsOneWidget);
      expect(find.text('Check again on Dec 24'), findsOneWidget);
      // One page: no page controls.
      expect(find.byKey(const ValueKey('history-next')), findsNothing);
    });

    testWidgets('says so when nothing was checked yet', (tester) async {
      await _open(tester, const []);
      expect(find.byKey(const ValueKey('history-empty')), findsOneWidget);
      expect(find.textContaining('checks'), findsNothing);
    });

    testWidgets('one check is not "1 checks"', (tester) async {
      await _open(tester, [_entry('Phone', 9000, KasyaVerdict.kasya)]);
      expect(find.text('1 check'), findsOneWidget);
    });

    testWidgets('many checks are split into pages of ten', (tester) async {
      await _open(tester, [
        for (var i = 0; i < 23; i++)
          _entry(
            'Item $i',
            100.0 + i,
            KasyaVerdict.values[i % 3],
            checkedAt: DateTime(2026, 12, 5, 8, i),
          ),
      ]);
      expect(find.text('23 checks'), findsOneWidget);
      expect(find.text('Page 1 of 3'), findsOneWidget);
      // Newest first.
      expect(find.text('Item 22 · ₱122.00'), findsOneWidget);
      expect(find.text('Item 13 · ₱113.00'), findsOneWidget);
      expect(find.text('Item 12 · ₱112.00'), findsNothing);
      expect(
        tester.widget<IconButton>(find.byKey(const ValueKey('history-prev'))).onPressed,
        isNull,
      );

      await tester.tap(find.byKey(const ValueKey('history-next')));
      await qaSettle(tester);
      expect(find.text('Page 2 of 3'), findsOneWidget);
      expect(find.text('Item 12 · ₱112.00'), findsOneWidget);
      expect(find.text('Item 22 · ₱122.00'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('history-next')));
      await qaSettle(tester);
      expect(find.text('Page 3 of 3'), findsOneWidget);
      expect(find.text('Item 0 · ₱100.00'), findsOneWidget);
      expect(
        tester.widget<IconButton>(find.byKey(const ValueKey('history-next'))).onPressed,
        isNull,
      );
      // The counts are for the whole month, not the page.
      final counts = [
        for (final v in ['kasya', 'medyoKasya', 'hindiKasya'])
          tester.widget<Text>(find.byKey(ValueKey('history-count-$v'))).data,
      ];
      expect(counts, ['8', '8', '7']);

      await tester.tap(find.byKey(const ValueKey('history-prev')));
      await qaSettle(tester);
      expect(find.text('Page 2 of 3'), findsOneWidget);
    });

    testWidgets('older months are a tap away', (tester) async {
      await _open(tester, [
        _entry('December thing', 500, KasyaVerdict.kasya, checkedAt: DateTime(2026, 12, 3)),
        _entry('November thing', 700, KasyaVerdict.hindiKasya, checkedAt: DateTime(2026, 11, 20)),
      ]);
      expect(find.text('DECEMBER 2026'), findsOneWidget);
      expect(find.text('December thing · ₱500.00'), findsOneWidget);
      expect(find.text('November thing · ₱700.00'), findsNothing);

      await tester.tap(find.byTooltip('Older month'));
      await qaSettle(tester);
      expect(find.text('NOVEMBER 2026'), findsOneWidget);
      expect(find.text('November thing · ₱700.00'), findsOneWidget);
      expect(find.text('December thing · ₱500.00'), findsNothing);

      await tester.tap(find.byTooltip('Newer month'));
      await qaSettle(tester);
      expect(find.text('DECEMBER 2026'), findsOneWidget);
    });

    testWidgets('a small phone fits it', (tester) async {
      final harness = QaHarness();
      await harness.pumpScreen(
        tester,
        const KasyaHistoryScreen(),
        overrides: [
          kasyaHistoryProvider.overrideWith(
            (ref) => _Seeded(ref.watch(secureStorageProvider), [
              _entry(
                'A very long name for something that was checked with KasyaBa',
                9999999,
                KasyaVerdict.medyoKasya,
              ),
            ]),
          ),
        ],
        viewport: const Size(320, 700),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
