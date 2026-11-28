import Decimal from 'decimal.js';
import { prisma } from '../../config/database';
import { toDecimalOrZero } from '../../lib/decimal';
import { getZonedParts, startOfZonedMonth } from '../../lib/zoned-dates';
import { computeSnapshot, evaluateFinancialRecoveryAnalysis } from './service';
import { ledgerNow } from '../../lib/ledger-time';

/**
 * Spending patterns worked out with fixed rules from the user's own records.
 * No machine learning or external AI is involved, and each insight appears only
 * when there is enough data to support it.
 */

export interface InsightExpense {
  amount: Decimal | string | number;
  date: Date;
  category: string;
  /** True when the expense is the payment of a bill. */
  isBill: boolean;
}

export interface InsightInput {
  now: Date;
  timeZone: string;
  /** Posted expenses from the start of three months ago until now. */
  expenses: InsightExpense[];
  /** Posted income over the same period. */
  incomes: { amount: Decimal | string | number; date: Date }[];
  billTemplates: { defaultAmount: Decimal | string | number; recurrence: string }[];
  monthlySalary: Decimal | string | number | null;
}

export type InsightTone = 'good' | 'watch' | 'info';

export interface Insight {
  kind: 'pace' | 'category' | 'weekday' | 'purchases' | 'bills' | 'income';
  tone: InsightTone;
  title: string;
  detail: string;
}

const DAY_MS = 86400000;
const WEEKDAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

function peso(value: Decimal): string {
  const [whole, cents] = value.abs().toFixed(2).split('.');
  const grouped = whole!.replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  return `${value.isNegative() ? '-' : ''}₱${grouped}.${cents}`;
}

function sum(values: Decimal[]): Decimal {
  return values.reduce((total, value) => total.plus(value), new Decimal(0));
}

