import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../accounts/default-account', () => ({ defaultAccountId: vi.fn().mockResolvedValue('acc1') }));

vi.mock('../../config/database', () => ({
  prisma: {
    user: { findUnique: vi.fn() },
    billTemplate: {
      findMany: vi.fn(),
      findFirst: vi.fn(),
      create: vi.fn(),
      update: vi.fn(),
    },
    billInstance: {
      createMany: vi.fn(),
      deleteMany: vi.fn(),
      count: vi.fn(),
      findMany: vi.fn(),
      findFirst: vi.fn(),
      findUnique: vi.fn(),
      updateMany: vi.fn(),
    },
    expenseEntry: { create: vi.fn() },
    expenseCategory: { findFirst: vi.fn() },
    allocationPlan: { findFirst: vi.fn() },
    financialAccount: { findFirst: vi.fn() },
    $transaction: vi.fn(),
  },
}));

import { prisma } from '../../config/database';
import {
  createBillTemplate,
  generateBillInstances,
  listBills,
  markBillPaid,
  updateBillTemplate,
} from './service';
import { createBillTemplateSchema, markPaidSchema } from './validation';

const userId = 'user-1';
const templateId = 'template-1';

function makeTemplate(overrides: Record<string, unknown> = {}) {
  return {
    id: templateId,
    userId,
    name: 'Rent',
    defaultAmount: '1000.00',
    categoryId: null,
    recurrence: 'monthly' as const,
    dayOfWeek: null,
    dayOfMonth: null,
    startsOn: new Date('2026-05-06T00:00:00.000Z'),
    endsOn: null,
    reminderLeadDays: 1,
    isActive: true,
    createdAt: new Date('2026-05-01T00:00:00.000Z'),
    updatedAt: new Date('2026-05-01T00:00:00.000Z'),
    ...overrides,
  };
}

function isoDate(date: Date): string {
  return date.toISOString().slice(0, 10);
}

function createdDueDates(): Date[] {
  return vi
    .mocked(prisma.billInstance.createMany)
    .mock.calls.flatMap((call) => (call[0] as any).data.map((row: any) => row.dueDate as Date));
}

function setNow(iso: string) {
  vi.useFakeTimers();
  vi.setSystemTime(new Date(iso));
}

beforeEach(() => {
  vi.clearAllMocks();
  vi.mocked(prisma.user.findUnique).mockResolvedValue({ timezone: 'UTC' } as never);
  vi.mocked(prisma.billTemplate.findMany).mockResolvedValue([] as never);
  vi.mocked(prisma.billInstance.findMany).mockResolvedValue([] as never);
  vi.mocked(prisma.billInstance.createMany).mockImplementation(
    ((args: any) => Promise.resolve({ count: args.data.length })) as never,
  );
});

afterEach(() => {
  vi.useRealTimers();
});

describe('generating bills already made', () => {
  const rent = () => makeTemplate({ dayOfMonth: 6 });
  const row = (day: string) => ({ templateId, dueDate: new Date(`${day}T00:00:00.000Z`) });

  it('reads once and writes nothing when every bill exists', async () => {
    setNow('2026-05-06T08:00:00.000Z');
    vi.mocked(prisma.billTemplate.findMany).mockResolvedValue([rent()] as never);
    vi.mocked(prisma.billInstance.findMany).mockResolvedValue(
      [row('2026-05-06'), row('2026-06-06'), row('2026-07-06')] as never,
    );

    await expect(generateBillInstances(userId)).resolves.toBe(0);
    expect(prisma.billInstance.findMany).toHaveBeenCalledOnce();
    expect(prisma.billInstance.createMany).not.toHaveBeenCalled();
  });

  it('writes only the missing ones, together', async () => {
    setNow('2026-05-06T08:00:00.000Z');
    vi.mocked(prisma.billTemplate.findMany).mockResolvedValue([rent()] as never);
    vi.mocked(prisma.billInstance.findMany).mockResolvedValue([row('2026-05-06')] as never);

    await expect(generateBillInstances(userId)).resolves.toBe(2);
    expect(prisma.billInstance.createMany).toHaveBeenCalledOnce();
    expect(createdDueDates().map(isoDate)).toEqual(['2026-06-06', '2026-07-06']);
  });
});

