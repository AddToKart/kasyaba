import Decimal from 'decimal.js';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const create = vi.fn();
vi.mock('../../config/database', () => {
  const tx = { savingsContribution: { create: (args: unknown) => create(args) } };
  return {
    prisma: {
      user: { findUnique: vi.fn() },
      allocationPlan: { count: vi.fn().mockResolvedValue(1) },
      financialAccount: { findFirst: vi.fn() },
      savingsGoal: { findFirst: vi.fn() },
      savingsContribution: { findUnique: vi.fn(), create: (args: unknown) => create(args) },
      $transaction: (fn: (t: typeof tx) => unknown) => fn(tx),
    },
  };
});
vi.mock('../allocation/service', () => ({ loadLedger: vi.fn() }));

import { prisma } from '../../config/database';
import { loadLedger } from '../allocation/service';
import { ValidationError } from '../../lib/errors';
import { addContribution } from './service';

const part = (key: string, kind: string, left: number) => ({ key, name: key, kind, left: new Decimal(left) });

function ledgerWith(parts: ReturnType<typeof part>[]) {
  vi.mocked(loadLedger).mockResolvedValue({ ledger: { buckets: parts }, today: new Date() } as never);
}

const input = { amount: '5000.00', contributedAt: '2026-12-13' } as never;

describe('a goal deposit paid from another part', () => {
  beforeEach(() => {
    create.mockReset();
    vi.mocked(loadLedger).mockReset();
    create.mockResolvedValue({ id: 'c1' });
    vi.mocked(prisma.savingsGoal.findFirst).mockResolvedValue({
      id: 'g1',
      userId: 'u1',
      name: 'Phone',
      targetAmount: 5000,
      targetDate: null,
      category: null,
      status: 'flexible',
      skipUntil: null,
      createdAt: new Date(),
      updatedAt: new Date(),
      contributions: [],
    } as never);
    ledgerWith([part('needs', 'needs', 0), part('savings', 'savings', 34000), part('wants', 'wants', 9300)]);
  });

  it('moves the money into Savings together with the deposit', async () => {
    await addContribution('u1', 'g1', { ...(input as object), fromKey: 'wants' } as never);
    const data = create.mock.calls[0][0].data;
    expect(data.moves.create).toMatchObject({ fromKey: 'wants', toKey: 'savings', reason: 'goal' });
    expect(data.moves.create.amount).toBe('5000.00');
  });

  it('refuses when that part does not have enough', async () => {
    ledgerWith([part('needs', 'needs', 0), part('savings', 'savings', 34000), part('wants', 'wants', 100)]);
    await expect(addContribution('u1', 'g1', { ...(input as object), fromKey: 'wants' } as never)).rejects.toBeInstanceOf(
      ValidationError,
    );
    expect(create).not.toHaveBeenCalled();
  });

  it('adds no move when it is paid from Savings', async () => {
    await addContribution('u1', 'g1', { ...(input as object), fromKey: 'savings' } as never);
    expect(create.mock.calls[0][0].data.moves).toBeUndefined();
  });

  it('never takes the money for bills', async () => {
    ledgerWith([part('needs', 'needs', 9000), part('savings', 'savings', 0), part('wants', 'wants', 0)]);
    await expect(addContribution('u1', 'g1', { ...(input as object), fromKey: 'needs' } as never)).rejects.toBeInstanceOf(
      ValidationError,
    );
  });

  it('without a part, saves just the deposit as before', async () => {
    vi.mocked(loadLedger).mockClear();
    await addContribution('u1', 'g1', input);
    expect(create).toHaveBeenCalledOnce();
    expect(vi.mocked(loadLedger)).not.toHaveBeenCalled();
  });
});
