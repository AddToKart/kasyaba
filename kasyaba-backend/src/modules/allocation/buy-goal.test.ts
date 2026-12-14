import { beforeEach, describe, expect, it, vi } from 'vitest';

const db = vi.hoisted(() => {
  const tx = {
    allocationPlan: { findMany: vi.fn().mockResolvedValue([]) },
    incomeEntry: { findMany: vi.fn().mockResolvedValue([]) },
    expenseEntry: { findMany: vi.fn().mockResolvedValue([]), create: vi.fn() },
    bucketMove: { findMany: vi.fn().mockResolvedValue([]), create: vi.fn() },
    billInstance: { findMany: vi.fn().mockResolvedValue([]) },
    savingsGoal: { findFirst: vi.fn(), update: vi.fn() },
    expenseCategory: { findFirst: vi.fn(), create: vi.fn() },
  };
  return { tx };
});

vi.mock('../../config/database', () => ({
  prisma: { ...db.tx, $transaction: (fn: (t: typeof db.tx) => unknown) => fn(db.tx) },
}));
vi.mock('../accounts/default-account', () => ({ defaultAccountId: vi.fn().mockResolvedValue('acc1') }));
vi.mock('../bills/service', () => ({ generateBillInstances: vi.fn() }));

import { ConflictError, NotFoundError } from '../../lib/errors';
import { buyGoalSchema } from './validation';
import { buyGoal } from './service';

describe('Goal achieved', () => {
  beforeEach(() => {
    db.tx.expenseEntry.create.mockReset();
    db.tx.bucketMove.create.mockReset();
    db.tx.savingsGoal.update.mockReset();
    db.tx.expenseCategory.create.mockReset();
    db.tx.savingsGoal.findFirst.mockResolvedValue({ id: 'g1', name: 'New phone', status: 'active' });
  });

  it('only marks the goal done: no expense, no move, no category', async () => {
    await buyGoal('u1', 'g1');
    expect(db.tx.savingsGoal.update).toHaveBeenCalledWith({
      where: { id: 'g1' },
      data: { status: 'completed', skipUntil: null },
    });
    expect(db.tx.expenseEntry.create).not.toHaveBeenCalled();
    expect(db.tx.bucketMove.create).not.toHaveBeenCalled();
    expect(db.tx.expenseCategory.create).not.toHaveBeenCalled();
  });

  it('refuses a goal that is already done', async () => {
    db.tx.savingsGoal.findFirst.mockResolvedValue({ id: 'g1', name: 'New phone', status: 'completed' });
    await expect(buyGoal('u1', 'g1')).rejects.toBeInstanceOf(ConflictError);
    expect(db.tx.savingsGoal.update).not.toHaveBeenCalled();
  });

  it('refuses a goal that is not the user\'s', async () => {
    db.tx.savingsGoal.findFirst.mockResolvedValue(null);
    await expect(buyGoal('u1', 'nope')).rejects.toBeInstanceOf(NotFoundError);
  });

  it('accepts the old app\'s body, with a price, and ignores it', () => {
    expect(buyGoalSchema.parse({ amount: '11500.50' })).toEqual({});
    expect(buyGoalSchema.parse({})).toEqual({});
  });
});