describe('generateBillInstances', () => {
  it('does not backfill monthly instances when dayOfMonth is null', async () => {
    setNow('2026-11-06T10:00:00.000Z');
    vi.mocked(prisma.billTemplate.findMany).mockResolvedValue([
      makeTemplate({ startsOn: new Date('2026-05-06T00:00:00.000Z') }),
    ] as never);

    const created = await generateBillInstances(userId);

    expect(createdDueDates().map(isoDate)).toEqual([
      '2026-11-06',
      '2026-12-06',
      '2027-01-06',
    ]);
    expect(created).toBe(3);
  });

  it.each([
    ['UTC morning', '2026-11-06T05:00:00.000Z'],
    ['UTC afternoon', '2026-11-06T23:30:00.000Z'],
  ])('generates a bill due today when now is %s', async (_label, now) => {
    setNow(now);
    vi.mocked(prisma.billTemplate.findMany).mockResolvedValue([
      makeTemplate({
        startsOn: new Date('2026-11-06T00:00:00.000Z'),
        dayOfMonth: 6,
      }),
    ] as never);

    await generateBillInstances(userId);

    expect(createdDueDates().map(isoDate)).toEqual([
      '2026-11-06',
      '2026-12-06',
      '2027-01-06',
    ]);
  });

  it('keeps a 31st monthly anchor without permanent drift', async () => {
    setNow('2026-01-31T12:00:00.000Z');
    vi.mocked(prisma.billTemplate.findMany).mockResolvedValue([
      makeTemplate({
        startsOn: new Date('2026-01-31T00:00:00.000Z'),
        dayOfMonth: 31,
      }),
    ] as never);

    await generateBillInstances(userId);

    expect(createdDueDates().map(isoDate)).toEqual([
      '2026-01-31',
      '2026-02-28',
      '2026-03-31',
    ]);
  });

  it('anchors weekly occurrences to the startsOn weekday and skips past weeks', async () => {
    setNow('2026-11-06T10:00:00.000Z'); // Friday
    const startsOn = new Date('2026-10-12T00:00:00.000Z'); // Monday, ~3.5 weeks ago
    expect(startsOn.getUTCDay()).toBe(1);

    vi.mocked(prisma.billTemplate.findMany).mockResolvedValue([
      makeTemplate({
        recurrence: 'weekly',
        startsOn,
        dayOfWeek: null,
      }),
    ] as never);

    await generateBillInstances(userId);

    const dueDates = createdDueDates();
    expect(dueDates.length).toBeGreaterThan(0);
    expect(dueDates.every((date) => date.getUTCDay() === 1)).toBe(true);
    expect(dueDates[0]!.toISOString()).toBe('2026-11-09T00:00:00.000Z');
    expect(dueDates.every((date) => date >= new Date('2026-11-06T00:00:00.000Z'))).toBe(true);
  });

  it('keeps exactly one past occurrence for one-time bills', async () => {
    setNow('2026-11-06T10:00:00.000Z');
    vi.mocked(prisma.billTemplate.findMany).mockResolvedValue([
      makeTemplate({
        recurrence: 'none',
        startsOn: new Date('2026-09-15T00:00:00.000Z'),
      }),
    ] as never);

    const created = await generateBillInstances(userId);

    expect(createdDueDates().map(isoDate)).toEqual(['2026-09-15']);
    expect(created).toBe(1);
  });

  it('stops generating recurring instances after endsOn', async () => {
    setNow('2026-11-06T10:00:00.000Z');
    vi.mocked(prisma.billTemplate.findMany).mockResolvedValue([
      makeTemplate({
        startsOn: new Date('2026-05-06T00:00:00.000Z'),
        endsOn: new Date('2026-12-06T00:00:00.000Z'),
      }),
    ] as never);

    await generateBillInstances(userId);

    expect(createdDueDates().map(isoDate)).toEqual([
      '2026-11-06',
      '2026-12-06',
    ]);
  });
});

describe('createBillTemplate', () => {
  beforeEach(() => {
    setNow('2026-11-06T10:00:00.000Z');
    vi.mocked(prisma.billTemplate.create).mockResolvedValue({ id: templateId } as never);
  });

  it('derives dayOfMonth from startsOn for monthly templates', async () => {
    await createBillTemplate(userId, {
      name: 'Rent',
      defaultAmount: '1000.00',
      recurrence: 'monthly',
      startsOn: '2026-11-30',
      reminderLeadDays: 1,
      isActive: true,
    });

    expect(prisma.billTemplate.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        dayOfMonth: 30,
        dayOfWeek: null,
      }),
    });
  });

  it('derives dayOfWeek from startsOn for weekly templates', async () => {
    await createBillTemplate(userId, {
      name: 'Gym',
      defaultAmount: '500.00',
      recurrence: 'weekly',
      startsOn: '2026-11-09', // Monday
      reminderLeadDays: 1,
      isActive: true,
    });

    expect(prisma.billTemplate.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        dayOfWeek: 1,
        dayOfMonth: null,
      }),
    });
  });

  it('leaves one-time templates unchanged', async () => {
    await createBillTemplate(userId, {
      name: 'Repair',
      defaultAmount: '5000.00',
      recurrence: 'none',
      startsOn: '2026-11-30',
      reminderLeadDays: 1,
      isActive: true,
    });

    expect(prisma.billTemplate.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        dayOfMonth: null,
        dayOfWeek: null,
      }),
    });
  });
});

