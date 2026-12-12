/**
 * Puts the monthly split from a backup back: the plans, the money moved between
 * parts, and the part of every restored entry.
 *
 * Restore only fills in what is missing here. A split the account already has is
 * kept, so a pay or a payback is never counted twice.
 */
import { Prisma } from '@prisma/client';
import { Bucket, Plan, bucketForCategory, planOn } from '../../lib/allocation';
import { toDecimalOrZero } from '../../lib/decimal';
import { ledgerDay } from '../../lib/ledger-time';
import { savePlanSchema } from './validation';

const PAY_SOURCES = ['Monthly pay', 'Salary', 'Allowance'];
const MOVE_REASONS = ['cover', 'move', 'leftover', 'payback', 'goal'];

const date = (value: unknown): Date | null => {
  if (typeof value !== 'string' && !(value instanceof Date)) return null;
  const parsed = new Date(value);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
};

const text = (value: unknown): value is string =>
  typeof value === 'string' && value.length > 0 && value.length <= 100;

/** A part's key from a backup: absent in older files, which must not clear it. */
export const partKey = (value: unknown): string | null | undefined => {
  if (value === null) return null;
  return typeof value === 'string' && value.length > 0 && value.length <= 40 ? value : undefined;
};

/** Restores the plans, only into an account that has no split of its own. */
async function restorePlans(tx: Prisma.TransactionClient, userId: string, plans: any[]) {
  if ((await tx.allocationPlan.count({ where: { userId } })) > 0) return 0;
  let restored = 0;
  const seen = new Set<number>();
  for (const plan of plans) {
    const effectiveFrom = date(plan?.effectiveFrom);
    const checked = savePlanSchema.safeParse({
      monthlyIncome: String(plan?.monthlyIncome),
      payday: plan?.payday,
      buckets: plan?.buckets,
    });
    if (!effectiveFrom || !checked.success || seen.has(effectiveFrom.getTime())) continue;
    seen.add(effectiveFrom.getTime());
    await tx.allocationPlan.create({
      data: {
        userId,
        effectiveFrom,
        monthlyIncome: checked.data.monthlyIncome,
        payday: checked.data.payday,
        buckets: checked.data.buckets as unknown as Prisma.InputJsonValue,
        // When tracking began decides which goal deposits count.
        createdAt: date(plan.createdAt) ?? effectiveFrom,
      },
    });
    restored++;
  }
  return restored;
}

async function restoreMoves(
  tx: Prisma.TransactionClient,
  userId: string,
  moves: any[],
  expenseIds: string[],
) {
  // A restored expense goes back to what covered it in the backup, unless some
  // of its cover has already been paid back since.
  const current = expenseIds.length
    ? await tx.bucketMove.findMany({
        where: { userId, expenseEntryId: { in: expenseIds } },
        select: { id: true, expenseEntryId: true, settledAt: true },
      })
    : [];
  const paidBack = new Set(current.filter((m) => m.settledAt).map((m) => m.expenseEntryId));
  const stale = current.filter((m) => !paidBack.has(m.expenseEntryId)).map((m) => m.id);
  if (stale.length) await tx.bucketMove.deleteMany({ where: { userId, id: { in: stale } } });

  const usable = moves.filter(
    (m) =>
      text(m?.id) &&
      partKey(m.fromKey) &&
      partKey(m.toKey) &&
      MOVE_REASONS.includes(m.reason) &&
      date(m.movedAt) &&
      toDecimalOrZero(m.amount).gt(0),
  );
  if (!usable.length) return 0;
  const existing = new Map(
    (
      await tx.bucketMove.findMany({
        where: { id: { in: usable.map((m) => m.id) } },
        select: { id: true, userId: true, expenseEntryId: true },
      })
    ).map((m) => [m.id, m]),
  );
  const linkedIds = usable.map((m) => m.expenseEntryId).filter(text);
  const expenses = new Set(
    linkedIds.length
      ? (
          await tx.expenseEntry.findMany({
            where: { userId, id: { in: linkedIds } },
            select: { id: true },
          })
        ).map((e) => e.id)
      : [],
  );

  let restored = 0;
  for (const move of usable) {
    const linked = expenses.has(move.expenseEntryId) ? (move.expenseEntryId as string) : null;
    const here = existing.get(move.id);
    if (here) {
      // Kept on record after its expense was deleted: join them up again.
      if (here.userId === userId && !here.expenseEntryId && linked) {
        await tx.bucketMove.update({ where: { id: move.id }, data: { expenseEntryId: linked } });
      }
      continue;
    }
    if (linked && paidBack.has(linked)) continue;
    await tx.bucketMove.create({
      data: {
        id: move.id,
        userId,
        fromKey: move.fromKey,
        toKey: move.toKey,
        amount: toDecimalOrZero(move.amount).toFixed(2),
        movedAt: date(move.movedAt)!,
        reason: move.reason,
        expenseEntryId: linked,
        payBack: move.payBack !== false,
        settledAt: date(move.settledAt),
        createdAt: date(move.createdAt) ?? date(move.movedAt)!,
      },
    });
    restored++;
  }
  return restored;
}

