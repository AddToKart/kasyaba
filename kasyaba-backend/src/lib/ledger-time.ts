import { getZonedParts } from './zoned-dates';

/** Where the app's users are, and the calendar their entry dates follow. */
const APP_TIME_ZONE = process.env.WORKER_TIMEZONE || 'Asia/Manila';

/**
 * "Now" for deciding which ledger entries have happened.
 *
 * An entry dated by day alone is stored at midnight UTC, which is 8:00 AM in the
 * Philippines. Comparing with the plain current time would treat today's entries
 * as future ones until then. This returns the current time, moved forward only
 * when needed so that the whole of today's local date has started.
 */
/**
 * The calendar day a moment falls on, in the form entry dates are stored in
 * (midnight UTC). A value that is already a stored day is left as it is.
 */
export function ledgerDay(moment: Date = new Date(), timeZone: string = APP_TIME_ZONE): Date {
  if (moment.getTime() % 86_400_000 === 0) return moment;
  const local = getZonedParts(moment, timeZone);
  return new Date(Date.UTC(local.year, local.month - 1, local.day));
}

export function ledgerNow(now: Date = new Date(), timeZone: string = APP_TIME_ZONE): Date {
  const local = getZonedParts(now, timeZone);
  const todayStored = Date.UTC(local.year, local.month - 1, local.day);
  return todayStored > now.getTime() ? new Date(todayStored) : now;
}