describe('updateBillTemplate', () => {
  it('deletes future unpaid instances and regenerates the schedule', async () => {
    setNow('2026-11-06T10:00:00.000Z');
    const existing = makeTemplate({ startsOn: new Date('2026-05-06T00:00:00.000Z') });
    const updated = { ...existing, defaultAmount: '1500.00' };

    vi.mocked(prisma.billTemplate.findFirst).mockResolvedValue(existing as never);
    vi.mocked(prisma.billTemplate.update).mockResolvedValue(updated as never);
    vi.mocked(prisma.billTemplate.findMany).mockResolvedValue([updated] as never);
    vi.mocked(prisma.billInstance.deleteMany).mockResolvedValue({ count: 2 } as never);

    await updateBillTemplate(userId, templateId, { defaultAmount: '1500.00' });

    expect(prisma.billInstance.deleteMany).toHaveBeenCalledWith({
      where: {
        userId,
        templateId,
        status: { notIn: ['paid', 'cancelled'] },
        dueDate: { gte: new Date('2026-11-06T00:00:00.000Z') },
      },
    });
    expect(createdDueDates().map(isoDate)).toEqual([
      '2026-11-06',
      '2026-12-06',
      '2027-01-06',
    ]);
  });
});

describe('listBills', () => {
  it('orders due dates descending so upcoming bills stay in the window', async () => {
    vi.mocked(prisma.billInstance.count).mockResolvedValue(0);
    vi.mocked(prisma.billInstance.findMany).mockResolvedValue([] as never);

    const result = await listBills(userId, { page: 1, limit: 10 });

    expect(prisma.billInstance.findMany).toHaveBeenCalledWith(
      expect.objectContaining({ orderBy: { dueDate: 'desc' } }),
    );
    expect(result).toEqual({ rows: [], page: 1, limit: 10, total: 0 });
  });
});

describe('every-2-weeks bills', () => {
  afterEach(() => {
    vi.useRealTimers();
  });

  async function dueDatesFor(startsOn: string, now: string) {
    setNow(now);
    vi.mocked(prisma.billTemplate.findMany).mockResolvedValue([
      makeTemplate({ recurrence: 'biweekly', startsOn: new Date(startsOn) }),
    ] as never);
    await generateBillInstances(userId);
    return createdDueDates().map(isoDate);
  }

  it('stays on the same fortnight counted from an old start date', async () => {
    const dates = await dueDatesFor('2026-10-05T00:00:00.000Z', '2026-11-06T10:00:00.000Z');
    expect(dates).toEqual([
      '2026-11-16',
      '2026-11-30',
      '2026-12-14',
      '2026-12-28',
    ]);
  });

  it('includes a bill due today', async () => {
    const dates = await dueDatesFor('2026-10-23T00:00:00.000Z', '2026-11-06T10:00:00.000Z');
    expect(dates[0]).toBe('2026-11-06');
  });

  it('starts on a future start date without back-filling', async () => {
    const dates = await dueDatesFor('2026-11-20T00:00:00.000Z', '2026-11-06T10:00:00.000Z');
    expect(dates.slice(0, 2)).toEqual(['2026-11-20', '2026-12-04']);
  });
});

describe('bills are reminders', () => {
  it('a reminder is saved without an amount', async () => {
    vi.mocked(prisma.billTemplate.create).mockResolvedValue(makeTemplate() as never);
    const input = createBillTemplateSchema.parse({
      name: 'Electricity',
      recurrence: 'none',
      startsOn: '2026-12-20',
    });
    await createBillTemplate(userId, input);
    const data = (vi.mocked(prisma.billTemplate.create).mock.calls[0][0] as any).data;
    expect(data.defaultAmount).toBe('0.00');
    expect(data.name).toBe('Electricity');
  });

  it('an older app can still send an amount', () => {
    const input = createBillTemplateSchema.parse({
      name: 'Rent',
      defaultAmount: '5000.00',
      recurrence: 'monthly',
      startsOn: '2026-12-20',
    });
    expect(input.defaultAmount).toBe('5000.00');
  });

  it('marking paid with no payment details only changes the status (older app)', async () => {
    vi.mocked(prisma.billInstance.findFirst).mockResolvedValue({
      id: 'bill-1',
      userId,
      status: 'upcoming',
    } as never);
    vi.mocked(prisma.billInstance.updateMany).mockResolvedValue({ count: 1 } as never);
    vi.mocked(prisma.billInstance.findUnique).mockResolvedValue({
      id: 'bill-1',
      status: 'paid',
    } as never);

    const paid = await markBillPaid(userId, 'bill-1');

    expect(paid).toMatchObject({ status: 'paid' });
    expect(prisma.$transaction).not.toHaveBeenCalled();
    expect(prisma.expenseEntry.create).not.toHaveBeenCalled();
  });

  it('a reminder cannot be marked paid twice', async () => {
    vi.mocked(prisma.billInstance.findFirst).mockResolvedValue({
      id: 'bill-1',
      userId,
      status: 'paid',
    } as never);
    await expect(markBillPaid(userId, 'bill-1')).rejects.toThrow('already paid');
    expect(prisma.billInstance.updateMany).not.toHaveBeenCalled();
  });

  it('a cancelled reminder cannot be marked paid', async () => {
    vi.mocked(prisma.billInstance.findFirst).mockResolvedValue({
      id: 'bill-1',
      userId,
      status: 'cancelled',
    } as never);
    await expect(markBillPaid(userId, 'bill-1')).rejects.toThrow('Cancelled');
  });

  it('what was paid and the part are both needed, or neither', () => {
    expect(markPaidSchema.safeParse({}).success).toBe(true);
    expect(markPaidSchema.safeParse({ amount: '1500.00', fromKey: 'savings' }).success).toBe(true);
    expect(markPaidSchema.safeParse({ amount: '1500.00' }).success).toBe(false);
    expect(markPaidSchema.safeParse({ fromKey: 'savings' }).success).toBe(false);
    expect(markPaidSchema.safeParse({ amount: '0', fromKey: 'savings' }).success).toBe(false);
  });
});

