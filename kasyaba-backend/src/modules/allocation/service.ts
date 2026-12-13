import Decimal from 'decimal.js';
import { Prisma } from '@prisma/client';
import { prisma } from '../../config/database';
import { ConflictError, NotFoundError, ValidationError } from '../../lib/errors';
import { toDecimalOrZero } from '../../lib/decimal';
import { ledgerDay } from '../../lib/ledger-time';
import { ESTIMATE_SOURCE } from '../../lib/estimate';
import {
  Bucket,
  Ledger,
  Plan,
  bucketForCategory,
  computeLedger,
  payPeriod,
  planOn,
} from '../../lib/allocation';
import { defaultAccountId } from '../accounts/default-account';
import { GOAL_CATEGORY } from '../categories/service';
import { generateBillInstances } from '../bills/service';
import type { BuyGoalInput, ConfirmPayInput, MoveInput, SavePlanInput } from './validation';

type Db = Prisma.TransactionClient | typeof prisma;

const PAY_SOURCE = 'Monthly pay';
// The names pay goes by in entries made before setup, and by this module.
const PAY_SOURCES = [PAY_SOURCE, 'Salary', 'Allowance'];
const money = (value: Decimal) => value.toFixed(2);
const isoDay = (value: Date) => value.toISOString().slice(0, 10);

const ordinal = (n: number) => {
  const teen = n % 100 >= 11 && n % 100 <= 13;
  const suffix = teen ? 'th' : ['th', 'st', 'nd', 'rd'][n % 10] ?? 'th';
  return `${n}${suffix}`;
};

async function loadPlans(db: Db, userId: string) {
  const rows = await db.allocationPlan.findMany({
    where: { userId },
    orderBy: { effectiveFrom: 'asc' },
  });
  return {
    rows,
    plans: rows.map<Plan>((row) => ({
      effectiveFrom: row.effectiveFrom,
      monthlyIncome: toDecimalOrZero(row.monthlyIncome),
      payday: row.payday,
      buckets: row.buckets as unknown as Bucket[],
    })),
  };
}

/** The split's state today, or null before setup. */
export async function loadLedger(db: Db, userId: string, today = ledgerDay()) {
  // All asked for at once: each query is a trip to the database.
  const [{ rows, plans }, incomes, expenses, moves, paidBills] = await Promise.all([
    loadPlans(db, userId),
    db.incomeEntry.findMany({
      where: {
        userId,
        status: 'posted',
        OR: [{ payPeriod: { not: null } }, { bucketKey: { not: null } }],
      },
    }),
    db.expenseEntry.findMany({
      where: { userId, status: 'posted', bucketKey: { not: null } },
      include: { category: { select: { name: true } } },
    }),
    db.bucketMove.findMany({ where: { userId } }),
    // Money put toward a goal stays in Savings (a goal only labels it), so
    // goal deposits are not read here. Only the move from Personal spending
    // into Savings counts, and a bought goal is an expense from Savings.
    // Bills are reminders only: nothing is held back for them. Bills paid
    // before that (with an expense of their own) are still told apart.
    db.billInstance.findMany({
      where: { userId, expenseEntryId: { not: null } },
      select: { expenseEntryId: true },
    }),
  ]);
  if (plans.length === 0) return null;
  const setUpAt = rows.reduce((a, b) => (a.createdAt < b.createdAt ? a : b)).createdAt;
  const billExpenses = new Set(paidBills.map((b) => b.expenseEntryId));

  const ledger = computeLedger({
    today,
    plans,
    trackingStart: ledgerDay(setUpAt),
    incomes: incomes.map((i) => ({
      amount: toDecimalOrZero(i.amount),
      payPeriod: i.payPeriod,
      bucketKey: i.bucketKey,
    })),
    spends: expenses.map((e) => ({
      amount: toDecimalOrZero(e.amount),
      spentAt: ledgerDay(e.spentAt),
      bucketKey: e.bucketKey!,
      categoryId: e.categoryId,
      categoryName: e.category.name,
      isBill: billExpenses.has(e.id),
    })),
    moves: moves.map((m) => ({
      fromKey: m.fromKey,
      toKey: m.toKey,
      amount: toDecimalOrZero(m.amount),
      reason: m.reason,
      payBack: m.payBack,
      settled: m.settledAt != null,
    })),
    unpaidBills: [],
  });

  const payEntry =
    incomes.find((i) => i.payPeriod?.getTime() === ledger.period.start.getTime()) ?? null;
  // The estimate from quick setup, until the first real salary replaces it.
  const estimate = incomes.find((i) => i.source === ESTIMATE_SOURCE) ?? null;
  return { ledger, plans, payEntry, estimate, today };
}

