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

import Decimal from 'decimal.js';
import { confirmPay, settleCovers } from './service';

const cover = {
  id: 'm1',
  fromKey: 'savings',
  toKey: 'wants',
  amount: '700.00',
  reason: 'cover',
  payBack: true,
  settledAt: null,
  movedAt: new Date('2026-12-20T00:00:00Z'),
  createdAt: new Date('2026-12-20T00:00:00Z'),
};

describe('Adding the pay never moves money back by itself', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'] });
    vi.setSystemTime(db.now);
    db.tx.incomeEntry.create.mockReset();
    db.tx.bucketMove.create.mockReset();
    db.tx.bucketMove.updateMany.mockReset();
    db.tx.allocationPlan.findMany.mockResolvedValue([db.plan]);
    db.tx.incomeEntry.findMany.mockResolvedValue([]);
    db.tx.bucketMove.findMany.mockResolvedValue([cover]);
  });
  afterEach(() => vi.useRealTimers());

  it('leaves what was taken from Savings alone, so the warning stays', async () => {
    await confirmPay('u1', { amount: '50000.00' } as never);
    expect(db.tx.incomeEntry.create).toHaveBeenCalledTimes(1);
    expect(db.tx.bucketMove.create).not.toHaveBeenCalled();
    expect(db.tx.bucketMove.updateMany).not.toHaveBeenCalled();
  });

  it('an older payday card that answers yes still gives it back', async () => {
    await confirmPay('u1', { amount: '50000.00', payBack: true } as never);
    expect(db.tx.bucketMove.create).toHaveBeenCalledTimes(1);
    expect(db.tx.bucketMove.create.mock.calls[0][0].data).toMatchObject({
      fromKey: 'wants',
      toKey: 'savings',
      amount: '700.00',
      reason: 'payback',
    });
  });
});

describe('Income placed into Savings makes up for what was taken', () => {
  const owed = (id: string, toKey: string, amount: string, at: string) => ({
    ...cover,
    id,
    toKey,
    amount,
    createdAt: new Date(at),
  });

  function fakeTx(rows: ReturnType<typeof owed>[]) {
    return {
      bucketMove: {
        findMany: vi.fn().mockResolvedValue(rows),
        update: vi.fn(),
        create: vi.fn(),
      },
    };
  }

  it('settles what any part owes, oldest first, and splits the last one', async () => {
    const rows = [
      owed('a', 'wants', '300.00', '2026-12-10T00:00:00Z'),
      owed('b', 'needs', '500.00', '2026-12-12T00:00:00Z'),
    ];
    const t = fakeTx(rows);
    await settleCovers(t as never, 'u1', 'savings', null, new Decimal('600'));

    // Any part: the lookup does not filter by where the money went.
    expect(t.bucketMove.findMany.mock.calls[0][0].where).toEqual({
      userId: 'u1',
      reason: 'cover',
      fromKey: 'savings',
      settledAt: null,
    });
    // 300 settles the first in full; 300 of the 500 is settled, 200 stays owed.
    const updates = t.bucketMove.update.mock.calls.map((c) => c[0]);
    expect(updates[0].where).toEqual({ id: 'a' });
    expect(updates[0].data.settledAt).toBeInstanceOf(Date);
    expect(updates[1]).toEqual({ where: { id: 'b' }, data: { amount: '200.00' } });
    expect(t.bucketMove.create.mock.calls[0][0].data).toMatchObject({
      toKey: 'needs',
      amount: '300.00',
      reason: 'cover',
    });
    expect(t.bucketMove.create.mock.calls[0][0].data.settledAt).toBeInstanceOf(Date);
  });

  it('more than is owed settles everything and nothing else', async () => {
    const t = fakeTx([owed('a', 'wants', '300.00', '2026-12-10T00:00:00Z')]);
    await settleCovers(t as never, 'u1', 'savings', null, new Decimal('1000'));
    expect(t.bucketMove.update).toHaveBeenCalledTimes(1);
    expect(t.bucketMove.create).not.toHaveBeenCalled();
  });
});