describe('mark as paid takes what was paid out of the part chosen', () => {
  const tx = {
    financialAccount: { findFirst: vi.fn() },
    allocationPlan: { findFirst: vi.fn() },
    billInstance: { findFirst: vi.fn(), updateMany: vi.fn(), update: vi.fn() },
    billTemplate: { findFirst: vi.fn() },
    expenseCategory: { findFirst: vi.fn() },
    expenseEntry: { create: vi.fn() },
  };

  beforeEach(() => {
    vi.mocked(prisma.$transaction).mockImplementation((async (fn: any) => fn(tx)) as never);
    tx.allocationPlan.findFirst.mockResolvedValue({
      buckets: [{ key: 'needs' }, { key: 'savings' }, { key: 'wants' }],
    });
    tx.billInstance.findFirst.mockResolvedValue({
      id: 'bill-1',
      userId,
      name: 'Electricity',
      status: 'upcoming',
      templateId: null,
    });
    tx.billInstance.updateMany.mockResolvedValue({ count: 1 });
    tx.expenseCategory.findFirst.mockResolvedValue({ id: 'cat-other' });
    tx.expenseEntry.create.mockResolvedValue({ id: 'exp-1' });
    tx.billInstance.update.mockResolvedValue({ id: 'bill-1', status: 'paid', expenseEntryId: 'exp-1' });
  });

  it.each(['needs', 'savings', 'wants'])('records the payment from %s', async (fromKey) => {
    const result = await markBillPaid(userId, 'bill-1', { amount: '1850.50', fromKey });

    expect(tx.expenseEntry.create.mock.calls[0][0].data).toMatchObject({
      userId,
      bucketKey: fromKey,
      amount: '1850.50',
      categoryId: 'cat-other',
    });
    // The reminder is linked to the expense, so marking it unpaid removes it.
    expect(tx.billInstance.update).toHaveBeenCalledWith({
      where: { id: 'bill-1' },
      data: { expenseEntryId: 'exp-1' },
    });
    expect(result).toMatchObject({ status: 'paid' });
  });

  it('uses the amount typed, not the reminder (it has none)', async () => {
    await markBillPaid(userId, 'bill-1', { amount: '99.99', fromKey: 'wants' });
    expect(tx.expenseEntry.create.mock.calls[0][0].data.amount).toBe('99.99');
  });

  it('refuses a part that is not in the split, and records nothing', async () => {
    await expect(markBillPaid(userId, 'bill-1', { amount: '10.00', fromKey: 'nope' })).rejects.toThrow(
      'not in your split',
    );
    expect(tx.expenseEntry.create).not.toHaveBeenCalled();
    expect(tx.billInstance.updateMany).not.toHaveBeenCalled();
  });

  it('a second tap cannot record a second expense', async () => {
    tx.billInstance.updateMany.mockResolvedValue({ count: 0 });
    await expect(markBillPaid(userId, 'bill-1', { amount: '10.00', fromKey: 'needs' })).rejects.toThrow(
      'already paid',
    );
    expect(tx.expenseEntry.create).not.toHaveBeenCalled();
  });

  it('an already paid reminder records nothing', async () => {
    tx.billInstance.findFirst.mockResolvedValue({ id: 'bill-1', userId, status: 'paid' });
    await expect(markBillPaid(userId, 'bill-1', { amount: '10.00', fromKey: 'needs' })).rejects.toThrow(
      'already paid',
    );
    expect(tx.expenseEntry.create).not.toHaveBeenCalled();
  });
});
