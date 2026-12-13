import Decimal from 'decimal.js';
import { Prisma } from '@prisma/client';
import { prisma } from '../../config/database';
import { percentRoundedDown, toDecimalOrZero } from '../../lib/decimal';
import { ConflictError, NotFoundError, ValidationError } from '../../lib/errors';
import { ledgerDay } from '../../lib/ledger-time';
import { lastPayday, nextPayday, paydaysLeftInMonth, type PaySettings } from '../../lib/paydays';
import { loadLedger } from '../allocation/service';
import { countsInReserve, paydaysLeftForGoal, savePerPayday } from '../../lib/goal-savings';
import type { CreateGoalInput, UpdateGoalInput, CreateContributionInput } from './validation';

interface GoalWithContributions {
  id: string;
  name: string;
  targetAmount: Decimal | string | number;
  targetDate: Date | null;
  category: string | null;
  status: string;
  skipUntil: Date | null;
  createdAt: Date;
  updatedAt: Date;
  contributions: { amount: Decimal | string | number; contributedAt: Date }[];
}

async function payContext(userId: string) {
  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: { timezone: true, paydayFrequency: true, paydaySchedule: true },
  });
  const pay = { paydayFrequency: user?.paydayFrequency, paydaySchedule: user?.paydaySchedule };
  return { pay, today: ledgerDay(new Date(), user?.timezone || undefined) };
}

/**
 * A goal with its one savings rule: save per payday = remaining ÷ paydays left
 * until the goal date. Only Active goals are set aside from money after bills.
 */
function describeGoal(goal: GoalWithContributions, today: Date, pay: PaySettings) {
  const currentAmount = goal.contributions.reduce(
    (sum, c) => sum.plus(toDecimalOrZero(c.amount)),
    new Decimal(0),
  );
  const targetAmount = toDecimalOrZero(goal.targetAmount);
  const forSavings = {
    target: targetAmount,
    saved: currentAmount,
    targetDate: goal.targetDate,
    status: goal.status,
    skipUntil: goal.skipUntil,
  };
  const perPayday = savePerPayday(forSavings, today, pay);
  const since = lastPayday(today, pay);
  const savedSinceLastPayday = since == null
    ? new Decimal(0)
    : goal.contributions
        .filter((c) => c.contributedAt.getTime() >= since.getTime())
        .reduce((sum, c) => sum.plus(toDecimalOrZero(c.amount)), new Decimal(0));
  const daysRemaining = goal.targetDate
    ? Math.max(0, Math.round((goal.targetDate.getTime() - today.getTime()) / 86_400_000))
    : null;

  return {
    id: goal.id,
    name: goal.name,
    targetAmount: targetAmount.toNumber(),
    currentAmount: currentAmount.toNumber(),
    targetDate: goal.targetDate ? goal.targetDate.toISOString().split('T')[0] : null,
    category: goal.category,
    status: goal.status,
    skipUntil: goal.skipUntil ? goal.skipUntil.toISOString().split('T')[0] : null,
    createdAt: goal.createdAt.toISOString(),
    updatedAt: goal.updatedAt.toISOString(),
    savePerPayday: perPayday.toNumber(),
    paydaysLeft: paydaysLeftForGoal(forSavings, today, pay),
    savedSinceLastPayday: savedSinceLastPayday.toNumber(),
    countsInReserve: countsInReserve(forSavings, today),
    // Kept for app versions before the revision: the same rule over this month.
    monthlySavingsRequired: perPayday.times(paydaysLeftInMonth(today, pay)).toNumber(),
    daysRemaining,
  };
}

/** A skipped payday has passed, so the goal is active again. */
async function reactivateSkippedGoals(userId: string, today: Date) {
  await prisma.savingsGoal.updateMany({
    where: { userId, status: 'skip_this_payday', skipUntil: { lte: today } },
    data: { status: 'active', skipUntil: null },
  });
}

export async function listGoals(userId: string) {
  const { pay, today } = await payContext(userId);
  await reactivateSkippedGoals(userId, today);
  const goals = await prisma.savingsGoal.findMany({
    where: { userId },
    include: {
      contributions: {
        where: { userId },
        select: { amount: true, contributedAt: true },
      },
    },
    orderBy: { createdAt: 'desc' },
  });
  return goals.map((goal) => describeGoal(goal, today, pay));
}

export async function getGoal(userId: string, id: string) {
  const goal = await prisma.savingsGoal.findFirst({
    where: { id, userId },
    include: {
      contributions: {
        where: { userId },
        orderBy: { contributedAt: 'desc' },
        include: { account: { select: { id: true, name: true } } },
      },
    },
  });
  if (!goal) throw new NotFoundError('Savings goal not found');
  return goal;
}

export async function createGoal(userId: string, input: CreateGoalInput) {
  // "Save when I can" goals have no deadline; a goal with a deadline is active.
  const flexible = input.status === 'flexible' || !input.targetDate;
  return prisma.savingsGoal.create({
    data: {
      userId,
      name: input.name,
      targetAmount: input.targetAmount,
      targetDate: flexible ? null : new Date(input.targetDate!),
      category: input.category ?? null,
      status: flexible ? 'flexible' : 'active',
    },
  });
}

