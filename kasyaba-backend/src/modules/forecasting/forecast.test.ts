import { describe, it, expect } from 'vitest';
import Decimal from 'decimal.js';
import { computeMonthEnd, goalSavingsForPaydays } from './service';

const d = (value: number) => new Decimal(value);
const on = (value: string) => new Date(`${value}T00:00:00Z`);
const twice = { paydayFrequency: 'semi-monthly', paydaySchedule: '15th & 30th' };

// Juan (revision plan): paid ₱20,000 on the 15th and 30th, today Dec 5, 2026.
const juan = {
  cash: d(18000),
  payLeft: d(20000 * 2),
  plannedIncome: d(0),
  unpaidBills: d(12000),
  plannedExpenses: d(500),
  goalSavings: d(3600),
  avgDaily: d(500),
  daysLeft: 26,
};

describe('month-end forecast (formula 6)', () => {
  it('11: Juan ends December with ₱28,900', () => {
    expect(computeMonthEnd(juan).toFixed(2)).toBe('28900.00');
  });

  it('12: a ₱2,000 allowance on Dec 20 adds to it', () => {
    expect(computeMonthEnd({ ...juan, plannedIncome: d(2000) }).toFixed(2)).toBe('30900.00');
  });

  it('with the phone goal paused, Juan ends December with ₱32,500', () => {
    expect(computeMonthEnd({ ...juan, goalSavings: d(0) }).toFixed(2)).toBe('32500.00');
  });

  it('sets aside save per payday × the paydays left this month, Active goals only', () => {
    const phone = { target: d(12000), saved: d(3000), targetDate: on('2027-02-15'), status: 'active' };
    const paydays = [on('2026-12-15'), on('2026-12-30')];
    expect(goalSavingsForPaydays([phone], paydays, on('2026-12-05'), twice).toFixed(2)).toBe('3600.00');
    expect(
      goalSavingsForPaydays([{ ...phone, status: 'paused' }], paydays, on('2026-12-05'), twice).toFixed(2),
    ).toBe('0.00');
    // Skipped for the Dec 15 payday only, then counted on Dec 30.
    expect(
      goalSavingsForPaydays(
        [{ ...phone, status: 'skip_this_payday', skipUntil: on('2026-12-30') }],
        paydays,
        on('2026-12-05'),
        twice,
      ).toFixed(2),
    ).toBe('1800.00');
  });
});
