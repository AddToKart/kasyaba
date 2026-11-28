import Decimal from 'decimal.js';
import { describe, expect, it } from 'vitest';
import { isPayday, nextPayday, paycheckAmount, paydaysLeftInMonth } from './paydays';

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

  it('splits monthly pay by how often it arrives', () => {
    const salary = new Decimal(30000);
    expect(paycheckAmount(salary, 'semi-monthly').toFixed(2)).toBe('15000.00');
    expect(paycheckAmount(salary, 'monthly').toFixed(2)).toBe('30000.00');
    expect(paycheckAmount(salary, 'weekly').toFixed(2)).toBe('6923.08');
  });
});
