import { describe, it, expect } from 'vitest';
import Decimal from 'decimal.js';
import { computeHealthScore } from './service';

const d = (value: number) => new Decimal(value);

describe('financial health score (formula 9)', () => {
  it('19: Juan scores 10 + 20 + 30 = 60, Fair', () => {
    const result = computeHealthScore({
      income: d(40000),
      saved: d(3600),
      spent: d(34000),
      billsPaid: 9,
      billsOverdue: 1,
    });
    expect(result.parts).toEqual({ savings: 10, bills: 20, spending: 30 });
    expect(result).toMatchObject({ score: 60, grade: 'Fair' });
  });

  it('20: compares raw ratios, so 9.5% saved is 10 points and 90.5% spent is 15', () => {
    const result = computeHealthScore({
      income: d(1000),
      saved: d(95),
      spent: d(905),
      billsPaid: 0,
      billsOverdue: 0,
    });
    expect(result.parts).toEqual({ savings: 10, bills: 30, spending: 15 });
  });

  it('gives full marks and Excellent for strong finances', () => {
    expect(
      computeHealthScore({ income: d(50000), saved: d(10000), spent: d(30000), billsPaid: 20, billsOverdue: 0 }),
    ).toMatchObject({ score: 100, grade: 'Excellent' });
  });

  it('uses the band edges exactly', () => {
    const at = (saved: number, spent: number, paid: number, overdue: number) =>
      computeHealthScore({ income: d(100), saved: d(saved), spent: d(spent), billsPaid: paid, billsOverdue: overdue }).parts;
    expect(at(20, 90, 19, 1)).toEqual({ savings: 40, bills: 30, spending: 30 });
    expect(at(10, 100, 4, 1)).toEqual({ savings: 25, bills: 20, spending: 15 });
    expect(at(0, 101, 1, 1)).toEqual({ savings: 0, bills: 10, spending: 0 });
    expect(at(0, 101, 1, 3)).toEqual({ savings: 0, bills: 0, spending: 0 });
  });

  it('grades Needs Attention below 50', () => {
    expect(
      computeHealthScore({ income: d(100), saved: d(0), spent: d(120), billsPaid: 1, billsOverdue: 3 }),
    ).toMatchObject({ score: 0, grade: 'Needs Attention' });
  });

  it('shows "Not enough data" with no income', () => {
    expect(
      computeHealthScore({ income: d(0), saved: d(0), spent: d(500), billsPaid: 0, billsOverdue: 0 }),
    ).toEqual({ score: null, grade: 'Not enough data', parts: null });
  });
});
