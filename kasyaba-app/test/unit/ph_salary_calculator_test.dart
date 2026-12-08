import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/utils/ph_salary_calculator.dart';

void main() {
  group('PH net pay estimate (formula 3)', () {
    test('17: ₱30,000.00 basic gives about ₱26,542.00 take-home pay', () {
      final res = PhSalaryCalculator.calculate(grossBasicSalary: 30000);
      expect(res.sssContribution, 1500);
      expect(res.philHealthContribution, 750);
      expect(res.pagIbigContribution, 200);
      expect(res.taxableIncome, 27550);
      // ₱1,007.55 in the table, rounded to the peso like every amount.
      expect(res.withholdingTax, 1008);
      expect(res.netMonthlyPay, 26542);
    });

    test('18: ₱4,000.00 basic pays the minimum ₱250.00 SSS (₱5,000.00 credit)', () {
      expect(PhSalaryCalculator.computeSss(4000), 250);
    });

    test(
      'SSS uses the 2025 credits, rounded to ₱500.00 and capped at ₱35,000.00',
      () {
        expect(PhSalaryCalculator.computeSss(4750), 250);
        expect(PhSalaryCalculator.computeSss(5249.99), 250);
        expect(PhSalaryCalculator.computeSss(5250), 275);
        expect(PhSalaryCalculator.computeSss(80000), 1750);
      },
    );

    test('Pag-IBIG is 1% up to ₱1,500.00, else 2% of at most ₱10,000.00', () {
      expect(PhSalaryCalculator.computePagIbig(1500), 15);
      expect(PhSalaryCalculator.computePagIbig(8000), 160);
      expect(PhSalaryCalculator.computePagIbig(50000), 200);
    });

    test('uses the BIR monthly table with whole-peso thresholds', () {
      double tax(double taxable) =>
          PhSalaryCalculator.computeWithholdingTax(taxable).$1;
      expect(tax(20833), 0);
      expect(tax(33333), 1875);
      // The table's bases (₱8,541.80 and so on), rounded to the peso.
      expect(tax(66667), 8542);
      expect(tax(166667), 33542);
      expect(tax(666667), 183542);
      expect(tax(70000), 9375);
    });

    test('adds non-taxable allowances after deductions', () {
      final res = PhSalaryCalculator.calculate(
        grossBasicSalary: 30000,
        nonTaxableAllowances: 2000,
      );
      expect(res.netMonthlyPay, 28542);
    });

    test('handles zero safely', () {
      final res = PhSalaryCalculator.calculate(grossBasicSalary: 0);
      expect(res.netMonthlyPay, 0);
      expect(res.sssContribution, 0);
    });
  });
}
