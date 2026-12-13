// "How we calculate" shows a worked sum for every formula. Each sum must be
// right, and the same builders the screens use must give the same figures.

import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/shared/widgets/formula_examples.dart';
import 'package:kasyaba/shared/widgets/formula_help.dart';

void main() {
  final samples = FormulaExamples.samples();

  test('every formula on the page has a worked sum', () {
    for (final formula in Formulas.all) {
      expect(samples[formula.title], isNotEmpty, reason: formula.title);
      expect(
        samples[formula.title]!.any((line) => line.startsWith('=')),
        isTrue,
        reason: '${formula.title} shows no answer',
      );
    }
  });

  test('the sums are right', () {
    expect(samples['Your split'], ['₱50,000.00 × 20%', '= ₱10,000.00']);
    expect(samples['Left in a part'], ['₱15,000.00 − ₱4,000.00', '= ₱11,000.00']);
    // Money in − spent = left; a day = left ÷ days; at this pace = left ÷ a day.
    expect(samples['Personal spending'], [
      '₱15,000.00 − ₱3,000.00 spent',
      '= ₱12,000.00',
    ]);
    expect(samples['Left to place'], [
      '₱15,000.00 − (₱5,000.00 + ₱6,000.00 + ₱4,000.00)',
      '= ₱0.00',
    ]);
    expect(samples['About a day'], ['₱12,000.00 ÷ 20 days', '= ₱600.00 a day']);
    expect(samples['At this pace'], ['₱12,000.00 ÷ ₱800.00 a day', '= 15 days']);
    expect(samples['Net'], ['₱25,000.00 − ₱18,000.00', '= ₱7,000.00']);
    expect(samples['Income'], ['2 entries', '= ₱33,000.00']);
    expect(samples['Spent'], [
      '₱3,000.00 + ₱2,000.00 + ₱1,000.00',
      '= ₱6,000.00',
    ]);
    expect(samples['Total saved'], ['₱5,000.00 + ₱2,500.00', '= ₱7,500.00']);
    expect(samples['Still needed'], ['₱30,000.00 − ₱500.00', '= ₱29,500.00']);
    // 29,500 ÷ 6 = 4,916.666…, rounded up to the centavo.
    expect(samples['Save each pay'], ['₱29,500.00 ÷ 6 pays', '= ₱4,916.67 a pay']);
    expect(samples['Progress'], ['₱5,000.00 ÷ ₱20,000.00 × 100', '= 25%']);
    expect(samples['Share of spending'], [
      '₱3,000.00 ÷ ₱6,000.00 × 100',
      '= 50% on Food',
    ]);
    expect(samples['After this expense'], ['₱1,200.00 − ₱200.00', '= ₱1,000.00']);
    expect(samples['Short by'], ['₱500.00 more went out than came in', '= ₱500.00']);
    // ₱50,000 over 12 months = 4,166.666…, rounded up.
    expect(samples['Each month'], ['₱50,000.00 ÷ 12 months', '= ₱4,166.67 a month']);
    // ₱15,000 needed; Savings gets ₱2,700 for 6 paydays = ₱16,200.
    expect(samples['Do your goals fit?'], [
      'Needed: ₱5,000.00 + ₱10,000.00',
      'Needed: ₱15,000.00',
      'Savings then: ₱0.00 + ₱2,700.00 × 6',
      '= ₱16,200.00',
    ]);
  });

  test('over-placing says by how much, and an empty one says all is left', () {
    expect(FormulaExamples.leftToPlace(100, [150]).example, [
      '₱100.00 − (₱150.00)',
      '= over by ₱50.00',
    ]);
    expect(FormulaExamples.leftToPlace(500, []).example, [
      '₱500.00 − ₱0.00 placed',
      '= ₱500.00',
    ]);
    // Centavos: 0.10 + 0.20 is exactly 0.30.
    expect(FormulaExamples.leftToPlace(0.3, [0.1, 0.2]).example.last, '= ₱0.00');
  });
}
