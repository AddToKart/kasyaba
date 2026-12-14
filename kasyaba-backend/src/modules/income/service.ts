import { prisma } from '../../config/database';
import { ledgerDay } from '../../lib/ledger-time';
import { ESTIMATE_SOURCE } from '../../lib/estimate';
import { ConflictError, NotFoundError } from '../../lib/errors';
import { Prisma } from '@prisma/client';
import Decimal from 'decimal.js';
import { parseDateOnlyEnd, parseDateOnlyStart, parseTransactionDate } from '../../lib/transaction-dates';
import { inferTransactionStatus } from '../../lib/transaction-status';
import { defaultAccountId } from '../accounts/default-account';
import { loadLedger, settleCovers } from '../allocation/service';
import type { CreateIncomeInput, UpdateIncomeInput } from './validation';

function incomeSelect() {
  return {
    id: true,
    userId: true,
    accountId: true,
    amount: true,
    source: true,
    receivedAt: true,
    status: true,
    notes: true,
    payPeriod: true,
    bucketKey: true,
    clientMutationId: true,
    createdAt: true,
    updatedAt: true,
  };
}

async function assertAccountOwned(userId: string, accountId: string, activeOnly = false) {
  const account = await prisma.financialAccount.findFirst({
    where: { id: accountId, userId, ...(activeOnly ? { isArchived: false } : {}) },
    select: { id: true },
  });
  if (!account) throw new NotFoundError('Account not found');
}

export async function listIncome(userId: string, query: Record<string, any>) {
  // The estimate from quick setup is not income.
  const where: any = { userId, source: { not: ESTIMATE_SOURCE } };

  if (query.from || query.to) {
    where.receivedAt = {};
    if (query.from) where.receivedAt.gte = parseDateOnlyStart(query.from);
    if (query.to) where.receivedAt.lte = parseDateOnlyEnd(query.to);
  }
  if (query.source) where.source = { contains: query.source, mode: 'insensitive', not: ESTIMATE_SOURCE };
  if (query.accountId) where.accountId = query.accountId;

  const page = query.page || 1;
  const limit = query.limit || 20;
  const skip = (page - 1) * limit;

  const [data, total] = await Promise.all([
    prisma.incomeEntry.findMany({
      where,
      select: incomeSelect(),
      orderBy: { receivedAt: 'desc' },
      skip,
      take: limit,
    }),
    prisma.incomeEntry.count({ where }),
  ]);

  return { data, meta: { page, limit, total } };
}

export async function getIncome(userId: string, id: string) {
  const entry = await prisma.incomeEntry.findFirst({
    where: { id, userId },
    select: incomeSelect(),
  });
  if (!entry) throw new NotFoundError('Income entry not found');
  return entry;
}

export async function createIncome(userId: string, input: CreateIncomeInput) {
  if (input.clientMutationId) {
    const existing = await prisma.incomeEntry.findUnique({
      where: { clientMutationId: input.clientMutationId },
      select: incomeSelect(),
    });
    if (existing) {
      if (existing.userId !== userId) throw new ConflictError('Client mutation ID already used');
      return existing;
    }
  }

  if (input.accountId) await assertAccountOwned(userId, input.accountId, true);
  const receivedAt = parseTransactionDate(input.receivedAt);
  const accountId = input.accountId ?? (await defaultAccountId(prisma, userId));
  let bucketKey: string | null = null;
  const split = await loadLedger(prisma, userId);
  // Money received before the split began is not part of it.
  if (split && ledgerDay(receivedAt) >= split.plans[0].effectiveFrom) {
    const { buckets } = split.ledger;
    bucketKey =
      buckets.find((b) => b.key === input.bucketKey)?.key ??
      (buckets.find((b) => b.kind === 'wants') ?? buckets.find((b) => b.kind === 'savings'))!.key;
  }

  const status = inferTransactionStatus(receivedAt, input.status);
  try {
    return await prisma.$transaction(async (tx) => {
      const created = await tx.incomeEntry.create({
        data: {
          userId,
          accountId,
          bucketKey,
          amount: input.amount,
          source: input.source,
          receivedAt,
          status,
          notes: input.notes,
          clientMutationId: input.clientMutationId,
        },
        select: incomeSelect(),
      });
      // The first real salary replaces the estimate from quick setup, so the
      // same money is never counted twice. Only money that has arrived does.
      if (input.replacesEstimate && status === 'posted' && bucketKey) {
        await tx.incomeEntry.deleteMany({ where: { userId, source: ESTIMATE_SOURCE } });
      }
      // Income placed straight into Savings makes up for what was taken from
      // it, so the "you used your savings" warning goes away by itself.
      if (status === 'posted' && bucketKey && split) {
        const target = split.ledger.buckets.find((b) => b.key === bucketKey);
        if (target?.kind === 'savings') await settleCovers(tx, userId, bucketKey, null, new Decimal(input.amount));
      }
      return created;
    });
  } catch (error) {
    if (
      input.clientMutationId &&
      error instanceof Prisma.PrismaClientKnownRequestError &&
      error.code === 'P2002'
    ) {
      const existing = await prisma.incomeEntry.findUnique({
        where: { clientMutationId: input.clientMutationId },
        select: incomeSelect(),
      });
      if (existing?.userId === userId) return existing;
      throw new ConflictError('Client mutation ID already used');
    }
    throw error;
  }
}

export async function updateIncome(userId: string, id: string, input: UpdateIncomeInput) {
  await getIncome(userId, id);
  if (input.accountId) await assertAccountOwned(userId, input.accountId, true);
  const data: any = { ...input };
  if (input.receivedAt) {
    data.receivedAt = parseTransactionDate(input.receivedAt);
    if (!input.status) data.status = inferTransactionStatus(data.receivedAt, undefined);
    // Moved to before the split began, money other than pay is not part of it.
    const row = await prisma.incomeEntry.findUnique({ where: { id }, select: { bucketKey: true } });
    const split = row?.bucketKey ? await loadLedger(prisma, userId) : null;
    if (split && ledgerDay(data.receivedAt) < split.plans[0].effectiveFrom) data.bucketKey = null;
  }
  return prisma.incomeEntry.update({
    where: { id },
    data,
    select: incomeSelect(),
  });
}

export async function deleteIncome(userId: string, id: string) {
  await getIncome(userId, id);
  await prisma.incomeEntry.delete({ where: { id } });
}
