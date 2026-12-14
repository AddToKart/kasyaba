import { z } from 'zod';
import { dateOnlySchema, isOrderedRange } from '../../lib/date-schemas';

const amountSchema = z
  .string()
  .regex(/^\d{1,12}(\.\d{1,2})?$/, 'Invalid amount format')
  .refine((value) => Number(value) > 0, 'Amount must be greater than zero');

const recurrenceSchema = z
  .preprocess((val) => (val === 'once' ? 'none' : val), z.enum(['none', 'weekly', 'biweekly', 'monthly']))
  .default('monthly');

export const createBillTemplateSchema = z
  .object({
    name: z.string().min(1, 'Bill name is required').max(200),
    // A reminder has no amount: bills only remind. Older apps still send one.
    defaultAmount: amountSchema.optional(),
    categoryId: z.string().uuid().optional(),
    recurrence: recurrenceSchema,
    dayOfWeek: z.number().int().min(0).max(6).optional(),
    dayOfMonth: z.number().int().min(1).max(31).optional(),
    startsOn: dateOnlySchema,
    endsOn: dateOnlySchema.optional(),
    reminderLeadDays: z.number().int().min(0).max(30).default(1),
    isActive: z.boolean().default(true),
    // The part of the split that pays it; Needs when left out.
    bucketKey: z.string().min(1).max(40).optional(),
  })
  .refine((value) => isOrderedRange(value.startsOn, value.endsOn), {
    path: ['endsOn'],
    message: 'The end date must be on or after the start date',
  });

export const updateBillTemplateSchema = z
  .object({
    name: z.string().min(1).max(200).optional(),
    defaultAmount: amountSchema.optional(),
    categoryId: z.string().uuid().nullable().optional(),
    recurrence: z
      .preprocess((val) => (val === 'once' ? 'none' : val), z.enum(['none', 'weekly', 'biweekly', 'monthly']))
      .optional(),
    dayOfWeek: z.number().int().min(0).max(6).nullable().optional(),
    dayOfMonth: z.number().int().min(1).max(31).nullable().optional(),
    startsOn: dateOnlySchema.optional(),
    endsOn: dateOnlySchema.nullable().optional(),
    reminderLeadDays: z.number().int().min(0).max(30).optional(),
    isActive: z.boolean().optional(),
  })
  .refine(
    (value) =>
      value.startsOn === undefined ||
      value.endsOn === undefined ||
      isOrderedRange(value.startsOn, value.endsOn),
    {
      path: ['endsOn'],
      message: 'The end date must be on or after the start date',
    },
  );

export const billQuerySchema = z
  .object({
    status: z.enum(['upcoming', 'paid', 'overdue', 'cancelled']).optional(),
    from: dateOnlySchema.optional(),
    to: dateOnlySchema.optional(),
    page: z.coerce.number().int().min(1).default(1),
    limit: z.coerce.number().int().min(1).max(500).default(200),
  })
  .refine((value) => !value.from || !value.to || value.to >= value.from, {
    path: ['to'],
    message: 'The end date must be on or after the start date',
  });

export const markPaidSchema = z
  .object({
    accountId: z.string().uuid('Account ID must be a valid UUID').optional(),
    // What was paid and the part it came out of. Both or neither: an older app
    // sends neither and only the status changes.
    amount: amountSchema.optional(),
    fromKey: z.string().min(1).max(40).optional(),
    // Kept so older apps' requests still validate. It changes nothing.
    recordExpense: z.boolean().default(true),
  })
  .refine((value) => (value.amount === undefined) === (value.fromKey === undefined), {
    path: ['fromKey'],
    message: 'Say how much was paid and which part it came from',
  });

export type CreateBillTemplateInput = z.infer<typeof createBillTemplateSchema>;
export type UpdateBillTemplateInput = z.infer<typeof updateBillTemplateSchema>;