function planView(plan: Plan) {
  return {
    effectiveFrom: isoDay(plan.effectiveFrom),
    monthlyIncome: money(plan.monthlyIncome),
    payday: plan.payday,
    buckets: plan.buckets,
  };
}

/** What is not spent and could be moved to Savings at the next pay. */
function leftover(ledger: Ledger) {
  return ledger.buckets
    .filter((b) => b.kind !== 'savings')
    .reduce((sum, b) => sum.plus(Decimal.max(0, b.left)), new Decimal(0));
}

export async function getSummary(userId: string) {
  await generateBillInstances(userId);
  const state = await loadLedger(prisma, userId);
  if (!state) return { configured: false as const };
  const { ledger, payEntry, estimate, today } = state;

  return {
    configured: true as const,
    today: isoDay(today),
    plan: planView(ledger.plan),
    pending: ledger.pending ? planView(ledger.pending) : null,
    period: { start: isoDay(ledger.period.start), end: isoDay(ledger.period.end), daysLeft: ledger.daysLeft },
    buckets: ledger.buckets.map((b) => ({
      ...b,
      amount: money(b.amount),
      balance: money(b.balance),
      reserved: money(b.reserved),
      left: money(b.left),
      spent: money(b.spent),
    })),
    spendable: money(ledger.spendable),
    spentToday: money(ledger.spentToday),
    perDay: money(ledger.perDay),
    spentThisPeriod: money(ledger.spentThisPeriod),
    pace: money(ledger.pace),
    runsOutOn: ledger.runsOutOn ? isoDay(ledger.runsOutOn) : null,
    spentByCategory: ledger.spentByCategory.map((c) => ({ ...c, total: money(c.total) })),
    pay: payEntry
      ? { id: payEntry.id, amount: money(toDecimalOrZero(payEntry.amount)) }
      : null,
    // Set while the split is still the estimate from quick setup.
    estimate: estimate ? { id: estimate.id, amount: money(toDecimalOrZero(estimate.amount)) } : null,
    // Only asked when the pay is not in yet.
    leftover: money(payEntry ? new Decimal(0) : leftover(ledger)),
    owedToSavings: money(ledger.owedToSavings),
    owedByPart: Object.fromEntries(
      Object.entries(ledger.owedByPart).map(([key, value]) => [key, money(value)]),
    ),
    payBackOn: ledger.payBackOn,
    payBackAmount: money(ledger.payBackAmount),
  };
}

