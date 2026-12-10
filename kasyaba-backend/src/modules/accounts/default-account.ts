import type { Prisma } from '@prisma/client';
import type { prisma } from '../../config/database';

type Db = Prisma.TransactionClient | typeof prisma;

/**
 * Accounts are no longer shown in the app, but every entry still belongs to
 * one. This returns the user's cash account, making it if there is none.
 */
export async function defaultAccountId(db: Db, userId: string): Promise<string> {
  const account = await db.financialAccount.findFirst({
    where: { userId, isArchived: false },
    orderBy: [{ type: 'asc' }, { createdAt: 'asc' }],
    select: { id: true },
  });
  if (account) return account.id;
  const created = await db.financialAccount.create({
    data: { userId, name: 'Cash on hand', type: 'cash', openingBalance: 0 },
    select: { id: true },
  });
  return created.id;
}
