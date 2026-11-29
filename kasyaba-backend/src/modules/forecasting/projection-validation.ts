import { z } from 'zod';
import { dateOnlySchema } from '../../lib/date-schemas';
import { parseTransactionDate } from '../../lib/transaction-dates';

const moneyParam = z
  .string()
  .regex(/^\d{1,12}(\.\d{1,2})?$/, 'Invalid amount format')
  .transform(Number)
  .refine((value) => value > 0 && value <= 1_000_000_000, 'Amount is out of range');

const dayParam = dateOnlySchema.transform((value) => parseTransactionDate(value));

export const projectionQuerySchema = z
  .object({
    months: z.coerce.number().int().min(1).max(12).default(12),
    // Wallets the user leaves out of safe-to-spend, separated by commas.
    excludeAccountIds: z
      .string()
      .max(2000)
      .transform((value) => value.split(',').filter(Boolean))
      .optional(),
    // "What if I buy this in installments?"
    installmentMonthly: moneyParam.optional(),
    installmentCount: z.coerce.number().int().min(1).max(60).optional(),
    installmentStart: dayParam.optional(),
    // "What if I pay for it all at once?"
    purchaseAmount: moneyParam.optional(),
    purchaseDate: dayParam.optional(),
  })
  .refine(
    (value) => (value.installmentMonthly == null) === (value.installmentCount == null),
    { path: ['installmentCount'], message: 'Give both the monthly amount and the number of payments' },
  );