export async function savePlan(userId: string, input: SavePlanInput) {
  const today = ledgerDay();
  const { rows, plans } = await loadPlans(prisma, userId);
  const first = plans.length === 0;
  const setUpAt = first ? null : rows.reduce((a, b) => (a.createdAt < b.createdAt ? a : b)).createdAt;
  // The first split always starts with the period already under way.
  const period = payPeriod(today, input.payday);
  const state = first ? null : await loadLedger(prisma, userId);
  // The estimate from quick setup, if the real salary has not replaced it yet.
  const estimate = state?.estimate ?? null;
  // A salary already received this period is never split again by a new plan:
  // the change waits for the next payday.
  const realPay = state?.payEntry != null && state.payEntry.source !== ESTIMATE_SOURCE;
  // Replacing the estimate starts the plan now; the real salary is split by it.
  const startNow = first || estimate != null || (input.startNow && !realPay);
  const effectiveFrom = startNow ? period.start : period.end;
  const data = {
    monthlyIncome: input.monthlyIncome,
    payday: input.payday,
    buckets: input.buckets as unknown as Prisma.InputJsonValue,
  };

  await prisma.$transaction(async (tx) => {
    // A change that was still waiting is replaced by this one.
    await tx.allocationPlan.deleteMany({
      where: { userId, effectiveFrom: { gt: today } },
    });
    if (startNow) {
      await tx.allocationPlan.deleteMany({ where: { userId, effectiveFrom: { gt: effectiveFrom } } });
    }
    await tx.allocationPlan.upsert({
      where: { userId_effectiveFrom: { userId, effectiveFrom } },
      create: { userId, effectiveFrom, ...data },
      update: data,
    });
    if (setUpAt) {
      // When tracking began must survive plans being replaced.
      await tx.allocationPlan.updateMany({ where: { userId, effectiveFrom }, data: { createdAt: setUpAt } });
    } else {
      await bringInThisPeriod(tx, userId, effectiveFrom, input);
    }
    // The rest of the app reads pay from the profile.
    await tx.user.update({
      where: { id: userId },
      data: {
        salaryAmount: input.monthlyIncome,
        paydayFrequency: 'monthly',
        paydaySchedule: ordinal(input.payday),
        dailyRate: null,
        workdaysPerWeek: null,
      },
    });
    if (first) {
      // Quick setup only estimates. The amount shows on Home as the planned
      // split but is not income until the first real salary replaces it.
      await recordPay(tx, userId, { amount: input.monthlyIncome }, { estimate: true });
    } else if (estimate) {
      // Saving My setup with the actual salary: the estimate becomes that
      // salary, split by the percentages just saved. It is counted once.
      await tx.incomeEntry.update({
        where: { id: estimate.id },
        data: {
          amount: input.monthlyIncome,
          source: PAY_SOURCE,
          receivedAt: today,
          payPeriod: effectiveFrom,
        },
      });
    }
  }, { timeout: 20_000 });
  return getSummary(userId);
}

/**
 * Entries made earlier in the period, before there was a split: they came out of
 * this month's money, so they are given their part.
 */
async function bringInThisPeriod(
  tx: Prisma.TransactionClient,
  userId: string,
  start: Date,
  input: SavePlanInput,
) {
  const plan: Plan = {
    effectiveFrom: start,
    monthlyIncome: new Decimal(input.monthlyIncome),
    payday: input.payday,
    buckets: input.buckets as Bucket[],
  };
  const needs = plan.buckets.find((b) => b.kind === 'needs')!;
  const savings = plan.buckets.find((b) => b.kind === 'savings')!;
  const wants = plan.buckets.find((b) => b.kind === 'wants');

  const expenses = await tx.expenseEntry.findMany({
    where: { userId, bucketKey: null, spentAt: { gte: start } },
    select: { id: true, categoryId: true, category: { select: { name: true } } },
  });
  const bills = await tx.billInstance.findMany({
    where: { userId, expenseEntryId: { in: expenses.map((e) => e.id) } },
    select: { expenseEntryId: true },
  });
  const isBill = new Set(bills.map((b) => b.expenseEntryId));
  for (const expense of expenses) {
    const bucketKey = isBill.has(expense.id)
      ? needs.key
      : bucketForCategory(plan, expense.categoryId, expense.category.name);
    await tx.expenseEntry.update({ where: { id: expense.id }, data: { bucketKey } });
  }

  // Other money received. Pay itself is taken in when it is confirmed.
  await tx.incomeEntry.updateMany({
    where: {
      userId,
      bucketKey: null,
      payPeriod: null,
      receivedAt: { gte: start },
      source: { notIn: PAY_SOURCES },
    },
    data: { bucketKey: (wants ?? savings).key },
  });

  // Money put toward goals this period, but not what was typed in as saved
  // before the goal was made.
  const row = await tx.allocationPlan.findFirst({
    where: { userId, effectiveFrom: start },
    select: { createdAt: true },
  });
  await tx.savingsContribution.updateMany({
    where: {
      userId,
      contributedAt: { gte: start },
      OR: [{ notes: null }, { notes: { not: 'Initial savings deposit' } }],
    },
    data: { createdAt: row!.createdAt },
  });
}

/**
 * Records the monthly pay for the current period, or changes its amount. Used
 * when setup finishes and when a salary is added in Activity.
 */
