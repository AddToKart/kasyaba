import Decimal from 'decimal.js';
import { describe, expect, it } from 'vitest';
import { countsInReserve, paydaysLeftForGoal, savePerPayday } from './goal-savings';

const on = (value: string) => new Date(`${value}T00:00:00Z`);
const twice = { paydayFrequency: 'semi-monthly', paydaySchedule: '15th & 30th' };
const phone = {
  target: new Decimal(12000),
  saved: new Decimal(3000),
  targetDate: on('2027-02-15'),
  status: 'active',
};

describe('save per payday', () => {
  it('10: ₱12,000.00 by Feb 15 with ₱3,000.00 saved is ₱1,800.00 over 5 paydays', () => {
    expect(paydaysLeftForGoal(phone, on('2026-12-05'), twice)).toBe(5);
    expect(savePerPayday(phone, on('2026-12-05'), twice).toFixed(2)).toBe('1800.00');
  });

  it('resuming on Jan 15 keeps Feb 15 at ₱3,000.00, or Mar 15 at ₱1,800.00', () => {
    // Paydays after Jan 14: Jan 15, Jan 30, Feb 15.
    expect(savePerPayday(phone, on('2027-01-14'), twice).toFixed(2)).toBe('3000.00');
    const moved = { ...phone, targetDate: on('2027-03-15') };
    expect(savePerPayday(moved, on('2027-01-14'), twice).toFixed(2)).toBe('1800.00');
  });

  it('asks for everything left when no payday is left, and nothing once funded', () => {
    expect(savePerPayday(phone, on('2027-02-20'), twice).toFixed(2)).toBe('9000.00');
    expect(savePerPayday({ ...phone, saved: new Decimal(12000) }, on('2026-12-05'), twice).toFixed(2)).toBe('0.00');
  });

  it('rounds up to the centavo, so the last payday asks only for what is left', () => {
    // ₱9,000.00 over 7 paydays is ₱1,285.7142…, asked as ₱1,285.72.
    const seven = { ...phone, targetDate: on('2027-03-15') };
    expect(savePerPayday(seven, on('2026-12-05'), twice).toFixed(2)).toBe('1285.72');
    // After six of them, ₱1,285.68 is left for the last one.
    const last = { ...phone, saved: new Decimal('3000').plus(new Decimal('1285.72').times(6)), targetDate: on('2027-03-15') };
    expect(savePerPayday(last, on('2027-02-28'), twice).toFixed(2)).toBe('1285.68');
  });

  it('has no amount per payday for "Save when I can"', () => {
    expect(savePerPayday({ ...phone, status: 'flexible', targetDate: null }, on('2026-12-05'), twice).toFixed(2))
      .toBe('0.00');
  });
});

describe('counts in reserve', () => {
  it('counts active goals and leaves paused and flexible ones out', () => {
    expect(countsInReserve(phone, on('2026-12-05'))).toBe(true);
    expect(countsInReserve({ ...phone, status: 'paused' }, on('2026-12-05'))).toBe(false);
    expect(countsInReserve({ ...phone, status: 'flexible' }, on('2026-12-05'))).toBe(false);
  });

  it('skips this payday only: not counted until Dec 15, counted again from Dec 15', () => {
    const skipped = { ...phone, status: 'skip_this_payday', skipUntil: on('2026-12-15') };
    expect(countsInReserve(skipped, on('2026-12-05'))).toBe(false);
    expect(countsInReserve(skipped, on('2026-12-15'))).toBe(true);
  });
});
