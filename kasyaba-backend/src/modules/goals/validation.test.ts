import { describe, expect, it } from 'vitest';
import { createBillTemplateSchema } from '../bills/validation';
import { createGoalSchema, updateGoalSchema } from './validation';

const goal = { name: 'New phone', targetAmount: '20000.00' };

describe('goal category', () => {
  it('is optional, so older app versions keep working', () => {
    expect(createGoalSchema.parse(goal)).not.toHaveProperty('category');
  });

  it('is trimmed, can be cleared, and has a length limit', () => {
    expect(createGoalSchema.parse({ ...goal, category: ' Gadgets ' }).category).toBe('Gadgets');
    expect(updateGoalSchema.parse({ category: null }).category).toBeNull();
    expect(createGoalSchema.safeParse({ ...goal, category: 'x'.repeat(101) }).success).toBe(false);
  });
});

describe('bill recurrence', () => {
  const bill = { name: 'Rent', defaultAmount: '1000.00', startsOn: '2026-11-20' };

  it('accepts every two weeks alongside the existing choices', () => {
    for (const recurrence of ['none', 'weekly', 'biweekly', 'monthly']) {
      expect(createBillTemplateSchema.safeParse({ ...bill, recurrence }).success).toBe(true);
    }
    expect(createBillTemplateSchema.safeParse({ ...bill, recurrence: 'daily' }).success).toBe(false);
  });
});
