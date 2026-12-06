/**
 * Average daily everyday spending (revision plan, formula 6):
 *
 *   Avg daily spending = Everyday spending in the last N days ÷ N
 *   N = days since the first record, at least 14, at most 30
 *
 * The average is rounded to a whole peso, like every amount the app shows.
 * The 14-day floor stops one big purchase on a new user's first day from
 * swinging the forecast. Everyday spending leaves out bill payments, planned
 * and cancelled entries; callers pass posted, non-bill expenses only.
 */
import Decimal from 'decimal.js';

const DAY_MS = 86_400_000;
export const MIN_AVERAGE_DAYS = 14;
export const MAX_AVERAGE_DAYS = 30;

export interface DatedSpending {
  date: Date;
  amount: Decimal;
}

export interface DailyAverage {
  /** Average spent per day. */
  daily: Decimal;
  /** N, the number of days the total is divided by. */
  days: number;
  /** Days that actually have records behind them (before the floor). */
  recordedDays: number;
  total: Decimal;
}

const toDay = (date: Date) =>
  new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate()));

export function averageDailySpending(
  expenses: DatedSpending[],
  firstRecordOn: Date | null,
  today: Date,
): DailyAverage {
  const end = toDay(today);
  if (!firstRecordOn) {
    return { daily: new Decimal(0), days: 0, recordedDays: 0, total: new Decimal(0) };
  }
  // Today counts as a day with records.
  const recordedDays = Math.max(
    1,
    Math.round((end.getTime() - toDay(firstRecordOn).getTime()) / DAY_MS) + 1,
  );
  const days = Math.min(MAX_AVERAGE_DAYS, Math.max(MIN_AVERAGE_DAYS, recordedDays));
  const start = new Date(end.getTime() - (days - 1) * DAY_MS);
  const total = expenses
    .filter((e) => {
      const date = toDay(e.date);
      return date.getTime() >= start.getTime() && date.getTime() <= end.getTime();
    })
    .reduce((sum, e) => sum.plus(e.amount), new Decimal(0));
  return { daily: total.div(days).toDecimalPlaces(0), days, recordedDays, total };
}
