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