export function computeSpendingInsights(input: InsightInput): Insight[] {
  const { now, timeZone } = input;
  const today = getZonedParts(now, timeZone);
  const monthKey = (date: Date) => {
    const parts = getZonedParts(date, timeZone);
    return `${parts.year}-${parts.month}`;
  };
  const thisMonth = monthKey(now);

  // Day-to-day spending leaves out bill payments, which are covered separately.
  const daily = input.expenses
    .filter((e) => !e.isBill && e.date <= now)
    .map((e) => ({ ...e, value: toDecimalOrZero(e.amount) }));
  const current = daily.filter((e) => monthKey(e.date) === thisMonth);

  const earlierByMonth = new Map<string, typeof daily>();
  for (const entry of daily) {
    const key = monthKey(entry.date);
    if (key === thisMonth) continue;
    earlierByMonth.set(key, [...(earlierByMonth.get(key) ?? []), entry]);
  }
  const earlierMonths = [...earlierByMonth.entries()];
  const daysIn = (key: string) => {
    const [year, month] = key.split('-').map(Number);
    return new Date(Date.UTC(year!, month!, 0)).getUTCDate();
  };

  const insights: Insight[] = [];

  // 1. This month's daily pace against recent months.
  const currentTotal = sum(current.map((e) => e.value));
  const earlierDays = earlierMonths.reduce((total, [key]) => total + daysIn(key), 0);
  if (earlierDays > 0 && today.day >= 3) {
    const usual = sum(earlierMonths.flatMap(([, list]) => list.map((e) => e.value))).div(earlierDays);
    const pace = currentTotal.div(today.day);
    if (usual.gt(0)) {
      const change = pace.minus(usual).div(usual).times(100).toDecimalPlaces(0).toNumber();
      const tone: InsightTone = change > 15 ? 'watch' : change < -10 ? 'good' : 'info';
      insights.push({
        kind: 'pace',
        tone,
        title:
          change > 15
            ? 'You are spending faster than usual'
            : change < -10
              ? 'You are spending slower than usual'
              : 'Your spending pace is about usual',
        detail: `${peso(pace)} a day this month, compared with ${peso(usual)} a day in recent months (${change >= 0 ? '+' : ''}${change}%). Bill payments are not included.`,
      });
    }
  }

  // 2. The category taking the largest share this month.
  if (currentTotal.gt(0)) {
    const byCategory = new Map<string, Decimal>();
    for (const e of current) {
      byCategory.set(e.category, (byCategory.get(e.category) ?? new Decimal(0)).plus(e.value));
    }
    const [name, total] = [...byCategory.entries()].sort((a, b) => b[1].comparedTo(a[1]))[0]!;
    const share = total.div(currentTotal).times(100).toDecimalPlaces(0).toNumber();
    let comparison = '';
    if (earlierMonths.length > 0) {
      const average = sum(
        earlierMonths.flatMap(([, list]) => list.filter((e) => e.category === name).map((e) => e.value)),
      ).div(earlierMonths.length);
      if (average.gt(0)) {
        comparison = ` A full recent month averaged ${peso(average)}.`;
      }
    }
    insights.push({
      kind: 'category',
      tone: share >= 50 ? 'watch' : 'info',
      title: `${name} is your biggest spending`,
      detail: `${peso(total)} so far this month, ${share}% of your day-to-day spending.${comparison}`,
    });
  }

  // 3. The weekday that usually costs the most, from at least four weeks.
  const windowStart = new Date(now.getTime() - 90 * DAY_MS);
  const recent = daily.filter((e) => e.date >= windowStart);
  const oldest = recent.reduce((min, e) => (e.date < min ? e.date : min), now);
  const spanDays = Math.floor((now.getTime() - oldest.getTime()) / DAY_MS) + 1;
  if (recent.length >= 8 && spanDays >= 28) {
    const totals = Array.from({ length: 7 }, () => new Decimal(0));
    const occurrences = Array.from({ length: 7 }, () => 0);
    const weekdayOf = (date: Date) => {
      const parts = getZonedParts(date, timeZone);
      return new Date(Date.UTC(parts.year, parts.month - 1, parts.day)).getUTCDay();
    };
    for (let offset = 0; offset < spanDays; offset++) {
      occurrences[weekdayOf(new Date(now.getTime() - offset * DAY_MS))]! += 1;
    }
    for (const e of recent) {
      const index = weekdayOf(e.date);
      totals[index] = totals[index]!.plus(e.value);
    }
    const averages = totals.map((total, i) => total.div(Math.max(1, occurrences[i]!)));
    const best = averages.reduce((top, value, i) => (value.gt(averages[top]!) ? i : top), 0);
    const overall = sum(totals).div(spanDays);
    if (overall.gt(0) && averages[best]!.gt(overall.times(1.25))) {
      insights.push({
        kind: 'weekday',
        tone: 'info',
        title: `You spend the most on ${WEEKDAYS[best]}s`,
        detail: `About ${peso(averages[best]!)} on a typical ${WEEKDAYS[best]}, against ${peso(overall)} on an average day.`,
      });
    }
  }

  // 4. How often purchases happen and their typical size.
  const lastMonth = daily.filter((e) => e.date >= new Date(now.getTime() - 30 * DAY_MS));
  if (lastMonth.length >= 5) {
    const average = sum(lastMonth.map((e) => e.value)).div(lastMonth.length);
    insights.push({
      kind: 'purchases',
      tone: 'info',
      title: `${lastMonth.length} purchases in the last 30 days`,
      detail: `A typical purchase was ${peso(average)}.`,
    });
  }

  // 5. What repeating bills cost in an average month.
  const perMonth: Record<string, number> = { weekly: 52 / 12, biweekly: 26 / 12, monthly: 1 };
  const repeating = input.billTemplates.filter((bill) => perMonth[bill.recurrence] !== undefined);
  if (repeating.length > 0) {
    const monthly = sum(
      repeating.map((bill) => toDecimalOrZero(bill.defaultAmount).times(perMonth[bill.recurrence]!)),
    ).toDecimalPlaces(2);
    const salary = toDecimalOrZero(input.monthlySalary);
    const share = salary.gt(0) ? monthly.div(salary).times(100).toDecimalPlaces(0).toNumber() : null;
    insights.push({
      kind: 'bills',
      tone: share !== null && share > 50 ? 'watch' : 'info',
      title: `Repeating bills cost about ${peso(monthly)} a month`,
      detail:
        `${repeating.length} repeating ${repeating.length === 1 ? 'bill' : 'bills'}.` +
        (share === null ? '' : ` That is ${share}% of your monthly pay.`),
    });
  }

  // 6. The regular income pattern from earlier complete months.
  const incomeByMonth = new Map<string, Decimal>();
  for (const entry of input.incomes) {
    const key = monthKey(entry.date);
    if (key === thisMonth) continue;
    incomeByMonth.set(key, (incomeByMonth.get(key) ?? new Decimal(0)).plus(toDecimalOrZero(entry.amount)));
  }
  if (incomeByMonth.size >= 2) {
    const values = [...incomeByMonth.values()];
    const average = sum(values).div(values.length);
    const low = Decimal.min(...values);
    const high = Decimal.max(...values);
    const steady = average.gt(0) && high.minus(low).div(average).lte(0.1);
    insights.push({
      kind: 'income',
      tone: steady ? 'good' : 'info',
      title: steady ? 'Your income has been steady' : 'Your income changes from month to month',
      detail: `${values.length} recent months averaged ${peso(average)}, ranging from ${peso(low)} to ${peso(high)}.`,
    });
  }

  return insights;
}

