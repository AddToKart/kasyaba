import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const db = vi.hoisted(() => {
  const now = new Date('2026-12-13T04:00:00Z');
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
    expenseEntry: { findMany: vi.fn().mockResolvedValue([]), create: vi.fn() },
    bucketMove: { findMany: vi.fn().mockResolvedValue([]) },
    billInstance: { findMany: vi.fn().mockResolvedValue([]) },
    savingsGoal: { findFirst: vi.fn(), update: vi.fn() },
    expenseCategory: { findFirst: vi.fn(), create: vi.fn() },
  };
  return { now, tx };
});

vi.mock('../../config/database', () => ({
  prisma: { ...db.tx, $transaction: (fn: (t: typeof db.tx) => unknown) => fn(db.tx) },
}));
vi.mock('../accounts/default-account', () => ({ defaultAccountId: vi.fn().mockResolvedValue('acc1') }));
vi.mock('../bills/service', () => ({ generateBillInstances: vi.fn() }));

import { ConflictError, ValidationError } from '../../lib/errors';
import { buyGoal } from './service';

describe('Goal achieved', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(db.now);
    db.tx.expenseEntry.create.mockReset();
    db.tx.savingsGoal.findFirst.mockResolvedValue({ id: 'g1', name: 'New phone', status: 'active' });
    db.tx.expenseCategory.findFirst.mockResolvedValue({ id: 'cat-goal' });
  });
  afterEach(() => vi.useRealTimers());

  it('is an expense from Savings under the Goal category, not Shopping', async () => {
    await buyGoal('u1', 'g1', { amount: 5000 } as never);
    expect(db.tx.expenseCategory.findFirst).toHaveBeenCalledWith({ where: { userId: null, name: 'Goal' } });
    expect(db.tx.expenseEntry.create.mock.calls[0][0].data).toMatchObject({
      categoryId: 'cat-goal',
      description: 'New phone',
      bucketKey: 'savings',
      amount: 5000,
    });
  });

  it('refuses a price Savings cannot pay (25,000.00 is all it has)', async () => {
    await buyGoal('u1', 'g1', { amount: 25000 } as never);
    expect(db.tx.expenseEntry.create).toHaveBeenCalledTimes(1);
    await expect(buyGoal('u1', 'g1', { amount: 25000.01 } as never)).rejects.toBeInstanceOf(ValidationError);
    expect(db.tx.expenseEntry.create).toHaveBeenCalledTimes(1);
  });

  it('refuses a goal that was already bought', async () => {
    db.tx.savingsGoal.findFirst.mockResolvedValue({ id: 'g1', name: 'New phone', status: 'completed' });
    await expect(buyGoal('u1', 'g1', { amount: 100 } as never)).rejects.toBeInstanceOf(ConflictError);
  });
});
