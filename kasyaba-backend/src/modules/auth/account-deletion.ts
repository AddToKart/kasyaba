/**
 * Deleting an account has a waiting period. The account is only scheduled at
 * first; signing in again within the period cancels it. After the period the
 * account and its records are removed for good.
 *
 * The account row stays during the wait, so its email cannot be used to create
 * another account.
 */
import { prisma } from '../../config/database';
import { logger } from '../../lib/logger';

export const DELETION_GRACE_DAYS = 30;
const PURGE_BATCH_SIZE = 50;
const DAY_MS = 24 * 60 * 60 * 1000;

export function deletionDateFrom(now: Date): Date {
  return new Date(now.getTime() + DELETION_GRACE_DAYS * DAY_MS);
}

export function isDeletionDue(scheduledAt: Date | null | undefined, now: Date): boolean {
  return scheduledAt != null && scheduledAt.getTime() <= now.getTime();
}

/** For example "December 29, 2026", on the app's own calendar. */
export function formatDeletionDate(
  date: Date,
  timeZone: string = process.env.WORKER_TIMEZONE || 'Asia/Manila',
): string {
  return new Intl.DateTimeFormat('en-US', {
    timeZone,
    month: 'long',
    day: 'numeric',
    year: 'numeric',
  }).format(date);
}

/** Permanently removes an account and everything recorded in it. */
export async function purgeAccount(userId: string): Promise<void> {
  await prisma.$transaction(
    async (tx) => {
      // Delete dependents explicitly in FK-safe order. PostgreSQL enforces
      // RESTRICT on account and category references, so child rows must be
      // removed before their parents. This mirrors prisma/schema.prisma.
      await tx.financialAlert.deleteMany({ where: { userId } });
      await tx.financialSnapshot.deleteMany({ where: { userId } });
      await tx.savingsContribution.deleteMany({ where: { userId } });
      await tx.savingsGoal.deleteMany({ where: { userId } });
      await tx.billInstance.deleteMany({ where: { userId } });
      await tx.billTemplate.deleteMany({ where: { userId } });
      await tx.budget.deleteMany({ where: { userId } });
      await tx.accountTransfer.deleteMany({ where: { userId } });
      await tx.incomeEntry.deleteMany({ where: { userId } });
      await tx.expenseEntry.deleteMany({ where: { userId } });
      await tx.financialAccount.deleteMany({ where: { userId } });
      await tx.expenseCategory.deleteMany({ where: { userId } });
      await tx.authSession.deleteMany({ where: { userId } });
      await tx.user.delete({ where: { id: userId } });
    },
    // Large accounts can hold years of records; the default 5s interactive
    // transaction limit is too tight for the full cascade.
    { timeout: 30000 },
  );
}

/**
 * Removes every account whose waiting period is over. One failure does not
 * stop the others; it is retried on the next run.
 */
export async function purgeDueAccounts(now: Date = new Date()): Promise<number> {
  const due = await prisma.user.findMany({
    where: { deletionScheduledAt: { lte: now } },
    select: { id: true },
    orderBy: { deletionScheduledAt: 'asc' },
    take: PURGE_BATCH_SIZE,
  });

  let purged = 0;
  for (const user of due) {
    try {
      // Checked again, in case they signed in and kept it just now.
      const current = await prisma.user.findUnique({
        where: { id: user.id },
        select: { deletionScheduledAt: true },
      });
      if (!isDeletionDue(current?.deletionScheduledAt, now)) continue;
      await purgeAccount(user.id);
      purged += 1;
    } catch (err) {
      logger.error({ err, userId: user.id }, 'Could not remove a deleted account');
    }
  }
  return purged;
}
