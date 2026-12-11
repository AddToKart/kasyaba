import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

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
    },
    expenseCategory: { findFirst: vi.fn() },
  },
}));

import { prisma } from '../../config/database';
import {
  createBillTemplate,
  generateBillInstances,
  listBills,
  updateBillTemplate,
} from './service';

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
