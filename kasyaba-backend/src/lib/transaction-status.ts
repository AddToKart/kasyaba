import type { TransactionStatus } from '@prisma/client';
import { ledgerNow } from './ledger-time';

export function inferTransactionStatus(
  date: Date,
  status: TransactionStatus | undefined,
): TransactionStatus {
  if (status) return status;
  return date.getTime() > ledgerNow().getTime() ? 'planned' : 'posted';
}