/**
 * Entries brought back from a backup made before the split carry no part. Those
 * dated since the split began are given one, as new entries are.
 */
async function givePartsToRestored(
  tx: Prisma.TransactionClient,
  userId: string,
  expenseIds: string[],
  incomeIds: string[],
) {
  const rows = await tx.allocationPlan.findMany({ where: { userId }, orderBy: { effectiveFrom: 'asc' } });
  if (!rows.length) return;
  const plans = rows.map<Plan>((row) => ({
    effectiveFrom: row.effectiveFrom,
    monthlyIncome: toDecimalOrZero(row.monthlyIncome),
    payday: row.payday,
    buckets: row.buckets as unknown as Bucket[],
  }));
  const plan = planOn(plans, ledgerDay());
  const start = plans[0].effectiveFrom;
  const needs = plan.buckets.find((b) => b.kind === 'needs')!;
  const other = plan.buckets.find((b) => b.kind === 'wants') ?? plan.buckets.find((b) => b.kind === 'savings')!;

  if (expenseIds.length) {
    const expenses = await tx.expenseEntry.findMany({
      where: { userId, id: { in: expenseIds }, bucketKey: null, spentAt: { gte: start } },
      select: { id: true, categoryId: true, category: { select: { name: true } } },
    });
    const bills = new Set(
      (
        await tx.billInstance.findMany({
          where: { userId, expenseEntryId: { in: expenses.map((e) => e.id) } },
          select: { expenseEntryId: true },
        })
      ).map((b) => b.expenseEntryId),
    );
    for (const expense of expenses) {
      await tx.expenseEntry.update({
        where: { id: expense.id },
        data: {
          bucketKey: bills.has(expense.id)
            ? needs.key
            : bucketForCategory(plan, expense.categoryId, expense.category.name),
        },
      });
    }
  }
  if (incomeIds.length) {
    await tx.incomeEntry.updateMany({
      where: {
        userId,
        id: { in: incomeIds },
        bucketKey: null,
        payPeriod: null,
        receivedAt: { gte: start },
        source: { notIn: PAY_SOURCES },
      },
      data: { bucketKey: other.key },
    });
  }
}

export async function restoreSplit(
  tx: Prisma.TransactionClient,
  userId: string,
  source: Record<string, any>,
  restored: { expenseIds: string[]; unsorted: string[]; unsortedIncomes: string[] },
) {
  const plans = Array.isArray(source.allocationPlans) ? source.allocationPlans : [];
  const restoredPlans = plans.length ? await restorePlans(tx, userId, plans) : 0;
  const restoredMoves = Array.isArray(source.bucketMoves)
    ? await restoreMoves(tx, userId, source.bucketMoves, restored.expenseIds)
    : 0;
  await givePartsToRestored(tx, userId, restored.unsorted, restored.unsortedIncomes);
  return { plans: restoredPlans, moves: restoredMoves };
}
