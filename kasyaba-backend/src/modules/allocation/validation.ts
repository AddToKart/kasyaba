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
    // The part for bills is worked out from the bill list, so it may be exact to
    // 6 decimals; the others are typed in and keep to 2.
    .refine((v) => Math.abs(v * 1e6 - Math.round(v * 1e6)) < 1e-3, 'Use at most 6 decimals'),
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
    for (const b of value.buckets) {
      if (b.kind !== 'needs' && Math.abs(b.percent * 100 - Math.round(b.percent * 100)) > 1e-6) {
        fail('Use at most 2 decimals.');
      }
    }
    // In millionths of a percent. The part for bills is not a round figure, so
    // the others cannot always add up to exactly 100: anything left under 0.01%
    // goes to Savings, as rounding always has. Never over 100.
    const total = value.buckets.reduce((sum, b) => sum + Math.round(b.percent * 1e6), 0);
    if (total > 100_000_000 || total <= 100_000_000 - 10_000) fail('The parts must add up to 100%.');
    for (const kind of ['needs', 'savings'] as const) {
      if (value.buckets.filter((b) => b.kind === kind).length !== 1) {
        fail(kind === 'needs' ? 'Keep one part for your bills.' : 'Savings is required.');
      }
    }
    if (value.buckets.filter((b) => b.kind === 'wants').length > 1) fail('Only one Extras part.');
    // Savings may be 0%: money can still be put in it later, from Personal
    // spending, and goals are saved for from there.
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
