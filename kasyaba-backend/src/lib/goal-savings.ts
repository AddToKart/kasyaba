/**
 * The one savings-goal rule, matching `savePerPayday` in the app:
 *
 *   Save per payday = (Goal − Saved) ÷ Paydays left until the goal date
 *
 * Only Active goals are set aside. "Skip this payday" goals count again from
 * their next payday; paused and "Save when I can" goals never count.
 */
import Decimal from 'decimal.js';
import { paydaysBetween, type PaySettings } from './paydays';

export const GOAL_STATUSES = [
  'active',
  'skip_this_payday',
  'paused',
  'flexible',
  'completed',
  'cancelled',
] as const;

export type GoalStatusValue = (typeof GOAL_STATUSES)[number];

export interface GoalForSavings {
  target: Decimal;
  saved: Decimal;
  targetDate: Date | null;
  status: string;
  skipUntil?: Date | null;
}

const day = (date: Date) =>
  new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate()));

export function remainingFor(goal: GoalForSavings): Decimal {
  return Decimal.max(0, goal.target.minus(goal.saved));
}

/** Paydays after `today`, up to and including the goal date. */
export function paydaysLeftForGoal(goal: GoalForSavings, today: Date, pay: PaySettings): number {
  if (!goal.targetDate) return 0;
  return paydaysBetween(day(today), day(goal.targetDate), pay).length;
}

/**
 * What to put aside on each payday, rounded up to a whole peso so the goal is
 * reached; the last payday then asks only for what is left. When no payday is
 * left before the goal date, the whole remaining amount is due. A funded goal,
 * and a goal with no deadline, needs nothing.
 */
export function savePerPayday(goal: GoalForSavings, today: Date, pay: PaySettings): Decimal {
  const remaining = remainingFor(goal);
  if (remaining.lte(0) || !goal.targetDate || goal.status === 'flexible') return new Decimal(0);
  const left = paydaysLeftForGoal(goal, today, pay);
  const perPayday = left === 0 ? remaining : remaining.div(left);
  return perPayday.toDecimalPlaces(0, Decimal.ROUND_UP);
}

/** Whether the goal is set aside in money after bills, the forecast and Kasya Ba?. */
export function countsInReserve(goal: GoalForSavings, today: Date): boolean {
  if (remainingFor(goal).lte(0) || !goal.targetDate) return false;
  switch (goal.status) {
    case 'active':
      return true;
    case 'skip_this_payday':
      return !goal.skipUntil || day(today).getTime() >= day(goal.skipUntil).getTime();
    default:
      return false;
  }
}
