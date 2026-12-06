/**
 * Payday rules, matching `computeNextPayday` and the payday helpers in the app.
 * Dates here are calendar days held at midnight UTC.
 *
 * Pay is stored per payout, exactly as the user entered it. A monthly total is
 * the pay per payout times the paydays that really fall in that month, so no
 * 26 ÷ 12 or 52 ÷ 12 conversion is ever made.
 */
import Decimal from 'decimal.js';

const DAY_MS = 86_400_000;

export interface PaySettings {
  paydayFrequency?: string | null;
  paydaySchedule?: string | null;
}

/** The schedules a user can pick. Daily (arawan) pay is paid once a week. */
export const PAY_FREQUENCIES = ['daily', 'weekly', 'semi-monthly', 'bi-weekly', 'monthly'] as const;

function day(year: number, monthIndex: number, date: number): Date {
  return new Date(Date.UTC(year, monthIndex, date));
}

function lastDayOfMonth(year: number, monthIndex: number): number {
  return day(year, monthIndex + 1, 0).getUTCDate();
}

function normalized(frequency?: string | null): string {
  return (frequency ?? '').trim().toLowerCase();
}

/** Days between paydays for the schedules counted from a date. */
export function payPeriodDays(frequency?: string | null): number | null {
  switch (normalized(frequency)) {
    case 'daily':
    case 'weekly':
      return 7;
    case 'bi-weekly':
    case 'biweekly':
      return 14;
    default:
      return null;
  }
}

/** First of the given days of the month that falls strictly after `today`. */
function nextOfDays(today: Date, days: number[]): Date {
  const sorted = [...days].sort((a, b) => a - b);
  for (let offset = 0; offset <= 2; offset += 1) {
    const first = day(today.getUTCFullYear(), today.getUTCMonth() + offset, 1);
    const last = lastDayOfMonth(first.getUTCFullYear(), first.getUTCMonth());
    for (const wanted of sorted) {
      // A day past month-end becomes the last day (Feb 28 or 29).
      const candidate = day(first.getUTCFullYear(), first.getUTCMonth(), Math.min(wanted, last));
      if (candidate.getTime() > today.getTime()) return candidate;
    }
  }
  return day(today.getUTCFullYear(), today.getUTCMonth() + 1, sorted[0] ?? 15);
}

/** The next payday strictly after `today`. */
export function nextPayday(today: Date, settings: PaySettings): Date {
  const schedule = (settings.paydaySchedule ?? '15th & 30th').trim();
  const anchorText = /^from (\d{4}-\d{2}-\d{2})$/.exec(schedule)?.[1];
  const anchor = anchorText ? new Date(`${anchorText}T00:00:00Z`) : null;

  const period = payPeriodDays(settings.paydayFrequency);
  if (period != null) {
    if (!anchor) return new Date(today.getTime() + period * DAY_MS);
    const elapsed = Math.round((today.getTime() - anchor.getTime()) / DAY_MS);
    const untilNext = elapsed < 0 ? -elapsed : period - (elapsed % period);
    return new Date(today.getTime() + untilNext * DAY_MS);
  }
  if (anchor) return nextOfDays(today, [anchor.getUTCDate()]);
  // "End of month" schedules pay on the 30th, or the last day of February.
  if (schedule.toLowerCase().includes('end')) return nextOfDays(today, [30]);

  const days = [...new Set(
    (schedule.match(/\d{1,2}/g) ?? [])
      .map(Number)
      .filter((value) => value >= 1 && value <= 31),
  )];
  return nextOfDays(today, days.length > 0 ? days : [15, 30]);
}

/** True when weekly or two-week pay has no known payday to count from. */
function isUndated(settings: PaySettings): boolean {
  return payPeriodDays(settings.paydayFrequency) != null
    && !/^from \d{4}-\d{2}-\d{2}$/.test((settings.paydaySchedule ?? '').trim());
}

/** True when `today` is itself one of the paydays. */
export function isPayday(today: Date, settings: PaySettings): boolean {
  // Without a known payday there is nothing to count periods from.
  if (isUndated(settings)) return false;
  return nextPayday(new Date(today.getTime() - DAY_MS), settings).getTime() === today.getTime();
}

/** Every payday after `from` up to and including `to`. */
export function paydaysBetween(from: Date, to: Date, settings: PaySettings): Date[] {
  const days: Date[] = [];
  const period = payPeriodDays(settings.paydayFrequency);
  let next = nextPayday(from, settings);
  while (next.getTime() <= to.getTime()) {
    days.push(next);
    // Without a known payday, periods are simply counted forward.
    next = isUndated(settings) && period != null
      ? new Date(next.getTime() + period * DAY_MS)
      : nextPayday(next, settings);
  }
  return days;
}

/** The paydays that fall in the month of `date`. */
export function paydaysInMonth(date: Date, settings: PaySettings): Date[] {
  const first = day(date.getUTCFullYear(), date.getUTCMonth(), 1);
  const last = day(date.getUTCFullYear(), date.getUTCMonth() + 1, 0);
  return paydaysBetween(new Date(first.getTime() - DAY_MS), last, settings);
}

/** How many paydays are still to come after `today` in the same month. */
export function paydaysLeftInMonth(today: Date, settings: PaySettings): number {
  const last = day(today.getUTCFullYear(), today.getUTCMonth() + 1, 0);
  return paydaysBetween(today, last, settings).length;
}

/** The latest payday on or before `today`, or null when none is known. */
export function lastPayday(today: Date, settings: PaySettings): Date | null {
  if (isUndated(settings)) return null;
  if (isPayday(today, settings)) return today;
  // Two months back always holds at least one payday.
  const days = paydaysBetween(new Date(today.getTime() - 62 * DAY_MS), today, settings);
  return days.length > 0 ? days[days.length - 1] : null;
}

/** Pay this month = pay per payout × the paydays in the month. */
export function payInMonth(payPerPayout: Decimal, date: Date, settings: PaySettings): Decimal {
  return payPerPayout.times(paydaysInMonth(date, settings).length);
}

/**
 * Paydays in the lowest-paid month: 1 (monthly), 2 (twice a month or every 2
 * weeks) or 4 (weekly or daily).
 */
export function lowestPaydaysInMonth(frequency?: string | null): number {
  switch (normalized(frequency)) {
    case 'monthly':
      return 1;
    case 'daily':
    case 'weekly':
      return 4;
    default:
      return 2;
  }
}
