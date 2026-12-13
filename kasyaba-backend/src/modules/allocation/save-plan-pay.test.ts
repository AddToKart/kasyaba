import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const db = vi.hoisted(() => {
  const now = new Date('2026-12-29T04:00:00Z');
  const buckets = [
    { key: 'needs', name: 'Recurring bills', kind: 'needs', percent: 65, categoryIds: [], note: '' },
    { key: 'savings', name: 'Savings', kind: 'savings', percent: 25, categoryIds: [], note: '' },
    { key: 'wants', name: 'Personal spending', kind: 'wants', percent: 10, categoryIds: [], note: '' },
  ];
  const plan = {
    effectiveFrom: new Date('2026-11-30T00:00:00Z'),
    monthlyIncome: '50000.00',
    payday: 30,
    buckets,
    createdAt: new Date('2026-12-29T04:00:00Z'),
  };
  const tx = {
    allocationPlan: {
      findMany: vi.fn(),
      findFirst: vi.fn().mockResolvedValue({ createdAt: plan.createdAt }),
      deleteMany: vi.fn(),
      upsert: vi.fn(),
      updateMany: vi.fn(),
    },
    incomeEntry: {
      findMany: vi.fn().mockResolvedValue([]),
      findFirst: vi.fn().mockResolvedValue(null),
      create: vi.fn(),
      update: vi.fn(),
      updateMany: vi.fn(),
    },
    expenseEntry: { findMany: vi.fn().mockResolvedValue([]), update: vi.fn() },
    bucketMove: { findMany: vi.fn().mockResolvedValue([]), updateMany: vi.fn(), create: vi.fn() },
    billInstance: { findMany: vi.fn().mockResolvedValue([]) },
    savingsContribution: { updateMany: vi.fn() },
    user: { update: vi.fn() },
  };
  return { now, plan, buckets, tx };
});

vi.mock('../../config/database', () => ({
  prisma: { ...db.tx, $transaction: (fn: (t: typeof db.tx) => unknown) => fn(db.tx) },
}));
vi.mock('../accounts/default-account', () => ({ defaultAccountId: vi.fn().mockResolvedValue('acc1') }));
vi.mock('../bills/service', () => ({ generateBillInstances: vi.fn() }));

import { savePlan } from './service';

const input = {
  monthlyIncome: '50000.00',
  payday: 30,
  buckets: db.buckets,
  startNow: true,
} as never;

const estimateRow = {
  id: 'est1',
  amount: '50000.00',
  source: 'Estimated pay',
  payPeriod: new Date('2026-11-30T00:00:00Z'),
  bucketKey: null,
};
const realPayRow = { ...estimateRow, id: 'pay1', source: 'Monthly pay' };

describe('Setup and the estimate', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(db.now);
    for (const fn of [
      db.tx.incomeEntry.create,
      db.tx.incomeEntry.update,
      db.tx.allocationPlan.findMany,
      db.tx.allocationPlan.upsert,
      db.tx.incomeEntry.findMany,
    ]) {
      fn.mockReset();
    }
    db.tx.incomeEntry.findMany.mockResolvedValue([]);
  });
  afterEach(() => vi.useRealTimers());

  it('finishing setup only estimates: the monthly amount is not a real pay', async () => {
    // No plan yet when setup starts; the saved one is there afterwards.
    db.tx.allocationPlan.findMany.mockResolvedValueOnce([]).mockResolvedValue([db.plan]);
    await savePlan('u1', input);

    expect(db.tx.incomeEntry.create).toHaveBeenCalledTimes(1);
    expect(db.tx.incomeEntry.create.mock.calls[0][0].data).toMatchObject({
      userId: 'u1',
      amount: '50000.00',
      // Marked as the estimate so Activity and income totals leave it out.
      source: 'Estimated pay',
      // Installed on Dec 29, so it is counted in the period that began Nov 30.
      payPeriod: new Date('2026-11-30T00:00:00Z'),
    });
  });

  it('saving My setup with the actual salary replaces the estimate, counted once', async () => {
    db.tx.allocationPlan.findMany.mockResolvedValue([db.plan]);
    db.tx.incomeEntry.findMany.mockResolvedValue([estimateRow]);
    await savePlan('u1', { ...input, monthlyIncome: '18000.00' });

    expect(db.tx.incomeEntry.create).not.toHaveBeenCalled();
    expect(db.tx.incomeEntry.update).toHaveBeenCalledTimes(1);
    const call = db.tx.incomeEntry.update.mock.calls[0][0];
    expect(call.where).toEqual({ id: 'est1' });
    expect(call.data).toMatchObject({
      amount: '18000.00',
      source: 'Monthly pay',
      payPeriod: new Date('2026-11-30T00:00:00Z'),
    });
    // The plan starts now so the actual salary is split by the new percentages.
    expect(db.tx.allocationPlan.upsert.mock.calls[0][0].where.userId_effectiveFrom.effectiveFrom).toEqual(
      new Date('2026-11-30T00:00:00Z'),
    );
  });

  it('the actual salary replaces an estimate left in an earlier period too', async () => {
    // It is Dec 31: the Dec 30 payday has passed since setup on Dec 29.
    vi.setSystemTime(new Date('2026-12-31T04:00:00Z'));
    db.tx.allocationPlan.findMany.mockResolvedValue([db.plan]);
    db.tx.incomeEntry.findMany.mockResolvedValue([estimateRow]);
    await savePlan('u1', { ...input, monthlyIncome: '18000.00' });

    const call = db.tx.incomeEntry.update.mock.calls[0][0];
    // Moved into the period under way, split by the plan saved for it.
    expect(call.data.payPeriod).toEqual(new Date('2026-12-30T00:00:00Z'));
    expect(db.tx.allocationPlan.upsert.mock.calls[0][0].where.userId_effectiveFrom.effectiveFrom).toEqual(
      new Date('2026-12-30T00:00:00Z'),
    );
  });

  it('editing after the real salary is in never touches it, and waits for payday', async () => {
    db.tx.allocationPlan.findMany.mockResolvedValue([db.plan]);
    db.tx.incomeEntry.findMany.mockResolvedValue([realPayRow]);
    await savePlan('u1', { ...input, monthlyIncome: '99000.00' });

    expect(db.tx.incomeEntry.create).not.toHaveBeenCalled();
    expect(db.tx.incomeEntry.update).not.toHaveBeenCalled();
    // Even though "start now" was asked for, the pay already in is not split
    // again: the change starts on the next payday (Dec 30).
    expect(db.tx.allocationPlan.upsert.mock.calls[0][0].where.userId_effectiveFrom.effectiveFrom).toEqual(
      new Date('2026-12-30T00:00:00Z'),
    );
  });

  it('adds no pay when an existing setup with no pay in is edited', async () => {
    db.tx.allocationPlan.findMany.mockResolvedValue([db.plan]);
    await savePlan('u1', input);
    expect(db.tx.incomeEntry.create).not.toHaveBeenCalled();
    expect(db.tx.incomeEntry.update).not.toHaveBeenCalled();
  });
});
