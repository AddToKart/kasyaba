import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../../config/database', () => ({
  prisma: {
    user: { findUnique: vi.fn() },
    savingsGoal: {
      findMany: vi.fn(),
      findFirst: vi.fn(),
      updateMany: vi.fn(),
      update: vi.fn(),
      create: vi.fn(),
    },
  },
}));

import { prisma } from '../../config/database';
import * as goalService from './service';

const userId = 'user-1';

function makeGoal(over: Record<string, unknown> = {}) {
  return {
    id: 'goal-1',
    userId,
    name: 'Phone',
    targetAmount: 12000,
    targetDate: new Date('2027-02-15T00:00:00.000Z'),
    category: null,
    status: 'active',
    skipUntil: null,
    createdAt: new Date('2026-11-01T00:00:00.000Z'),
    updatedAt: new Date('2026-11-01T00:00:00.000Z'),
    contributions: [
      { amount: 2000, contributedAt: new Date('2026-11-20T00:00:00.000Z') },
      { amount: 1000, contributedAt: new Date('2026-12-02T00:00:00.000Z') },
    ],
    ...over,
  };
}

describe('goals use one rule: save per payday', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    // Sat Dec 5, 2026 in Manila.
    vi.setSystemTime(new Date('2026-12-05T04:00:00.000Z'));
    vi.mocked(prisma.user.findUnique).mockResolvedValue({
      timezone: 'Asia/Manila',
      paydayFrequency: 'semi-monthly',
      paydaySchedule: '15th & 30th',
    } as never);
    vi.mocked(prisma.savingsGoal.updateMany).mockResolvedValue({ count: 0 } as never);
  });

  afterEach(() => {
    vi.useRealTimers();
    vi.clearAllMocks();
  });

  it('lists ₱1,800.00 per payday for ₱9,000.00 left over 5 paydays', async () => {
    vi.mocked(prisma.savingsGoal.findMany).mockResolvedValue([makeGoal()] as never);
    const [goal] = await goalService.listGoals(userId);
    expect(goal).toMatchObject({
      currentAmount: 3000,
      savePerPayday: 1800,
      paydaysLeft: 5,
      countsInReserve: true,
      // Saved since the last payday (Nov 30).
      savedSinceLastPayday: 1000,
    });
  });

  it('turns a skipped goal back to active once its payday has come', async () => {
    vi.mocked(prisma.savingsGoal.findMany).mockResolvedValue([] as never);
    await goalService.listGoals(userId);
    expect(prisma.savingsGoal.updateMany).toHaveBeenCalledWith({
      where: { userId, status: 'skip_this_payday', skipUntil: { lte: new Date('2026-12-05T00:00:00.000Z') } },
      data: { status: 'active', skipUntil: null },
    });
  });

  it('skips this payday until the next payday', async () => {
    vi.mocked(prisma.savingsGoal.findFirst).mockResolvedValue(makeGoal() as never);
    await goalService.updateGoal(userId, 'goal-1', { status: 'skip_this_payday' });
    expect(prisma.savingsGoal.update).toHaveBeenCalledWith({
      where: { id: 'goal-1' },
      data: { status: 'skip_this_payday', skipUntil: new Date('2026-12-15T00:00:00.000Z') },
    });
  });

  it('makes a goal without a deadline a "Save when I can" goal', async () => {
    await goalService.createGoal(userId, { name: 'Trip', targetAmount: '5000.00' });
    expect(vi.mocked(prisma.savingsGoal.create).mock.calls[0][0].data).toMatchObject({
      status: 'flexible',
      targetDate: null,
    });
  });

  it('needs a target date before a goal can count again', async () => {
    vi.mocked(prisma.savingsGoal.findFirst).mockResolvedValue(
      makeGoal({ status: 'flexible', targetDate: null }) as never,
    );
    await expect(goalService.updateGoal(userId, 'goal-1', { status: 'active' })).rejects.toThrow(
      'A goal with a deadline needs a target date.',
    );
  });
});