async function recordPay(
  tx: Prisma.TransactionClient,
  userId: string,
  input: ConfirmPayInput,
  options: { estimate?: boolean } = {},
) {
  const state = await loadLedger(tx, userId);
  if (!state) throw new ValidationError('Finish your setup first.');
  const { ledger, payEntry, estimate, today } = state;

  if (!options.estimate && estimate) {
    // An older app confirming its pay: the estimate becomes that pay, counted
    // once, in the period under way.
    await tx.incomeEntry.update({
      where: { id: estimate.id },
      data: { amount: input.amount, source: PAY_SOURCE, receivedAt: today, payPeriod: ledger.period.start },
    });
    return;
  }
  if (payEntry) {
    await tx.incomeEntry.update({ where: { id: payEntry.id }, data: { amount: input.amount } });
    return;
  }

  const savings = ledger.buckets.find((b) => b.kind === 'savings')!.key;
  if (input.leftoverTo) {
    const target = ledger.buckets.find((b) => b.key === input.leftoverTo);
    if (!target) throw new ValidationError('That part is not in your split.');
    for (const bucket of ledger.buckets) {
      // What is already in Savings stays saved.
      if (bucket.key === savings || bucket.key === target.key || bucket.left.lte(0)) continue;
      await tx.bucketMove.create({
        data: {
          userId,
          fromKey: bucket.key,
          toKey: target.key,
          amount: money(bucket.left),
          movedAt: today,
          reason: 'leftover',
          settledAt: new Date(),
        },
      });
    }
  }

  // Pay already written down this period, before there was a split, is
  // this month's pay. Making a second entry would count it twice.
  const written = options.estimate ? null : await tx.incomeEntry.findFirst({
    where: {
      userId,
      status: 'posted',
      bucketKey: null,
      payPeriod: null,
      source: { in: PAY_SOURCES },
      receivedAt: { gte: ledger.period.start, lt: ledger.period.end },
    },
    orderBy: { receivedAt: 'desc' },
    select: { id: true },
  });
  if (written) {
    await tx.incomeEntry.update({
      where: { id: written.id },
      data: { amount: input.amount, payPeriod: ledger.period.start },
    });
  } else {
    await tx.incomeEntry.create({
      data: {
        userId,
        accountId: await defaultAccountId(tx, userId),
        amount: input.amount,
        source: options.estimate ? ESTIMATE_SOURCE : PAY_SOURCE,
        receivedAt: today,
        payPeriod: ledger.period.start,
      },
    });
  }

  const covers = await tx.bucketMove.findMany({
    where: { userId, reason: 'cover', fromKey: savings, settledAt: null },
  });
  // Asked on the payday card, the answer covers everything. From anywhere
  // else, each follows its own "pay it back" switch.
  const returning = covers.filter((c) => input.payBack ?? c.payBack);
  if (returning.length > 0) {
    // Paid back into Savings out of the part that ran short.
    const owed = new Map<string, Decimal>();
    for (const cover of returning) {
      owed.set(cover.toKey, (owed.get(cover.toKey) ?? new Decimal(0)).plus(toDecimalOrZero(cover.amount)));
    }
    for (const [fromKey, amount] of owed) {
      await tx.bucketMove.create({
        data: {
          userId,
          fromKey,
          toKey: savings,
          amount: money(amount),
          movedAt: today,
          reason: 'payback',
          settledAt: new Date(),
        },
      });
    }
  }
  await tx.bucketMove.updateMany({
    where: { id: { in: covers.map((c) => c.id) } },
    data: { settledAt: new Date() },
  });
}

/** Records the monthly pay for the current period, or changes its amount. */
export async function confirmPay(userId: string, input: ConfirmPayInput) {
  await prisma.$transaction((tx) => recordPay(tx, userId, input), {
    isolationLevel: Prisma.TransactionIsolationLevel.Serializable,
  });
  return getSummary(userId);
}

/**
 * "I bought it": the goal is marked done and what it really cost is spent from
 * Savings, where the money was all along. It is filed under Goal, not Shopping.
 */
