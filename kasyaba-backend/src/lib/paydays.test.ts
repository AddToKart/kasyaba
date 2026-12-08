import Decimal from 'decimal.js';
import { describe, expect, it } from 'vitest';
import {
  isPayday,
  lastPayday,
  lowestPaydaysInMonth,
  nextPayday,
  payInMonth,
  paydaysInMonth,
  paydaysLeftInMonth,
} from './paydays';

const on = (value: string) => new Date(`${value}T00:00:00Z`);
const text = (value: Date) => value.toISOString().slice(0, 10);
const twice = { paydayFrequency: 'semi-monthly', paydaySchedule: '15th & 30th' };

describe('paydays', () => {
  it('finds one remaining payday late in the month', () => {
    expect(paydaysLeftInMonth(on('2026-11-28'), twice)).toBe(1);
    expect(text(nextPayday(on('2026-11-28'), twice))).toBe('2026-11-30');
  });

  it('finds both paydays early in the month and none after the last', () => {
    expect(paydaysLeftInMonth(on('2026-11-01'), twice)).toBe(2);
    expect(paydaysLeftInMonth(on('2026-11-30'), twice)).toBe(0);
  });

  it('knows when today is a payday, including a short month', () => {
    expect(isPayday(on('2026-11-30'), twice)).toBe(true);
    expect(isPayday(on('2027-02-28'), twice)).toBe(true);
    expect(isPayday(on('2026-11-28'), twice)).toBe(false);
  });

  it('counts weekly paydays from a known date', () => {
    const weekly = { paydayFrequency: 'weekly', paydaySchedule: 'from 2026-11-06' };
    expect(paydaysLeftInMonth(on('2026-11-14'), weekly)).toBe(2);
    expect(isPayday(on('2026-11-20'), weekly)).toBe(true);
  });

  it('does not loop or guess today for weekly pay without a date', () => {
    const weekly = { paydayFrequency: 'weekly', paydaySchedule: '15th & 30th' };
    expect(paydaysLeftInMonth(on('2026-11-01'), weekly)).toBe(4);
    expect(isPayday(on('2026-11-01'), weekly)).toBe(false);
  });

  // Revision plan test cases (today is Sat Dec 5, 2026).
  it('5: twice a month on the 15th and 30th pays next on Dec 15', () => {
    expect(text(nextPayday(on('2026-12-05'), twice))).toBe('2026-12-15');
  });

  it('6: a day past month-end becomes the last day of February', () => {
    expect(paydaysInMonth(on('2027-02-01'), twice).map(text)).toEqual(['2027-02-15', '2027-02-28']);
  });

  it('7: every 2 weeks from Nov 27 pays Dec 11 and Dec 25, and 3 times in April 2027', () => {
    const every2 = { paydayFrequency: 'bi-weekly', paydaySchedule: 'from 2026-11-27' };
    expect(text(nextPayday(on('2026-12-05'), every2))).toBe('2026-12-11');
    expect(text(nextPayday(on('2026-12-11'), every2))).toBe('2026-12-25');
    expect(paydaysInMonth(on('2027-04-01'), every2).map(text))
      .toEqual(['2027-04-02', '2027-04-16', '2027-04-30']);
    expect(payInMonth(new Decimal(15000), on('2027-04-01'), every2).toFixed(2)).toBe('45000.00');
  });

  it('8: daily pay is paid weekly on the payout day, strictly after today', () => {
    // ₱600.00 × 6 workdays = ₱3,600.00 per payout, paid on Saturdays.
    const daily = { paydayFrequency: 'daily', paydaySchedule: 'from 2026-12-12' };
    expect(text(nextPayday(on('2026-12-05'), daily))).toBe('2026-12-12');
    expect(text(nextPayday(on('2026-12-12'), daily))).toBe('2026-12-19');
    // January 2027 has five Saturdays.
    expect(payInMonth(new Decimal(600 * 6), on('2027-01-01'), daily).toFixed(2)).toBe('18000.00');
  });

  it('9: ₱20,000.00 twice a month is ₱40,000.00 in December', () => {
    expect(payInMonth(new Decimal(20000), on('2026-12-05'), twice).toFixed(2)).toBe('40000.00');
  });

  it('finds the last payday on or before today', () => {
    expect(text(lastPayday(on('2026-12-05'), twice)!)).toBe('2026-11-30');
    expect(text(lastPayday(on('2026-12-15'), twice)!)).toBe('2026-12-15');
  });

  it('knows the paydays in the lowest-paid month', () => {
    expect(lowestPaydaysInMonth('monthly')).toBe(1);
    expect(lowestPaydaysInMonth('semi-monthly')).toBe(2);
    expect(lowestPaydaysInMonth('bi-weekly')).toBe(2);
    expect(lowestPaydaysInMonth('weekly')).toBe(4);
    expect(lowestPaydaysInMonth('daily')).toBe(4);
  });
});
