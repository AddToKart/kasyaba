import Decimal from 'decimal.js';
import { describe, expect, it } from 'vitest';
import { averageDailySpending } from './everyday-spending';

const on = (value: string) => new Date(`${value}T00:00:00Z`);
const spent = (date: string, amount: number) => ({ date: on(date), amount: new Decimal(amount) });

describe('average daily spending', () => {
  it('13: a new user with 5 days of records is divided by 14', () => {
    const average = averageDailySpending(
      [spent('2026-12-01', 1000), spent('2026-12-03', 1500), spent('2026-12-05', 500)],
      on('2026-12-01'),
      on('2026-12-05'),
    );
    expect(average.days).toBe(14);
    // ₱3,000 ÷ 14 = ₱214.29, shown and used as ₱214.
    expect(average.daily.toFixed(2)).toBe('214.00');
  });

  it('caps the window at the last 30 days', () => {
    // ₱15,000 in the last 30 days is ₱500 a day; older spending is left out.
    const average = averageDailySpending(
      [spent('2026-10-01', 9000), spent('2026-11-06', 7000), spent('2026-12-05', 8000)],
      on('2026-01-01'),
      on('2026-12-05'),
    );
    expect(average.days).toBe(30);
    expect(average.daily.toFixed(2)).toBe('500.00');
  });

  it('is zero without records', () => {
    expect(averageDailySpending([], null, on('2026-12-05')).daily.toFixed(2)).toBe('0.00');
  });
});
