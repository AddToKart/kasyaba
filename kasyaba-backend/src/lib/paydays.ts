/**
 * Payday rules, matching `computeNextPayday` and `paycheckAmount` in the app.
 * Dates here are calendar days held at midnight UTC.
 */
import Decimal from 'decimal.js';

const DAY_MS = 86_400_000;

export interface PaySettings {
  paydayFrequency?: string | null;
  paydaySchedule?: string | null;
}

function day(year: number, monthIndex: number, date: number): Date {
  return new Date(Date.UTC(year, monthIndex, date));
}

function lastDayOfMonth(year: number, monthIndex: number): number {
  return day(year, monthIndex + 1, 0).getUTCDate();
}

/** First of the given days of the month that falls strictly after `today`. */
function nextOfDays(today: Date, days: number[]): Date {
  const sorted = [...days].sort((a, b) => a - b);
  for (let offset = 0; offset <= 2; offset += 1) {
    const first = day(today.getUTCFullYear(), today.getUTCMonth() + offset, 1);
    const last = lastDayOfMonth(first.getUTCFullYear(), first.getUTCMonth());
    for (const wanted of sorted) {
      const candidate = day(first.getUTCFullYear(), first.getUTCMonth(), Math.min(wanted, last));
      if (candidate.getTime() > today.getTime()) return candidate;
    }
  }
  return day(today.getUTCFullYear(), today.getUTCMonth() + 1, sorted[0] ?? 15);
}

export function nextPayday(today: Date, settings: PaySettings): Date {
  const frequency = (settings.paydayFrequency ?? '').trim().toLowerCase();
  const schedule = (settings.paydaySchedule ?? '15th & 30th').trim();
  const anchorText = /^from (\d{4}-\d{2}-\d{2})$/.exec(schedule)?.[1];
  const anchor = anchorText ? new Date(`${anchorText}T00:00:00Z`) : null;

  const period = frequency === 'weekly'
    ? 7
    : frequency === 'bi-weekly' || frequency === 'biweekly' ? 14 : null;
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

/** What one payday brings, from the monthly pay saved in the profile. */
export function paycheckAmount(monthlySalary: Decimal, frequency?: string | null): Decimal {
  switch ((frequency ?? 'semi-monthly').toLowerCase()) {
    case 'monthly':
      return monthlySalary;
    case 'weekly':
      return monthlySalary.times(12).div(52);
    case 'bi-weekly':
    case 'biweekly':
      return monthlySalary.times(12).div(26);
    default:
      return monthlySalary.div(2);
  }
}

/** True when `today` is itself one of the paydays. */
export function isPayday(today: Date, settings: PaySettings): boolean {
  const frequency = (settings.paydayFrequency ?? '').trim().toLowerCase();
  const dated = /^from \d{4}-\d{2}-\d{2}$/.test((settings.paydaySchedule ?? '').trim());
  const periodic = ['weekly', 'bi-weekly', 'biweekly'].includes(frequency);
  // Without a known payday there is nothing to count periods from.
  if (periodic && !dated) return false;
  return nextPayday(new Date(today.getTime() - DAY_MS), settings).getTime() === today.getTime();
}

/** How many paydays are still to come after `today` in the same month. */
export function paydaysLeftInMonth(today: Date, settings: PaySettings): number {
  let count = 0;
  let next = nextPayday(today, settings);
  while (
    next.getUTCFullYear() === today.getUTCFullYear()
    && next.getUTCMonth() === today.getUTCMonth()
  ) {
    count += 1;
    const periodic = ['weekly', 'bi-weekly', 'biweekly']
      .includes((settings.paydayFrequency ?? '').trim().toLowerCase());
    const dated = /^from /.test((settings.paydaySchedule ?? '').trim());
    next = periodic && !dated
      ? new Date(next.getTime() + (settings.paydayFrequency?.toLowerCase() === 'weekly' ? 7 : 14) * DAY_MS)
      : nextPayday(next, settings);
  }
  return count;
}
