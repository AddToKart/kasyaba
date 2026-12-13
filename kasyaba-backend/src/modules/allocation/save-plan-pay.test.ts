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

describe('Finishing setup', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(db.now);
    db.tx.incomeEntry.create.mockReset();
    db.tx.allocationPlan.findMany.mockReset();
  });
  afterEach(() => vi.useRealTimers());

  it('counts the monthly pay as this period\'s pay at once, with no question asked', async () => {
    // No plan yet when setup starts; the saved one is there afterwards.
    db.tx.allocationPlan.findMany.mockResolvedValueOnce([]).mockResolvedValue([db.plan]);
    await savePlan('u1', input);

    expect(db.tx.incomeEntry.create).toHaveBeenCalledTimes(1);
    expect(db.tx.incomeEntry.create.mock.calls[0][0].data).toMatchObject({
      userId: 'u1',
      amount: '50000.00',
      source: 'Monthly pay',
      // Installed on Dec 29, so it is the pay of the period that began Nov 30.
      payPeriod: new Date('2026-11-30T00:00:00Z'),
    });
  });

  it('adds no pay when an existing setup is edited', async () => {
    db.tx.allocationPlan.findMany.mockResolvedValue([db.plan]);
    await savePlan('u1', input);
    expect(db.tx.incomeEntry.create).not.toHaveBeenCalled();
  });
});
