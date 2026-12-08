import { describe, it, expect } from 'vitest';
import Decimal from 'decimal.js';
import { computeMonthEnd, goalSavingsForPaydays } from './service';

const d = (value: number) => new Decimal(value);
const on = (value: string) => new Date(`${value}T00:00:00Z`);
const twice = { paydayFrequency: 'semi-monthly', paydaySchedule: '15th & 30th' };

// Juan (revision plan): paid ₱20,000.00 on the 15th and 30th, today Dec 5, 2026.
const juan = {
  cash: d(18000),
  payLeft: d(20000 * 2),
  plannedIncome: d(0),
  unpaidBills: d(12000),
  plannedExpenses: d(500),
  goalSavings: d(3600),
};

describe('month-end forecast (formula 6)', () => {
  it('11: Juan ends December with ₱41,900.00', () => {
    expect(computeMonthEnd(juan).toFixed(2)).toBe('41900.00');
  });

  it('12: a ₱2,000.00 allowance on Dec 20 adds to it', () => {
    expect(computeMonthEnd({ ...juan, plannedIncome: d(2000) }).toFixed(2)).toBe('43900.00');
  });

  it('with the phone goal paused, Juan ends December with ₱45,500.00', () => {
    expect(computeMonthEnd({ ...juan, goalSavings: d(0) }).toFixed(2)).toBe('45500.00');
  });

  it('sets aside save per payday × the paydays left this month, Active goals only', () => {
    const phone = { target: d(12000), saved: d(3000), targetDate: on('2027-02-15'), status: 'active' };
    const paydays = [on('2026-12-15'), on('2026-12-30')];
    expect(goalSavingsForPaydays([phone], paydays, on('2026-12-05'), twice).toFixed(2)).toBe('3600.00');
    expect(
      goalSavingsForPaydays([{ ...phone, status: 'paused' }], paydays, on('2026-12-05'), twice).toFixed(2),
    ).toBe('0.00');
    // Skipped until Dec 30: the app leaves the goal out of this month, so the
    // server does too.
    expect(
      goalSavingsForPaydays(
        [{ ...phone, status: 'skip_this_payday', skipUntil: on('2026-12-30') }],
        paydays,
        on('2026-12-05'),
        twice,
      ).toFixed(2),
    ).toBe('0.00');
    // A skip that has already ended counts like an active goal.
    expect(
      goalSavingsForPaydays(
        [{ ...phone, status: 'skip_this_payday', skipUntil: on('2026-12-05') }],
        paydays,
        on('2026-12-05'),
        twice,
      ).toFixed(2),
    ).toBe('3600.00');
  });

  it('never sets aside more than the goal still needs', () => {
    // ₱1,001.00 needed by Dec 30: ₱501.00 a payday × 2 paydays = ₱1,002.00, so ₱1,001.00.
    const small = { target: d(1001), saved: d(0), targetDate: on('2026-12-30'), status: 'active' };
    const paydays = [on('2026-12-15'), on('2026-12-30')];
    expect(goalSavingsForPaydays([small], paydays, on('2026-12-05'), twice).toFixed(2)).toBe('1001.00');
  });
});
