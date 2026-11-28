import { afterEach, describe, expect, it, vi } from 'vitest';
import { ledgerDay, ledgerNow } from './ledger-time';
import { parseTransactionDate } from './transaction-dates';
import { inferTransactionStatus } from './transaction-status';

describe('ledgerNow (Philippine calendar)', () => {
  afterEach(() => vi.useRealTimers());

  // 1:00 AM on Nov 29 in the Philippines.
  const night = new Date('2026-11-28T17:00:00Z');
  const today = parseTransactionDate('2026-11-29');

  it('counts an entry dated today before 8:00 AM', () => {
    expect(today.getTime()).toBeLessThanOrEqual(ledgerNow(night).getTime());
  });

  it('still treats tomorrow as the future', () => {
    const tomorrow = parseTransactionDate('2026-11-30');
    expect(tomorrow.getTime()).toBeGreaterThan(ledgerNow(night).getTime());
  });

  it('is exactly the current time for the rest of the day', () => {
    for (const time of ['2026-11-29T00:00:00Z', '2026-11-29T07:30:00Z', '2026-11-29T15:59:59Z']) {
      expect(ledgerNow(new Date(time)).toISOString()).toBe(new Date(time).toISOString());
    }
  });

  it('saves an expense recorded just after midnight as posted', () => {
    vi.useFakeTimers();
    vi.setSystemTime(night);
    expect(inferTransactionStatus(today, undefined)).toBe('posted');
    expect(inferTransactionStatus(parseTransactionDate('2026-11-30'), undefined)).toBe('planned');
    expect(inferTransactionStatus(today, 'planned')).toBe('planned');
  });
});

describe('ledgerDay (what bill payments and deposits are dated)', () => {
  it('uses the Philippine day just after midnight', () => {
    // 12:01 AM on Nov 29 in the Philippines.
    const day = ledgerDay(new Date('2026-11-28T16:01:37.126Z'), 'Asia/Manila');
    expect(day.toISOString()).toBe('2026-11-29T00:00:00.000Z');
  });

  it('keeps a payment on the 1st in the new month', () => {
    const day = ledgerDay(new Date('2026-11-30T16:30:00Z'), 'Asia/Manila');
    expect(day.toISOString()).toBe('2026-12-01T00:00:00.000Z');
  });

  it('leaves a stored day as it is', () => {
    const stored = new Date('2026-11-29T00:00:00Z');
    expect(ledgerDay(stored, 'Asia/Manila')).toEqual(stored);
  });
});
