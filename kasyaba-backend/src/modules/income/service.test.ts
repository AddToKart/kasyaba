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
vi.mock('../allocation/service', () => ({ loadLedger: vi.fn() }));

import { prisma } from '../../config/database';
import { ESTIMATE_SOURCE } from '../../lib/estimate';
import { loadLedger } from '../allocation/service';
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
