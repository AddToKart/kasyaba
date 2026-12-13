import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const db = vi.hoisted(() => {
  const buckets = [
    { key: 'needs', name: 'Recurring bills', kind: 'needs', percent: 65, categoryIds: [], note: '' },
    { key: 'savings', name: 'Savings', kind: 'savings', percent: 25, categoryIds: [], note: '' },
    { key: 'wants', name: 'Personal spending', kind: 'wants', percent: 10, categoryIds: [], note: '' },
  ];
  const tx = {
    allocationPlan: {
      findMany: vi.fn().mockResolvedValue([
        {
          effectiveFrom: new Date('2026-11-28T00:00:00Z'),
          monthlyIncome: '100000.00',
          payday: 28,
          buckets,
          createdAt: new Date('2026-11-20T00:00:00Z'),
        },
      ]),
    },
    incomeEntry: {
      findMany: vi.fn().mockResolvedValue([
        { id: 'i1', amount: '100000.00', payPeriod: new Date('2026-11-28T00:00:00Z'), bucketKey: null },
      ]),
    },
    expenseEntry: { findMany: vi.fn().mockResolvedValue([]) },
    bucketMove: { findMany: vi.fn() },
    billInstance: { findMany: vi.fn().mockResolvedValue([]) },
    savingsGoal: { findMany: vi.fn() },
    savingsContribution: { create: vi.fn() },
  };
  return { tx };
});

vi.mock('../../config/database', () => ({ prisma: { ...db.tx } }));
vi.mock('../bills/service', () => ({ generateBillInstances: vi.fn() }));

import { trimGoalsToSavings } from './service';

/** Savings holds 25,000.00; this much of it was moved out to Personal spending. */
const savingsMovedOut = (amount: number) =>
  db.tx.bucketMove.findMany.mockResolvedValue(
    amount === 0
      ? []
      : [
          {
            fromKey: 'savings',
            toKey: 'wants',
            amount: amount.toFixed(2),
            reason: 'cover',
            payBack: false,
            settledAt: null,
          },
        ],
  );

const goal = (id: string, amount: string, at: string) => ({
  id,
  contributions: [{ amount, createdAt: new Date(at) }],
});

describe('goals follow Savings down', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(new Date('2026-12-13T04:00:00Z'));
    db.tx.savingsContribution.create.mockReset();
    db.tx.savingsGoal.findMany.mockResolvedValue([
      goal('old', '6000.00', '2026-12-01T00:00:00Z'),
      goal('new', '4000.00', '2026-12-10T00:00:00Z'),
    ]);
  });
  afterEach(() => vi.useRealTimers());

  it('does nothing while Savings still covers every goal', async () => {
    savingsMovedOut(15000); // 10,000.00 left for 10,000.00 in goals
    await trimGoalsToSavings(db.tx as never, 'u1');
    expect(db.tx.savingsContribution.create).not.toHaveBeenCalled();
  });

  it('takes the shortfall off the goal saved into last', async () => {
    savingsMovedOut(16000); // 9,000.00 left for 10,000.00 in goals
    await trimGoalsToSavings(db.tx as never, 'u1');
    expect(db.tx.savingsContribution.create).toHaveBeenCalledTimes(1);
    expect(db.tx.savingsContribution.create.mock.calls[0][0].data).toMatchObject({
      goalId: 'new',
      amount: '-1000.00',
      notes: 'Taken out of Savings',
    });
  });

  it('carries on to the next goal when the newest has too little', async () => {
    savingsMovedOut(22000); // 3,000.00 left: 7,000.00 has to come off
    await trimGoalsToSavings(db.tx as never, 'u1');
    const taken = db.tx.savingsContribution.create.mock.calls.map((c) => [c[0].data.goalId, c[0].data.amount]);
    expect(taken).toEqual([
      ['new', '-4000.00'],
      ['old', '-3000.00'],
    ]);
  });

  it('empties the goals when Savings is gone', async () => {
    savingsMovedOut(25000);
    await trimGoalsToSavings(db.tx as never, 'u1');
    const total = db.tx.savingsContribution.create.mock.calls.reduce((s, c) => s + Number(c[0].data.amount), 0);
    expect(total).toBe(-10000);
  });
});
