import { beforeEach, describe, expect, it, vi } from 'vitest';

const tx = {
  incomeEntry: { create: vi.fn(), deleteMany: vi.fn() },
};

vi.mock('../../config/database', () => ({
  prisma: {
    incomeEntry: { findUnique: vi.fn(), findMany: vi.fn(), count: vi.fn() },
    financialAccount: { findFirst: vi.fn() },
    $transaction: vi.fn(async (fn: (t: typeof tx) => unknown) => fn(tx)),
  },
}));
vi.mock('../accounts/default-account', () => ({
  defaultAccountId: vi.fn(async () => 'account-1'),
}));
vi.mock('../allocation/service', () => ({ loadLedger: vi.fn(), settleCovers: vi.fn() }));

import { prisma } from '../../config/database';
import { ESTIMATE_SOURCE } from '../../lib/estimate';
import { loadLedger, settleCovers } from '../allocation/service';
import { createIncomeSchema } from './validation';
import { createIncome, listIncome } from './service';

const userId = 'user-1';

function ledger(effectiveFrom = '2026-12-01') {
  return {
    plans: [{ effectiveFrom: new Date(`${effectiveFrom}T00:00:00.000Z`) }],
    ledger: {
      buckets: [
        { key: 'needs', kind: 'needs' },
        { key: 'savings', kind: 'savings' },
        { key: 'wants', kind: 'wants' },
      ],
    },
  } as never;
}

function parse(body: Record<string, unknown>) {
  return createIncomeSchema.parse({
    amount: '1000.00',
    source: 'Salary',
    receivedAt: '2026-12-10',
    ...body,
  });
}

beforeEach(() => {
  vi.clearAllMocks();
  vi.mocked(loadLedger).mockResolvedValue(ledger());
  tx.incomeEntry.create.mockResolvedValue({ id: 'inc-1', userId });
  tx.incomeEntry.deleteMany.mockResolvedValue({ count: 1 });
});

describe('the first real salary replaces the estimate', () => {
  it('drops the estimate when asked, in the same transaction', async () => {
    await createIncome(userId, parse({ bucketKey: 'needs', replacesEstimate: true }));

    expect(tx.incomeEntry.create).toHaveBeenCalledTimes(1);
    expect(tx.incomeEntry.deleteMany).toHaveBeenCalledWith({
      where: { userId, source: ESTIMATE_SOURCE },
    });
  });

  it('leaves the estimate alone when not asked', async () => {
    await createIncome(userId, parse({ bucketKey: 'needs' }));
    expect(tx.incomeEntry.deleteMany).not.toHaveBeenCalled();
  });

  it('keeps the estimate for money that has not arrived yet', async () => {
    await createIncome(
      userId,
      parse({ bucketKey: 'needs', replacesEstimate: true, receivedAt: '2999-01-01' }),
    );
    expect(tx.incomeEntry.deleteMany).not.toHaveBeenCalled();
  });

  it('keeps the estimate when the income is outside the split', async () => {
    // Received before the split began: it is not counted, so it replaces nothing.
    vi.mocked(loadLedger).mockResolvedValue(ledger('2026-12-20'));
    await createIncome(userId, parse({ bucketKey: 'needs', replacesEstimate: true }));
    expect(tx.incomeEntry.deleteMany).not.toHaveBeenCalled();
  });

  it('puts each entry in the part it was given', async () => {
    await createIncome(userId, parse({ bucketKey: 'savings' }));
    const data = (tx.incomeEntry.create.mock.calls[0][0] as any).data;
    expect(data.bucketKey).toBe('savings');
    expect(data.source).toBe('Salary');
  });

  it('an unknown part falls back to Personal spending', async () => {
    await createIncome(userId, parse({ bucketKey: 'nonsense' }));
    const data = (tx.incomeEntry.create.mock.calls[0][0] as any).data;
    expect(data.bucketKey).toBe('wants');
  });

  it('the flag is optional, so older apps keep working', () => {
    expect(parse({}).replacesEstimate).toBeUndefined();
    expect(parse({ replacesEstimate: true }).replacesEstimate).toBe(true);
  });
});

describe('the estimate is not income', () => {
  it('is left out of the income list', async () => {
    vi.mocked(prisma.incomeEntry.findMany).mockResolvedValue([] as never);
    vi.mocked(prisma.incomeEntry.count).mockResolvedValue(0 as never);
    await listIncome(userId, {});
    const where = (vi.mocked(prisma.incomeEntry.findMany).mock.calls[0][0] as any).where;
    expect(where.source).toEqual({ not: ESTIMATE_SOURCE });
  });

  it('a source search cannot bring it back', async () => {
    vi.mocked(prisma.incomeEntry.findMany).mockResolvedValue([] as never);
    vi.mocked(prisma.incomeEntry.count).mockResolvedValue(0 as never);
    await listIncome(userId, { source: 'pay' });
    const where = (vi.mocked(prisma.incomeEntry.findMany).mock.calls[0][0] as any).where;
    expect(where.source.not).toBe(ESTIMATE_SOURCE);
    expect(where.source.contains).toBe('pay');
  });
});

describe('income placed into Savings makes up for what was taken from it', () => {
  it('settles what parts owe Savings, by the amount placed', async () => {
    await createIncome(userId, parse({ amount: '700.00', bucketKey: 'savings' }));

    expect(settleCovers).toHaveBeenCalledTimes(1);
    const call = vi.mocked(settleCovers).mock.calls[0];
    expect(call[1]).toBe(userId);
    expect(call[2]).toBe('savings');
    expect(call[3]).toBeNull();
    expect(call[4].toFixed(2)).toBe('700.00');
  });

  it('does nothing for income placed in another part', async () => {
    await createIncome(userId, parse({ bucketKey: 'needs' }));
    await createIncome(userId, parse({ bucketKey: 'wants' }));
    expect(settleCovers).not.toHaveBeenCalled();
  });

  it('does nothing for income that has not arrived yet', async () => {
    await createIncome(userId, parse({ bucketKey: 'savings', receivedAt: '2999-01-01' }));
    expect(settleCovers).not.toHaveBeenCalled();
  });
});
