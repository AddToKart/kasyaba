import { z } from 'zod';
import { BUCKET_KINDS } from '../../lib/allocation';

const amount = z
  .string()
  .regex(/^\d{1,12}(\.\d{1,2})?$/, 'Invalid amount format')
  .refine((value) => Number(value) > 0, 'Amount must be greater than zero');

const key = z.string().min(1).max(40);

const bucket = z.object({
  key,
  name: z.string().trim().min(1, 'Name each part').max(40),
  kind: z.enum(BUCKET_KINDS),
  percent: z
    .number()
    .min(0)
    .max(100)
    .refine((v) => Math.abs(v * 100 - Math.round(v * 100)) < 1e-6, 'Use at most 2 decimals'),
  categoryIds: z.array(z.string().uuid()).max(100).default([]),
  note: z.string().trim().max(40).optional(),
});

export const savePlanSchema = z
  .object({
    monthlyIncome: amount,
    payday: z.number().int().min(1).max(31),
    buckets: z.array(bucket).min(2).max(12),
    // False: the new split waits for the next payday.
    startNow: z.boolean().default(true),
  })
  .superRefine((value, ctx) => {
    const fail = (message: string) =>
      ctx.addIssue({ code: z.ZodIssueCode.custom, path: ['buckets'], message });
    const total = value.buckets.reduce((sum, b) => sum + Math.round(b.percent * 100), 0);
    if (total !== 10_000) fail('The parts must add up to 100%.');
    for (const kind of ['needs', 'savings'] as const) {
      if (value.buckets.filter((b) => b.kind === kind).length !== 1) {
        fail(kind === 'needs' ? 'Keep one part for your bills.' : 'Savings is required.');
      }
    }
    if (value.buckets.filter((b) => b.kind === 'wants').length > 1) fail('Only one Extras part.');
    // Savings may be 0% only when the bills take the whole pay: nothing is left
    // to put anywhere, but the account can still be set up.
    const billsTakeAll = value.buckets.some((b) => b.kind === 'needs' && Math.round(b.percent * 100) === 10_000);
    if (!billsTakeAll && value.buckets.some((b) => b.kind === 'savings' && b.percent <= 0)) {
      fail('Set a percent for Savings.');
    }
    if (new Set(value.buckets.map((b) => b.key)).size !== value.buckets.length) {
      fail('Each part needs its own key.');
    }
  });

export const confirmPaySchema = z.object({
  amount,
  // Give back what was taken from Savings, out of this pay. Absent: each
  // follows its own switch.
  payBack: z.boolean().optional(),
  // The part to gather what was not spent last period into. Left alone when
  // absent.
  leftoverTo: key.optional(),
});

export const moveSchema = z
  .object({ fromKey: key, toKey: key, amount })
  .refine((v) => v.fromKey !== v.toKey, { path: ['toKey'], message: 'Choose two different parts' });

export const payBackSchema = z.object({ enabled: z.boolean() });

// What the goal really cost.
export const buyGoalSchema = z.object({ amount });

export type SavePlanInput = z.infer<typeof savePlanSchema>;
export type ConfirmPayInput = z.infer<typeof confirmPaySchema>;
export type MoveInput = z.infer<typeof moveSchema>;
export type BuyGoalInput = z.infer<typeof buyGoalSchema>;
