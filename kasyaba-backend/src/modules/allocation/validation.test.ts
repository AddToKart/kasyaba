import { describe, it, expect } from 'vitest';
import { savePlanSchema } from './validation';

const part = (key: string, kind: 'needs' | 'savings' | 'wants', percent: number) => ({
  key,
  name: key,
  kind,
  percent,
});

const plan = (buckets: ReturnType<typeof part>[]) => ({
  monthlyIncome: '9000.00',
  payday: 30,
  buckets,
});

describe('savePlanSchema savings rule', () => {
  it('accepts Savings at 0% when something is left after the bills', () => {
    const result = savePlanSchema.safeParse(
      plan([part('needs', 'needs', 60), part('savings', 'savings', 0), part('wants', 'wants', 40)]),
    );
    expect(result.success).toBe(true);
  });

  it('still needs a Savings part', () => {
    const result = savePlanSchema.safeParse(plan([part('needs', 'needs', 60), part('wants', 'wants', 40)]));
    expect(result.success).toBe(false);
  });

  it('accepts Savings at 0% when the bills take the whole pay', () => {
    const result = savePlanSchema.safeParse(
      plan([part('needs', 'needs', 100), part('savings', 'savings', 0), part('wants', 'wants', 0)]),
    );
    expect(result.success).toBe(true);
  });

  it('still needs the parts to add up to 100%', () => {
    const result = savePlanSchema.safeParse(
      plan([part('needs', 'needs', 90), part('savings', 'savings', 0), part('wants', 'wants', 0)]),
    );
    expect(result.success).toBe(false);
  });
});

describe('savePlanSchema with an exact bills percent', () => {
  // ₱12,345.67 of a ₱50,000 pay is 24.69134%.
  const split = (others: number) =>
    plan([part('needs', 'needs', 24.69134), part('savings', 'savings', others), part('wants', 'wants', 0)]);

  it('takes the bills part exact to 6 decimals, with the others typed to 2', () => {
    expect(savePlanSchema.safeParse(split(75.3)).success).toBe(true);
  });

  it('refuses a split that comes to more than 100%', () => {
    expect(savePlanSchema.safeParse(split(75.31)).success).toBe(false);
  });

  it('refuses a split more than 0.01% short of 100%', () => {
    expect(savePlanSchema.safeParse(split(75.29)).success).toBe(false);
  });

  it('keeps the other parts to 2 decimals and the bills part to 6', () => {
    expect(savePlanSchema.safeParse(split(75.301)).success).toBe(false);
    const tooFine = plan([
      part('needs', 'needs', 24.6913401),
      part('savings', 'savings', 75.3),
      part('wants', 'wants', 0),
    ]);
    expect(savePlanSchema.safeParse(tooFine).success).toBe(false);
  });
});