export async function buyGoal(userId: string, goalId: string, input: BuyGoalInput) {
  await prisma.$transaction(
    async (tx) => {
      const goal = await tx.savingsGoal.findFirst({ where: { id: goalId, userId } });
      if (!goal) throw new NotFoundError('Goal not found');
      if (goal.status === 'completed') throw new ConflictError('That goal is already bought.');

      await tx.savingsGoal.update({ where: { id: goal.id }, data: { status: 'completed', skipUntil: null } });
      const state = await loadLedger(tx, userId);
      if (!state) throw new ValidationError('Finish your setup first.');
      const savings = state.ledger.buckets.find((b) => b.kind === 'savings')!;
      if (savings.left.lt(input.amount)) throw new ValidationError(`${savings.name} does not have that much.`);

      const category =
        (await tx.expenseCategory.findFirst({ where: { userId: null, name: GOAL_CATEGORY } })) ??
        (await tx.expenseCategory.create({ data: { name: GOAL_CATEGORY, iconKey: 'flag' } }));
      await tx.expenseEntry.create({
        data: {
          userId,
          accountId: await defaultAccountId(tx, userId),
          categoryId: category.id,
          amount: input.amount,
          description: goal.name,
          spentAt: state.today,
          bucketKey: savings.key,
        },
      });
    },
    { isolationLevel: Prisma.TransactionIsolationLevel.Serializable },
  );
  return getSummary(userId);
}

export async function move(userId: string, input: MoveInput) {
  await prisma.$transaction(
    async (tx) => {
      const state = await loadLedger(tx, userId);
      if (!state) throw new ValidationError('Finish your setup first.');
      const from = state.ledger.buckets.find((b) => b.key === input.fromKey);
      const to = state.ledger.buckets.find((b) => b.key === input.toKey);
      if (!from || !to) throw new ValidationError('That part is not in your split.');
      if (from.left.lt(input.amount)) throw new ValidationError(`${from.name} does not have that much.`);
      // Money going back to Savings pays off what was taken for that part, so
      // payday does not ask for it a second time.
      if (to.kind === 'savings') await settleCovers(tx, userId, to.key, from.key, new Decimal(input.amount));
      await tx.bucketMove.create({
        data: {
          userId,
          fromKey: from.key,
          toKey: to.key,
          amount: input.amount,
          movedAt: state.today,
          reason: from.kind === 'savings' ? 'cover' : 'move',
        },
      });
      if (from.kind === 'savings') await trimGoalsToSavings(tx, userId);
    },
    { isolationLevel: Prisma.TransactionIsolationLevel.Serializable },
  );
  return getSummary(userId);
}

/** What a goal's money taken back out of Savings is saved as. */
export const GOAL_TAKEN_OUT_NOTE = 'Taken out of Savings';

/**
 * Money put toward goals lives in Savings. When something takes money out of
 * Savings and it falls below what the goals hold, the difference comes off the
 * goals, the one saved into most recently first, so a goal never claims money
 * that is no longer there. Call after the withdrawal, in the same transaction.
 */
export async function trimGoalsToSavings(tx: Prisma.TransactionClient, userId: string) {
  const state = await loadLedger(tx, userId);
  if (!state) return;
  const savings = state.ledger.buckets.find((b) => b.kind === 'savings');
  if (!savings) return;
  const goals = await tx.savingsGoal.findMany({
    where: { userId, status: { notIn: ['completed', 'cancelled'] } },
    select: { id: true, contributions: { select: { amount: true, createdAt: true } } },
  });
  const held = goals.map((goal) => ({
    id: goal.id,
    amount: goal.contributions.reduce((sum, c) => sum.plus(toDecimalOrZero(c.amount)), new Decimal(0)),
    last: goal.contributions.reduce((at, c) => Math.max(at, c.createdAt.getTime()), 0),
  }));
  const total = held.reduce((sum, g) => sum.plus(g.amount), new Decimal(0));
  let excess = total.minus(Decimal.max(savings.left, 0));
  if (excess.lte(0)) return;
  for (const goal of held.sort((a, b) => b.last - a.last)) {
    if (excess.lte(0)) break;
    const take = Decimal.min(goal.amount, excess);
    if (take.lte(0)) continue;
    await tx.savingsContribution.create({
      data: {
        goalId: goal.id,
        userId,
        amount: money(take.neg()),
        contributedAt: state.today,
        notes: GOAL_TAKEN_OUT_NOTE,
      },
    });
    excess = excess.minus(take);
  }
}