/** Month-end forecast, spending patterns and recovery steps for one user. */
export async function getForecastInsights(userId: string) {
  const now = ledgerNow();
  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: { timezone: true, salaryAmount: true },
  });
  const timeZone = user?.timezone ?? 'UTC';
  const parts = getZonedParts(now, timeZone);
  const since = startOfZonedMonth(new Date(Date.UTC(parts.year, parts.month - 4, 1, 12)), timeZone);

  const [snapshot, recovery, expenses, incomes, billTemplates, billPayments] = await Promise.all([
    computeSnapshot(userId),
    evaluateFinancialRecoveryAnalysis(userId),
    prisma.expenseEntry.findMany({
      where: { userId, status: 'posted', spentAt: { gte: since, lte: now } },
      select: { id: true, amount: true, spentAt: true, category: { select: { name: true } } },
    }),
    prisma.incomeEntry.findMany({
      where: { userId, status: 'posted', receivedAt: { gte: since, lte: now } },
      select: { amount: true, receivedAt: true },
    }),
    prisma.billTemplate.findMany({
      where: { userId, isActive: true },
      select: { defaultAmount: true, recurrence: true },
    }),
    prisma.billInstance.findMany({
      where: { userId, expenseEntryId: { not: null } },
      select: { expenseEntryId: true },
    }),
  ]);

  const billExpenseIds = new Set(billPayments.map((bill) => bill.expenseEntryId));
  const insights = computeSpendingInsights({
    now,
    timeZone,
    expenses: expenses.map((e) => ({
      amount: e.amount,
      date: e.spentAt,
      category: e.category.name,
      isBill: billExpenseIds.has(e.id),
    })),
    incomes: incomes.map((i) => ({ amount: i.amount, date: i.receivedAt })),
    billTemplates,
    monthlySalary: user?.salaryAmount ?? null,
  });

  const needsRecovery =
    snapshot.healthGrade === 'Fair' || snapshot.healthGrade === 'Needs Attention';

  return {
    forecast: {
      actualBalance: snapshot.actualBalance,
      predictedMonthEndBalance: snapshot.predictedMonthEndBalance,
      projectedMonthEndIncome: snapshot.projectedMonthEndIncome,
      projectedMonthEndExpenses: snapshot.projectedMonthEndExpenses,
      confidence: snapshot.confidence,
      healthScore: snapshot.healthScore,
      healthGrade: snapshot.healthGrade,
    },
    insights,
    recovery: needsRecovery
      ? {
          summaryMessage: recovery.summaryMessage,
          rootCauses: recovery.rootCauses,
          actionSteps: recovery.actionSteps,
          estimatedRecoveryDate: recovery.estimatedRecoveryDate,
        }
      : null,
  };
}