export async function updateGoal(userId: string, id: string, input: UpdateGoalInput) {
  const existing = await getGoal(userId, id);
  const data: Prisma.SavingsGoalUpdateInput = {};
  if (input.name !== undefined) data.name = input.name;
  if (input.targetAmount !== undefined) data.targetAmount = input.targetAmount;
  if (input.category !== undefined) data.category = input.category;
  if (input.targetDate !== undefined) {
    data.targetDate = input.targetDate ? new Date(input.targetDate) : null;
  }
  const targetDate = input.targetDate !== undefined
    ? (input.targetDate ? new Date(input.targetDate) : null)
    : existing.targetDate;

  if (input.status !== undefined) {
    if (input.status !== 'completed') await assertNotBought(userId, existing.status);
    data.status = input.status;
    data.skipUntil = null;
    if (input.status === 'skip_this_payday') {
      // Not counted until the next payday, then active again.
      const { pay, today } = await payContext(userId);
      data.skipUntil = nextPayday(today, pay);
    }
    if (input.status === 'flexible') data.targetDate = null;
  }
  const status = input.status ?? existing.status;
  if (status !== 'flexible' && status !== 'completed' && status !== 'cancelled' && !targetDate) {
    throw new ValidationError('A goal with a deadline needs a target date.');
  }
  return prisma.savingsGoal.update({ where: { id }, data });
}

export async function deleteGoal(userId: string, id: string) {
  await getGoal(userId, id);
  // The money stays in Savings. A deposit paid from Personal spending moved it
  // there already; deleting the deposit would take that move with it and send
  // the money back, so the moves are kept as plain moves first.
  return prisma.$transaction(async (tx) => {
    await tx.bucketMove.updateMany({
      where: { userId, contribution: { goalId: id } },
      data: { contributionId: null },
    });
    await tx.savingsContribution.deleteMany({ where: { goalId: id, userId } });
    return tx.savingsGoal.delete({ where: { id } });
  });
}

/** With a monthly split, a bought goal takes no more money and stays bought. */
async function assertNotBought(userId: string, status: string) {
  if (status !== 'completed') return;
  if ((await prisma.allocationPlan.count({ where: { userId } })) > 0) {
    throw new ConflictError('That goal is already bought.');
  }
}

export async function addContribution(userId: string, goalId: string, input: CreateContributionInput) {
  const goal = await getGoal(userId, goalId);

  // Idempotent replay: an offline-queued contribution that was already stored
  // returns the original row instead of double-counting the amount.
  if (input.clientMutationId) {
    const existing = await prisma.savingsContribution.findUnique({
      where: { clientMutationId: input.clientMutationId },
    });
    if (existing) return existing;
  }
  await assertNotBought(userId, goal.status);

  if (input.accountId) {
    const account = await prisma.financialAccount.findFirst({
      where: { id: input.accountId, userId, isArchived: false },
      select: { id: true },
    });
    if (!account) throw new NotFoundError('Account not found');
  }

  const contributedAt = ledgerDay(input.contributedAt ? new Date(input.contributedAt) : new Date());
  const data = {
    goalId,
    userId,
    accountId: input.accountId || null,
    amount: input.amount,
    // Older app versions send the exact moment; only the day is kept.
    contributedAt,
    notes: input.notes,
    clientMutationId: input.clientMutationId ?? null,
  };

  try {
    if (!input.fromKey) return await prisma.savingsContribution.create({ data });

    // Paid from another part: that money goes into Savings and into the goal
    // in one step, so a failure leaves neither half behind.
    return await prisma.$transaction(
      async (tx) => {
        const state = await loadLedger(tx, userId);
        if (!state) throw new ValidationError('Finish your setup first.');
        const parts = state.ledger.buckets;
        const from = parts.find((b) => b.key === input.fromKey);
        const savings = parts.find((b) => b.kind === 'savings');
        if (!from || !savings) throw new ValidationError('That part is not in your split.');
        if (from.kind === 'needs') throw new ValidationError('Money for bills cannot go into a goal.');
        if (from.kind === 'savings') return tx.savingsContribution.create({ data });
        if (from.left.lt(input.amount)) throw new ValidationError(`${from.name} does not have enough.`);
        return tx.savingsContribution.create({
          data: {
            ...data,
            moves: {
              create: {
                userId,
                fromKey: from.key,
                toKey: savings.key,
                amount: input.amount,
                movedAt: contributedAt,
                reason: 'goal',
              },
            },
          },
        });
      },
      { isolationLevel: Prisma.TransactionIsolationLevel.Serializable },
    );
  } catch (err) {
    // Two concurrent retries of the same queued contribution can race between
    // the lookup and the insert; the unique index guarantees one winner.
    if (
      err instanceof Prisma.PrismaClientKnownRequestError &&
      err.code === 'P2002' &&
      input.clientMutationId
    ) {
      const existing = await prisma.savingsContribution.findUnique({
        where: { clientMutationId: input.clientMutationId },
      });
      if (existing) return existing;
    }
    throw err;
  }
}

export async function deleteContribution(userId: string, goalId: string, contributionId: string) {
  await getGoal(userId, goalId);
  const contrib = await prisma.savingsContribution.findFirst({
    where: { id: contributionId, goalId, userId },
  });
  if (!contrib) throw new NotFoundError('Contribution not found');
  await prisma.savingsContribution.delete({ where: { id: contributionId } });
}

export async function getProgress(userId: string, goalId: string) {
  const goal = await getGoal(userId, goalId);
  const { pay, today } = await payContext(userId);
  const described = describeGoal(goal, today, pay);
  const targetAmount = toDecimalOrZero(goal.targetAmount);
  const totalContributed = new Decimal(described.currentAmount);
  const percentageComplete = percentRoundedDown(totalContributed, targetAmount);

  return {
    goalId: goal.id,
    name: goal.name,
    targetAmount: targetAmount.toFixed(2),
    totalContributed: totalContributed.toFixed(2),
    percentageComplete,
    remaining: Decimal.max(0, targetAmount.minus(totalContributed)).toFixed(2),
    contributionCount: goal.contributions.length,
    savePerPayday: described.savePerPayday,
    paydaysLeft: described.paydaysLeft,
    monthlySavingsRequired: described.monthlySavingsRequired,
    status: goal.status,
  };
}
