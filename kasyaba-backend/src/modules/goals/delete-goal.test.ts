import { beforeEach, describe, expect, it, vi } from 'vitest';

const tx = vi.hoisted(() => ({
  bucketMove: { updateMany: vi.fn() },
  savingsContribution: { deleteMany: vi.fn() },
  savingsGoal: { delete: vi.fn() },
}));
const order = vi.hoisted(() => [] as string[]);

vi.mock('../../config/database', () => ({
  prisma: {
    user: { findUnique: vi.fn() },
    savingsGoal: {
      findFirst: vi.fn().mockResolvedValue({ id: 'g1', userId: 'u1', name: 'Phone', contributions: [] }),
    },
    $transaction: (fn: (t: typeof tx) => unknown) => fn(tx),
  },
}));
vi.mock('../allocation/service', () => ({ loadLedger: vi.fn() }));

import { deleteGoal } from './service';

describe('deleting a goal', () => {
  beforeEach(() => {
    order.length = 0;
    tx.bucketMove.updateMany.mockImplementation(async () => order.push('keep moves'));
    tx.savingsContribution.deleteMany.mockImplementation(async () => order.push('delete deposits'));
    tx.savingsGoal.delete.mockImplementation(async () => order.push('delete goal'));
  });

  it('keeps the money in Savings: the moves are let go of before the deposits go', async () => {
    await deleteGoal('u1', 'g1');
    expect(tx.bucketMove.updateMany).toHaveBeenCalledWith({
      where: { userId: 'u1', contribution: { goalId: 'g1' } },
      data: { contributionId: null },
    });
    // Deleting a deposit takes its move with it, which would send the money
    // back to Personal spending.
    expect(order).toEqual(['keep moves', 'delete deposits', 'delete goal']);
  });
});
