/** Gathers one user's records for [computeProjection]. */
import Decimal from 'decimal.js';
import { prisma } from '../../config/database';
import { NotFoundError } from '../../lib/errors';
import { ledgerDay, ledgerNow } from '../../lib/ledger-time';
import { isPayday } from '../../lib/paydays';
import { averageDailySpending, MAX_AVERAGE_DAYS } from '../../lib/everyday-spending';
import {
  computeProjection,
  type BillRecord,
  type Projection,
  PAY_SOURCE_PATTERN,
} from './projection';
import { firstRecordOn } from './service';

const DAY_MS = 86_400_000;
const LOAN_PATTERN = /amorti[sz]ation|\bloan|mortgage|installment|hulugan/i;

export interface ProjectionOptions {
  months: number;
  excludeAccountIds?: string[];
  installmentMonthly?: number;
  installmentCount?: number;
  installmentStart?: Date;
  purchaseAmount?: number;
  purchaseDate?: Date;
}

const toDecimal = (value: unknown) => new Decimal(value == null ? 0 : String(value));

export async function getProjection(
  userId: string,
  options: ProjectionOptions,
): Promise<Projection> {
  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: {
      timezone: true,
      salaryAmount: true,
      paydayFrequency: true,
      paydaySchedule: true,
    },
  });
  if (!user) throw new NotFoundError('User not found');

  const now = ledgerNow();
  const today = ledgerDay(new Date(), user.timezone || undefined);
  const monthStart = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth(), 1));
  const historyStart = new Date(today.getTime() - MAX_AVERAGE_DAYS * DAY_MS);
  const excluded = new Set(options.excludeAccountIds ?? []);

  const [accounts, categories, templates, instances, linkedBills, goals] = await Promise.all([
    prisma.financialAccount.findMany({
      where: { userId },
      select: { id: true, openingBalance: true },
    }),
    prisma.expenseCategory.findMany({
      where: { OR: [{ userId }, { userId: null }] },
      select: { id: true, name: true },
    }),
    prisma.billTemplate.findMany({ where: { userId, isActive: true } }),
    prisma.billInstance.findMany({
      where: {
        userId,
        OR: [{ status: { in: ['upcoming', 'overdue'] } }, { dueDate: { gte: monthStart } }],
      },
    }),
    // Every payment of a bill, so it is counted as a bill and never again as
    // everyday spending.
    prisma.billInstance.findMany({
      where: { userId, expenseEntryId: { not: null } },
      select: { expenseEntryId: true, templateId: true, name: true },
    }),
    prisma.savingsGoal.findMany({
      where: { userId, status: { in: ['active', 'skip_this_payday'] } },
      include: { contributions: { select: { amount: true, contributedAt: true } } },
    }),
  ]);

  const accountIds = accounts.map((a) => a.id).filter((id) => !excluded.has(id));
  const posted = { userId, status: 'posted' as const };
  const [income, expense, saved, outgoing, incoming] = await Promise.all([
    prisma.incomeEntry.groupBy({
      by: ['accountId'],
      where: { ...posted, accountId: { in: accountIds }, receivedAt: { lte: now } },
      _sum: { amount: true },
    }),
    prisma.expenseEntry.groupBy({
      by: ['accountId'],
      where: { ...posted, accountId: { in: accountIds }, spentAt: { lte: now } },
      _sum: { amount: true },
    }),
    prisma.savingsContribution.groupBy({
      by: ['accountId'],
      where: { userId, accountId: { in: accountIds }, contributedAt: { lte: now } },
      _sum: { amount: true },
    }),
    prisma.accountTransfer.groupBy({
      by: ['fromAccountId'],
      where: { ...posted, fromAccountId: { in: accountIds }, transferredAt: { lte: now } },
      _sum: { amount: true },
    }),
    prisma.accountTransfer.groupBy({
      by: ['toAccountId'],
      where: { ...posted, toAccountId: { in: accountIds }, transferredAt: { lte: now } },
      _sum: { amount: true },
    }),
  ]);

  const total = (rows: { _sum: { amount: unknown } }[]) =>
    rows.reduce((sum, row) => sum.plus(toDecimal(row._sum.amount)), new Decimal(0));
  const startingBalance = accounts
    .filter((a) => !excluded.has(a.id))
    .reduce((sum, a) => sum.plus(toDecimal(a.openingBalance)), new Decimal(0))
    .plus(total(income))
    .minus(total(expense))
    .minus(total(saved))
    .minus(total(outgoing))
    .plus(total(incoming));

  const categoryNames = new Map(categories.map((c) => [c.id, c.name]));
  const loanTemplates = new Set(
    templates
      .filter((t) =>
        LOAN_PATTERN.test(`${categoryNames.get(t.categoryId ?? '') ?? ''} ${t.name}`),
      )
      .map((t) => t.id),
  );
  const isLoan = (templateId: string | null, name: string) =>
    (templateId != null && loanTemplates.has(templateId)) || LOAN_PATTERN.test(name);

  const billExpenseIds = linkedBills.map((b) => b.expenseEntryId!);
  const loanExpenseIds = new Set(
    linkedBills
      .filter((b) => isLoan(b.templateId, b.name))
      .map((b) => b.expenseEntryId!),
  );

  const [
    planned,
    plannedSpending,
    monthIncome,
    monthExpenses,
    recentExpenses,
    firstRecord,
    incomeToday,
  ] = await Promise.all([
    prisma.incomeEntry.findMany({
      where: { userId, status: 'planned' },
      select: { accountId: true, amount: true, receivedAt: true, source: true },
    }),
    prisma.expenseEntry.findMany({
      where: { userId, status: 'planned' },
      select: { accountId: true, amount: true, spentAt: true },
    }),
    prisma.incomeEntry.findMany({
      where: { ...posted, receivedAt: { gte: monthStart, lte: now } },
      select: { amount: true, source: true },
    }),
    prisma.expenseEntry.findMany({
      where: { ...posted, spentAt: { gte: monthStart, lte: now } },
      select: { id: true, amount: true },
    }),
    prisma.expenseEntry.findMany({
      where: { ...posted, spentAt: { gte: historyStart, lte: now }, id: { notIn: billExpenseIds } },
      select: { amount: true, spentAt: true },
    }),
    firstRecordOn(userId, now),
    prisma.incomeEntry.aggregate({
      where: { ...posted, receivedAt: { gte: today, lt: new Date(today.getTime() + DAY_MS) } },
      _sum: { amount: true },
    }),
  ]);

  const billIds = new Set(billExpenseIds);
  let billsPaid = new Decimal(0);
  let loansPaid = new Decimal(0);
  let everydaySpent = new Decimal(0);
  for (const entry of monthExpenses) {
    const amount = toDecimal(entry.amount);
    if (loanExpenseIds.has(entry.id)) loansPaid = loansPaid.plus(amount);
    else if (billIds.has(entry.id)) billsPaid = billsPaid.plus(amount);
    else everydaySpent = everydaySpent.plus(amount);
  }

  const pay = {
    paydayFrequency: user.paydayFrequency,
    paydaySchedule: user.paydaySchedule,
  };

  return computeProjection({
    today,
    months: options.months,
    startingBalance,
    payPerPayout: toDecimal(user.salaryAmount),
    pay,
    paidToday: isPayday(today, pay) && toDecimal(incomeToday._sum.amount).gt(0),
    everyday: averageDailySpending(
      recentExpenses.map((e) => ({ date: e.spentAt, amount: toDecimal(e.amount) })),
      firstRecord,
      today,
    ),
    // A planned entry whose date has passed is still waiting, so it counts today.
    plannedIncome: planned
      .filter((e) => !excluded.has(e.accountId))
      .map((e) => ({
        date: e.receivedAt < today ? today : e.receivedAt,
        amount: toDecimal(e.amount),
        label: e.source,
      })),
    plannedExpenses: plannedSpending
      .filter((e) => !excluded.has(e.accountId))
      .map((e) => ({ date: e.spentAt < today ? today : e.spentAt, amount: toDecimal(e.amount) })),
    recurring: templates.map((t) => ({
      id: t.id,
      name: t.name,
      amount: toDecimal(t.defaultAmount),
      recurrence: t.recurrence,
      startsOn: t.startsOn,
      endsOn: t.endsOn,
      dayOfMonth: t.dayOfMonth,
      dayOfWeek: t.dayOfWeek,
      isLoan: loanTemplates.has(t.id),
    })),
    billRecords: instances.map(
      (i): BillRecord => ({
        templateId: i.templateId,
        name: i.name,
        amount: toDecimal(i.amount),
        dueDate: i.dueDate,
        status: i.status,
        isLoan: isLoan(i.templateId, i.name),
      }),
    ),
    goals: goals.map((g) => {
      const sum = (rows: { amount: unknown }[]) =>
        rows.reduce((s, r) => s.plus(toDecimal(r.amount)), new Decimal(0));
      return {
        target: toDecimal(g.targetAmount),
        saved: sum(g.contributions.filter((c) => c.contributedAt <= now)),
        savedThisMonth: sum(
          g.contributions.filter((c) => c.contributedAt >= monthStart && c.contributedAt <= now),
        ),
        targetDate: g.targetDate,
        status: g.status,
        skipUntil: g.skipUntil,
      };
    }),
    thisMonth: {
      incomeReceived: monthIncome.reduce(
        (sum, e) => sum.plus(toDecimal(e.amount)),
        new Decimal(0),
      ),
      payReceived: monthIncome
        .filter((e) => PAY_SOURCE_PATTERN.test(e.source))
        .reduce((sum, e) => sum.plus(toDecimal(e.amount)), new Decimal(0)),
      everydaySpent,
      billsPaid,
      loansPaid,
    },
    installment:
      options.installmentMonthly && options.installmentCount
        ? {
            monthly: new Decimal(options.installmentMonthly),
            count: options.installmentCount,
            firstPaymentOn: options.installmentStart ?? today,
          }
        : null,
    purchase: options.purchaseAmount
      ? { date: options.purchaseDate ?? today, amount: new Decimal(options.purchaseAmount) }
      : null,
  });
}