/** Marks up to `amount` of what `toKey` still owes `savingsKey` as given back. */
async function settleCovers(
  tx: Prisma.TransactionClient,
  userId: string,
  savingsKey: string,
  toKey: string,
  amount: Decimal,
) {
  const covers = await tx.bucketMove.findMany({
    where: { userId, reason: 'cover', fromKey: savingsKey, toKey, settledAt: null },
    orderBy: { createdAt: 'asc' },
  });
  let remaining = amount;
  for (const cover of covers) {
    if (remaining.lte(0)) break;
    const owed = toDecimalOrZero(cover.amount);
    if (owed.lte(remaining)) {
      await tx.bucketMove.update({ where: { id: cover.id }, data: { settledAt: new Date() } });
      remaining = remaining.minus(owed);
      continue;
    }
    // Part of it: split the record in two, so the balances stay as they were.
    await tx.bucketMove.update({ where: { id: cover.id }, data: { amount: money(owed.minus(remaining)) } });
    await tx.bucketMove.create({
      data: {
        userId,
        fromKey: cover.fromKey,
        toKey: cover.toKey,
        amount: money(remaining),
        movedAt: cover.movedAt,
        reason: 'cover',
        expenseEntryId: cover.expenseEntryId,
        settledAt: new Date(),
        // Same moment as the record it was cut from: Activity reads them as one.
        createdAt: cover.createdAt,
      },
    });
    remaining = new Decimal(0);
  }
}

export async function setPayBack(userId: string, enabled: boolean) {
  await prisma.bucketMove.updateMany({
    where: { userId, reason: 'cover', settledAt: null },
    data: { payBack: enabled },
  });
  return getSummary(userId);
}

/**
 * The part a new expense comes out of: the one asked for when the split has it,
 * otherwise the category's. Null before setup, and for money spent before the
 * first split began.
 */
export async function bucketKeyFor(
  db: Db,
  userId: string,
  categoryId: string,
  asked?: string,
  spentAt?: Date,
) {
  const { plans } = await loadPlans(db, userId);
  if (plans.length === 0) return null;
  if (spentAt && ledgerDay(spentAt) < plans[0].effectiveFrom) return null;
  if (asked && planOn(plans, ledgerDay()).buckets.some((b) => b.key === asked)) return asked;
  const category = await db.expenseCategory.findUnique({
    where: { id: categoryId },
    select: { name: true },
  });
  return bucketForCategory(planOn(plans, ledgerDay()), categoryId, category?.name ?? '');
}

/**
 * When an expense is more than its part has left, moves the difference from the
 * part the user chose. Call after the expense is saved, in the same transaction.
 */
export async function coverShortfall(
  tx: Prisma.TransactionClient,
  userId: string,
  expense: { id: string; bucketKey: string | null; spentAt: Date; amount: Prisma.Decimal | number | string },
  coverFrom: string,
) {
  if (!expense.bucketKey || expense.bucketKey === coverFrom) return;
  const state = await loadLedger(tx, userId);
  if (!state) return;
  const parts = state.ledger.buckets;
  // A part since removed from the split counts in Extras.
  const target =
    parts.find((b) => b.key === expense.bucketKey) ??
    parts.find((b) => b.kind === 'wants') ??
    parts.find((b) => b.kind === 'savings')!;
  const source = parts.find((b) => b.key === coverFrom);
  if (!source) throw new ValidationError('That part is not in your split.');
  if (target.key === source.key) return;
  // `left` already includes this expense, so a negative value is the shortfall.
  // Only this expense's share of it is covered here.
  const short = Decimal.min(target.left.neg(), toDecimalOrZero(expense.amount));
  if (short.lte(0)) return;
  if (source.left.lt(short)) throw new ValidationError(`${source.name} does not have enough.`);
  await tx.bucketMove.create({
    data: {
      userId,
      fromKey: source.key,
      toKey: target.key,
      amount: money(short),
      movedAt: ledgerDay(expense.spentAt),
      reason: 'cover',
      expenseEntryId: expense.id,
    },
  });
}
