import { describe, expect, it } from 'vitest';
import { computeSpendingInsights, type InsightInput } from './insights';

const now = new Date('2026-11-20T04:00:00.000Z');
const at = (date: string) => new Date(`${date}T04:00:00.000Z`);
const spend = (date: string, amount: number, category = 'Food', isBill = false) => ({
  date: at(date),
  amount,
  category,
  isBill,
});

function run(overrides: Partial<InsightInput>) {
  return computeSpendingInsights({
    now,
    timeZone: 'Asia/Manila',
    expenses: [],
    incomes: [],
    billTemplates: [],
    monthlySalary: null,
    ...overrides,
  });
}

const find = (list: ReturnType<typeof run>, kind: string) => list.find((i) => i.kind === kind);

describe('spending insights', () => {
  it('says nothing without records', () => {
    expect(run({})).toEqual([]);
  });

  it('compares this month pace with earlier months and ignores bill payments', () => {
    const insights = run({
      expenses: [
        spend('2026-10-10', 3100), // 100 a day over 31 days
        spend('2026-11-05', 4000), // 200 a day over 20 days
        spend('2026-11-06', 9000, 'Utilities', true),
      ],
    });
    const pace = find(insights, 'pace')!;
    expect(pace.tone).toBe('watch');
    expect(pace.detail).toContain('₱200.00 a day this month');
    expect(pace.detail).toContain('₱100.00 a day in recent months (+100%)');
    expect(find(insights, 'category')!.title).toBe('Food is your biggest spending');
  });

  it('finds the weekday that costs the most only with enough weeks', () => {
    // Saturdays are large; Mondays are small.
    const saturdays = ['2026-10-17', '2026-10-24', '2026-10-31', '2026-11-07', '2026-11-14'];
    const mondays = ['2026-10-19', '2026-10-26', '2026-11-02', '2026-11-09'];
    const insights = run({
      expenses: [...saturdays.map((d) => spend(d, 1000)), ...mondays.map((d) => spend(d, 50))],
    });
    expect(find(insights, 'weekday')!.title).toBe('You spend the most on Saturdays');
    expect(find(run({ expenses: saturdays.slice(0, 3).map((d) => spend(d, 1000)) }), 'weekday')).toBeUndefined();
  });

  it('turns repeating bills into a monthly cost and share of pay', () => {
    const bills = find(
      run({
        billTemplates: [
          { defaultAmount: '1000', recurrence: 'monthly' },
          { defaultAmount: '120', recurrence: 'weekly' },
          { defaultAmount: '600', recurrence: 'biweekly' },
          { defaultAmount: '9999', recurrence: 'none' },
        ],
        monthlySalary: 10000,
      }),
      'bills',
    )!;
    expect(bills.title).toBe('Repeating bills cost about ₱2,820.00 a month');
    expect(bills.detail).toBe('3 repeating bills. That is 28% of your monthly pay.');
  });

  it('describes steady and changing income from complete months', () => {
    const steady = run({
      incomes: [
        { date: at('2026-09-15'), amount: 25000 },
        { date: at('2026-10-15'), amount: 25500 },
        { date: at('2026-11-15'), amount: 1 },
      ],
    });
    expect(find(steady, 'income')!.title).toBe('Your income has been steady');
    const changing = run({
      incomes: [
        { date: at('2026-09-15'), amount: 10000 },
        { date: at('2026-10-15'), amount: 20000 },
      ],
    });
    expect(find(changing, 'income')!.title).toBe('Your income changes from month to month');
  });
});
