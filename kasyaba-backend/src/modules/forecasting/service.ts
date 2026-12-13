import Decimal from 'decimal.js';
import { ESTIMATE_SOURCE } from '../../lib/estimate';
import { prisma } from '../../config/database';
import { pesos, toDecimalOrZero } from '../../lib/decimal';
import { daysBetween } from '../../lib/dates';
import { endOfZonedMonth, formatZonedDate, getZonedParts, startOfZonedDay, startOfZonedMonth } from '../../lib/zoned-dates';
import * as alertService from '../alerts/service';
import { ledgerDay, ledgerNow } from '../../lib/ledger-time';
import { payInMonth, paydaysBetween, type PaySettings } from '../../lib/paydays';
import { countsInReserve, paydaysLeftForGoal, remainingFor, savePerPayday, type GoalForSavings } from '../../lib/goal-savings';

const DAY_MS = 86_400_000;

/** A planned income whose source looks like the user's pay is the paycheck already counted. */
export const PAY_SOURCE_PATTERN = /salary|payday|pay ?check|allowance|sweldo/i;

type HealthGrade = 'Excellent' | 'Good' | 'Fair' | 'Needs Attention' | 'Not enough data';

interface ForecastResult {
  actualBalance: string;
  incomeMonthToDate: string;
  expensesMonthToDate: string;
  savingsMonthToDate: string;
  projectedMonthEndIncome: string;
  projectedMonthEndExpenses: string;
  predictedMonthEndBalance: string;
  /** Null when there was no income in the last 30 days to score against. */
  healthScore: number | null;
  healthGrade: HealthGrade;
  calculationDetails: Record<string, any>;
}

// ── Month-end forecast (revision plan, formula 6) ─────────────────────

export interface MonthEndInput {
  cash: Decimal;
  /** Pay per payout × paydays after today this month (+ today's if unpaid). */
  payLeft: Decimal;
  /** Allowances, side income and other expected money that is not the pay. */
  plannedIncome: Decimal;
  unpaidBills: Decimal;
  plannedExpenses: Decimal;
  goalSavings: Decimal;
}

/**
 * Month-end = Cash + Pay left + Planned income − Unpaid bills − Planned
 * expenses − Goal savings this month. A plain sum with no guess about
 * everyday spending, the same as the "By the end of the month" card in the app.
 */
export function computeMonthEnd(input: MonthEndInput): Decimal {
  return input.cash
    .plus(input.payLeft)
    .plus(input.plannedIncome)
    .minus(input.unpaidBills)
    .minus(input.plannedExpenses)
    .minus(input.goalSavings);
}

/**
 * Goal savings this month, the same as the app: for each goal that counts today
 * (Active, or a skipped goal whose skip has ended), save per payday × the
 * paydays left this month up to the goal date, never more than the goal still
 * needs. A goal skipped until after today is left out of this month, and a goal
 * past its date is due now.
 */
export function goalSavingsForPaydays(
  goals: GoalForSavings[],
  paydays: Date[],
  today: Date,
  pay: PaySettings,
): Decimal {
  let total = new Decimal(0);
  for (const goal of goals) {
    const perPayday = savePerPayday(goal, today, pay);
    if (perPayday.lte(0)) continue;
    if (!countsInReserve(goal, today)) continue;
    const remaining = remainingFor(goal);
    if (paydaysLeftForGoal(goal, today, pay) === 0) {
      // The goal date has passed: the whole remaining amount is due now.
      total = total.plus(remaining);
      continue;
    }
    const thisMonth = paydays.filter(
      (payday) => !goal.targetDate || payday.getTime() <= goal.targetDate.getTime(),
    ).length;
    total = total.plus(Decimal.min(remaining, perPayday.times(thisMonth)));
  }
  return total;
}

export async function computeSnapshot(
  userId: string,
  providedTimeZone?: string,
): Promise<ForecastResult> {
  const now = ledgerNow();
  const user = await prisma.user.findUnique({
    where: { id: userId },
    select: {
      timezone: true,
      salaryAmount: true,
      paydayFrequency: true,
      paydaySchedule: true,
    },
  });
  const timeZone: string = providedTimeZone ?? user?.timezone ?? 'UTC';
  const payPerPayout = toDecimalOrZero(user?.salaryAmount);
  const pay: PaySettings = {
    paydayFrequency: user?.paydayFrequency,
    paydaySchedule: user?.paydaySchedule,
  };
  const monthStart = startOfZonedMonth(now, timeZone);
  const monthEnd = endOfZonedMonth(now, timeZone);
  const nowParts = getZonedParts(now, timeZone);
  const today = ledgerDay(now, timeZone);
  const lastDay = new Date(Date.UTC(nowParts.year, nowParts.month, 0));
  const thirtyDaysAgo = new Date(now.getTime() - 30 * DAY_MS);
  const threeMonthsAgo = new Date(Date.UTC(nowParts.year, nowParts.month - 4, nowParts.day));

  const [
    [incomeAgg, expenseAgg, savingsContribAgg],
    accounts,
    unpaidBills,
    plannedIncome,
    plannedExpenseAgg,
    goals,
    [income30, spent30, saved30],
    [paidBills, overdueBills],
  ] = await Promise.all([
    Promise.all([
      prisma.incomeEntry.aggregate({
        where: { userId, status: 'posted', source: { not: ESTIMATE_SOURCE }, receivedAt: { gte: monthStart, lte: now } },
        _sum: { amount: true },
      }),
      prisma.expenseEntry.aggregate({
        where: { userId, status: 'posted', spentAt: { gte: monthStart, lte: now } },
        _sum: { amount: true },
      }),
      prisma.savingsContribution.aggregate({
        where: { userId, contributedAt: { gte: monthStart, lte: now } },
        _sum: { amount: true },
      }),
    ]),
    prisma.financialAccount.findMany({
      where: { userId },
      select: { id: true, openingBalance: true },
    }),
    prisma.billInstance.findMany({
      where: { userId, status: { in: ['upcoming', 'overdue'] }, dueDate: { lte: monthEnd } },
    }),
    prisma.incomeEntry.findMany({
      where: { userId, status: 'planned', receivedAt: { lte: monthEnd } },
      select: { amount: true, source: true },
    }),
    prisma.expenseEntry.aggregate({
      where: { userId, status: 'planned', spentAt: { lte: monthEnd } },
      _sum: { amount: true },
    }),
    prisma.savingsGoal.findMany({
      where: { userId, status: { in: ['active', 'skip_this_payday'] } },
      include: { contributions: { select: { amount: true, contributedAt: true } } },
    }),
    // The health score looks at the last 30 days.
    Promise.all([
      prisma.incomeEntry.aggregate({
        where: { userId, status: 'posted', source: { not: ESTIMATE_SOURCE }, receivedAt: { gt: thirtyDaysAgo, lte: now } },
        _sum: { amount: true },
      }),
      prisma.expenseEntry.aggregate({
        where: { userId, status: 'posted', spentAt: { gt: thirtyDaysAgo, lte: now } },
        _sum: { amount: true },
      }),
      prisma.savingsContribution.aggregate({
        where: { userId, contributedAt: { gt: thirtyDaysAgo, lte: now } },
        _sum: { amount: true },
      }),
    ]),
    // Bills: the last 3 months. Cancelled bills are not counted.
    Promise.all([
      prisma.billInstance.count({
        where: { userId, status: 'paid', dueDate: { gte: threeMonthsAgo, lte: now } },
      }),
      prisma.billInstance.count({
        where: { userId, status: 'overdue', dueDate: { gte: threeMonthsAgo, lte: now } },
      }),
    ]),
  ]);

  const incomeMTD = toDecimalOrZero(incomeAgg._sum.amount);
  const expensesMTD = toDecimalOrZero(expenseAgg._sum.amount);
  const savingsMTD = toDecimalOrZero(savingsContribAgg._sum.amount);
  const accountIds = accounts.map((a) => a.id);

  const [[incByAccount, expByAccount, savingsByAccount, outgoingByAccount, incomingByAccount]] =
    await Promise.all([
    accountIds.length === 0
      ? Promise.resolve([[], [], [], [], []])
      : Promise.all([
          prisma.incomeEntry.groupBy({
            by: ['accountId'],
            where: { userId, accountId: { in: accountIds }, status: 'posted', source: { not: ESTIMATE_SOURCE }, receivedAt: { lte: now } },
            _sum: { amount: true },
          }),
          prisma.expenseEntry.groupBy({
            by: ['accountId'],
            where: { userId, accountId: { in: accountIds }, status: 'posted', spentAt: { lte: now } },
            _sum: { amount: true },
          }),
          prisma.savingsContribution.groupBy({
            by: ['accountId'],
            where: { userId, accountId: { in: accountIds }, contributedAt: { lte: now } },
            _sum: { amount: true },
          }),
          prisma.accountTransfer.groupBy({
            by: ['fromAccountId'],
            where: { userId, fromAccountId: { in: accountIds }, status: 'posted', transferredAt: { lte: now } },
            _sum: { amount: true },
          }),
          prisma.accountTransfer.groupBy({
            by: ['toAccountId'],
            where: { userId, toAccountId: { in: accountIds }, status: 'posted', transferredAt: { lte: now } },
            _sum: { amount: true },
          }),
        ]),
  ]);

  const incMap = new Map(incByAccount.map((r) => [r.accountId, toDecimalOrZero(r._sum.amount)]));
  const expMap = new Map(expByAccount.map((r) => [r.accountId, toDecimalOrZero(r._sum.amount)]));
  const savingsMap = new Map(savingsByAccount.map((r) => [r.accountId, toDecimalOrZero(r._sum.amount)]));
  const outgoingMap = new Map(outgoingByAccount.map((r) => [r.fromAccountId, toDecimalOrZero(r._sum.amount)]));
  const incomingMap = new Map(incomingByAccount.map((r) => [r.toAccountId, toDecimalOrZero(r._sum.amount)]));

  const actualBalance = accounts.reduce((s, acc) => {
    return s.plus(toDecimalOrZero(acc.openingBalance))
      .plus(incMap.get(acc.id) ?? 0)
      .minus(expMap.get(acc.id) ?? 0)
      .minus(savingsMap.get(acc.id) ?? 0)
      .minus(outgoingMap.get(acc.id) ?? 0)
      .plus(incomingMap.get(acc.id) ?? 0);
  }, new Decimal(0));

  // Pay left this month: the paydays after today, the same as the app. Today's
  // pay is in the cash once it is recorded, so it is never counted as coming.
  const hasPay = payPerPayout.gt(0);
  const paydaysLeft = paydaysBetween(today, lastDay, pay);
  const payLeft = hasPay ? payPerPayout.times(paydaysLeft.length) : new Decimal(0);

  // With pay set up, a planned "salary" is the paycheck already counted.
  const plannedIncomeTotal = plannedIncome
    .filter((e) => !(hasPay && PAY_SOURCE_PATTERN.test(e.source)))
    .reduce((sum, e) => sum.plus(toDecimalOrZero(e.amount)), new Decimal(0));
  // Bills are reminders: they hold no money, so none is taken off the month.
  const unpaidBillsTotal = new Decimal(0);
  const plannedExpensesTotal = toDecimalOrZero(plannedExpenseAgg._sum.amount);

  const goalSavings = goalSavingsForPaydays(
    goals.map((g) => ({
      target: toDecimalOrZero(g.targetAmount),
      saved: g.contributions
        .filter((c) => c.contributedAt <= now)
        .reduce((sum, c) => sum.plus(toDecimalOrZero(c.amount)), new Decimal(0)),
      targetDate: g.targetDate,
      status: g.status,
      skipUntil: g.skipUntil,
    })),
    paydaysLeft,
    today,
    pay,
  );

  // Plain sums: no guess about everyday spending in the days left.
  const predictedMonthEndBalance = computeMonthEnd({
    cash: actualBalance,
    payLeft,
    plannedIncome: plannedIncomeTotal,
    unpaidBills: unpaidBillsTotal,
    plannedExpenses: plannedExpensesTotal,
    goalSavings,
  });
  const projectedMonthEndIncome = incomeMTD.plus(payLeft).plus(plannedIncomeTotal);
  const projectedMonthEndExpenses = expensesMTD
    .plus(unpaidBillsTotal)
    .plus(plannedExpensesTotal);

  const health = computeHealthScore({
    income: toDecimalOrZero(income30._sum.amount),
    saved: toDecimalOrZero(saved30._sum.amount),
    spent: toDecimalOrZero(spent30._sum.amount),
    billsPaid: paidBills,
    billsOverdue: overdueBills,
  });

  return {
    actualBalance: actualBalance.toFixed(2),
    incomeMonthToDate: incomeMTD.toFixed(2),
    expensesMonthToDate: expensesMTD.toFixed(2),
    savingsMonthToDate: savingsMTD.toFixed(2),
    projectedMonthEndIncome: projectedMonthEndIncome.toFixed(2),
    projectedMonthEndExpenses: projectedMonthEndExpenses.toFixed(2),
    predictedMonthEndBalance: predictedMonthEndBalance.toFixed(2),
    healthScore: health.score,
    healthGrade: health.grade,
    calculationDetails: {
      version: '3.0.0',
      cash: actualBalance.toFixed(2),
      payPerPayout: payPerPayout.toFixed(2),
      paydaysLeft: paydaysLeft.length,
      payLeft: payLeft.toFixed(2),
      plannedIncome: plannedIncomeTotal.toFixed(2),
      unpaidBills: unpaidBillsTotal.toFixed(2),
      unpaidBillsCount: unpaidBills.length,
      plannedExpenses: plannedExpensesTotal.toFixed(2),
      goalSavings: goalSavings.toFixed(2),
      health: health.parts,
    },
  };
}

export async function createDailySnapshot(
  userId: string,
  existingResult?: ForecastResult,
  providedTimeZone?: string,
): Promise<void> {
  const result = existingResult ?? await computeSnapshot(userId, providedTimeZone);
  const now = new Date();
  const timeZone: string =
    providedTimeZone ??
    ((await prisma.user
      .findUnique({
        where: { id: userId },
        select: { timezone: true },
      })
      .then((u) => u?.timezone ?? 'UTC')) ?? 'UTC');
  const snapshotDate = startOfZonedDay(now, timeZone);

  await prisma.financialSnapshot.upsert({
    where: {
      userId_snapshotDate: { userId, snapshotDate },
    },
    update: {
      actualBalance: result.actualBalance,
      incomeMonthToDate: result.incomeMonthToDate,
      expensesMonthToDate: result.expensesMonthToDate,
      savingsMonthToDate: result.savingsMonthToDate,
      projectedMonthEndIncome: result.projectedMonthEndIncome,
      projectedMonthEndExpenses: result.projectedMonthEndExpenses,
      predictedMonthEndBalance: result.predictedMonthEndBalance,
      healthScore: result.healthScore,
      healthGrade: result.healthGrade,
      calculationVersion: '3.0.0',
      calculationDetails: result.calculationDetails,
    },
    create: {
      userId,
      snapshotDate,
      actualBalance: result.actualBalance,
      incomeMonthToDate: result.incomeMonthToDate,
      expensesMonthToDate: result.expensesMonthToDate,
      savingsMonthToDate: result.savingsMonthToDate,
      projectedMonthEndIncome: result.projectedMonthEndIncome,
      projectedMonthEndExpenses: result.projectedMonthEndExpenses,
      predictedMonthEndBalance: result.predictedMonthEndBalance,
      healthScore: result.healthScore,
      healthGrade: result.healthGrade,
      calculationVersion: '3.0.0',
      calculationDetails: result.calculationDetails,
    },
  });
}

export async function generateAlertsFromSnapshot(userId: string): Promise<void> {
  const now = new Date();
  const user = await prisma.user.findUnique({ where: { id: userId } });
  if (!user) return;
  const timeZone = user.timezone ?? 'UTC';
  const monthStart = startOfZonedMonth(now, timeZone);
  const monthEnd = endOfZonedMonth(now, timeZone);
  const nowParts = getZonedParts(now, timeZone);
  const currentYearMonth = `${nowParts.year}-${nowParts.month}`;

  const snapshot = await prisma.financialSnapshot.findFirst({
    where: { userId, snapshotDate: { gte: monthStart } },
    orderBy: { snapshotDate: 'desc' },
  });
  if (!snapshot) {
    await createDailySnapshot(userId);
  }

  const currentSnapshot = snapshot ?? await prisma.financialSnapshot.findFirst({
    where: { userId, snapshotDate: { gte: monthStart } },
    orderBy: { snapshotDate: 'desc' },
  });
  if (!currentSnapshot) return;

  // With a monthly split, budgets and the month-end forecast are gone, so the
  // warnings built on them are cleared and not raised again. Bill and goal
  // reminders still apply.
  const usesSplit = (await prisma.allocationPlan.count({ where: { userId } })) > 0;
  if (usesSplit) {
    for (const prefix of ['budget_overrun', 'low_balance', 'month_end', 'expense_spike', 'health_score', 'welcome']) {
      await alertService.resolveAlertsByKey(userId, `${userId}:${prefix}`);
    }
  }

  if (!usesSplit) {
    // --- Budget Overrun Alert ---
    const budgets = await prisma.budget.findMany({
      where: {
        userId,
        isActive: true,
        startsOn: { lte: monthEnd },
        OR: [{ endsOn: null }, { endsOn: { gte: monthStart } }],
      },
    });
    const categoryExpenses = await prisma.expenseEntry.groupBy({
      by: ['categoryId'],
      where: {
        userId,
        status: 'posted',
        spentAt: { gte: monthStart, lte: ledgerNow(now) },
      },
      _sum: { amount: true },
    });
    const categoryExpenseTotals = new Map(
      categoryExpenses.map((entry) => [entry.categoryId, toDecimalOrZero(entry._sum.amount)]),
    );
    await alertService.resolveAlertsByKey(userId, `${userId}:budget_overrun:`);

    for (const budget of budgets) {
      const budgetAmount = toDecimalOrZero(budget.amount);
      // Plain sum: what was spent so far this month, with no guess about the
      // days that are left.
      const spent = budget.categoryId
        ? (categoryExpenseTotals.get(budget.categoryId) ?? new Decimal(0))
        : toDecimalOrZero(currentSnapshot.expensesMonthToDate);
      // Percent used = spent ÷ budget × 100.
      const percentUsed = budgetAmount.gt(0)
        ? spent.div(budgetAmount).times(100).toNumber()
        : 0;

      if (percentUsed <= 90) continue; // No alert needed
      const severity = percentUsed > 115 ? 'critical' : (percentUsed > 100 ? 'warning' : 'info');

      const dedupKey = `${userId}:budget_overrun:${currentYearMonth}:${budget.id}`;

      await alertService.createAlert({
        userId,
        snapshotId: currentSnapshot.id,
        type: 'budget_overrun',
        severity,
        title: percentUsed > 100 ? 'Budget used up' : 'Budget almost used',
        message: `You have spent ${pesos(spent)} of your ${pesos(budgetAmount)} budget so far this month (${Math.floor(percentUsed + 1e-9)}%).`,
        reasonData: {
          budgetAmount: budgetAmount.toNumber(),
          spent: spent.toNumber(),
          percentUsed: Math.round(percentUsed * 10) / 10,
        },
        effectiveDate: now,
        deduplicationKey: dedupKey,
      });
    }

    // --- Low Balance Alert ---
    const minThreshold = toDecimalOrZero(user.minimumBalanceThreshold);
    const projectedBalance = toDecimalOrZero(currentSnapshot.predictedMonthEndBalance);

    if (projectedBalance.lt(minThreshold)) {
      const unpaidBills = await prisma.billInstance.findMany({
        where: {
          userId,
          status: { in: ['upcoming', 'overdue'] },
          dueDate: { lte: new Date(now.getTime() + 30 * 86400000) },
        },
        orderBy: { dueDate: 'asc' },
        take: 5,
      });

      const billsInfo = unpaidBills.map((b) => ({
        name: b.name,
        dueDate: formatZonedDate(b.dueDate, timeZone),
      }));

      const key = `${userId}:low_balance:${currentYearMonth}`;
      await alertService.createAlert({
        userId,
        snapshotId: currentSnapshot.id,
        type: 'low_balance',
        severity: projectedBalance.lt(0) ? 'critical' : 'warning',
        title: projectedBalance.lt(0) ? 'Month end is below zero' : 'Month end is below your minimum',
        message: `By the end of the month you will have ${pesos(projectedBalance)} after your goal savings and planned spending. Your minimum is ${pesos(minThreshold)}.`,
        reasonData: {
          projectedBalance: projectedBalance.toNumber(),
          minThreshold: minThreshold.toNumber(),
          upcomingBills: billsInfo,
        },
        effectiveDate: now,
        deduplicationKey: key,
      });
    } else {
      // Resolve if no longer low
      await alertService.resolveAlertsByKey(userId, `${userId}:low_balance:`);
    }

    // --- Month-end forecast alert ---
    if (projectedBalance.lt(0)) {
      const key = `${userId}:month_end:${currentYearMonth}`;
      await alertService.createAlert({
        userId,
        snapshotId: currentSnapshot.id,
        type: 'month_end',
        severity: 'warning',
        title: 'Month end is short',
        message: `Money now + pay coming + other income − goal savings − planned spending comes to ${pesos(projectedBalance)} by the end of the month.`,
        reasonData: { predictedMonthEndBalance: projectedBalance.toNumber() },
        effectiveDate: now,
        deduplicationKey: key,
      });
    } else {
      await alertService.resolveAlertsByKey(userId, `${userId}:month_end:`);
    }
  }

  // --- Savings Goal Alerts ---
  // One grouped aggregation for all goals instead of two queries per goal.
  const goals = await prisma.savingsGoal.findMany({
    where: { userId, status: 'active', targetDate: { not: null } },
  });
  await alertService.resolveAlertsByKey(userId, `${userId}:savings_goal:`);

  if (goals.length > 0) {
    const goalIds = goals.map((goal) => goal.id);
    const threeMonthsAgo = new Date(now);
    threeMonthsAgo.setMonth(threeMonthsAgo.getMonth() - 3);

    const [totalsByGoal, recentByGoal] = await Promise.all([
      prisma.savingsContribution.groupBy({
        by: ['goalId'],
        where: { userId, goalId: { in: goalIds } },
        _sum: { amount: true },
      }),
      prisma.savingsContribution.groupBy({
        by: ['goalId'],
        where: {
          userId,
          goalId: { in: goalIds },
          contributedAt: { gte: threeMonthsAgo, lte: ledgerNow(now) },
        },
        _sum: { amount: true },
      }),
    ]);
    const totalsMap = new Map(
      totalsByGoal.map((row) => [row.goalId, toDecimalOrZero(row._sum.amount)]),
    );
    const recentMap = new Map(
      recentByGoal.map((row) => [row.goalId, toDecimalOrZero(row._sum.amount)]),
    );

    for (const goal of goals) {
      if (!goal.targetDate) continue;
      // A goal needs a month of history before its pace means anything.
      const ageInDays = goal.createdAt
        ? (now.getTime() - goal.createdAt.getTime()) / 86_400_000
        : null;
      if (ageInDays != null && ageInDays < 30) continue;

      const totalContributed = totalsMap.get(goal.id) ?? new Decimal(0);
      const targetAmount = toDecimalOrZero(goal.targetAmount);
      const remaining = targetAmount.minus(totalContributed);

      if (remaining.lte(0)) continue;

      const monthsUntilTarget = daysBetween(now, goal.targetDate) / 30;
      if (monthsUntilTarget <= 0) continue;

      const monthsOfHistory = ageInDays == null ? 3 : Math.min(3, Math.max(1, ageInDays / 30));
      const averageMonthly = (recentMap.get(goal.id) ?? new Decimal(0)).div(monthsOfHistory);
      const neededMonthly = remaining.div(monthsUntilTarget);
      if (averageMonthly.lt(neededMonthly)) {
        const key = `${userId}:savings_goal:${goal.id}`;
        const severity = averageMonthly.lte(0) || neededMonthly.div(averageMonthly).gt(2)
          ? 'critical'
          : 'warning';
        await alertService.createAlert({
          userId,
          snapshotId: currentSnapshot.id,
          type: 'savings_goal',
          severity,
          title: 'Savings goal may be delayed',
          message: `Your goal "${goal.name}" needs ${pesos(neededMonthly)}/month to stay on track, but you're contributing ${pesos(averageMonthly)}/month on average.`,
          reasonData: {
            goalName: goal.name,
            targetAmount: targetAmount.toNumber(),
            totalContributed: totalContributed.toNumber(),
            remaining: remaining.toNumber(),
            neededMonthly: neededMonthly.toFixed(2),
            averageMonthly: averageMonthly.toFixed(2),
            monthsUntilTarget,
          },
          effectiveDate: now,
          deduplicationKey: key,
        });
      }
    }
  }

  // --- Bill Due Alerts ---
  // Due dates are UTC-midnight date-only values. Use the start of the user's
  // local day so a bill due today survives the 00:00 UTC boundary.
  const billDueWindowStart = startOfZonedDay(now, timeZone);
  const upcomingBills = await prisma.billInstance.findMany({
    where: {
      userId,
      status: 'upcoming',
      dueDate: { gte: billDueWindowStart, lte: new Date(now.getTime() + 7 * 86400000) },
    },
  });
  await alertService.resolveAlertsByKey(userId, `${userId}:bill_due:`);

  for (const bill of upcomingBills) {
    const daysUntilDue = daysBetween(now, bill.dueDate);
    const key = `${userId}:bill_due:${bill.id}`;
    const billAmount = toDecimalOrZero(bill.amount);
    const dueDateStr = formatZonedDate(bill.dueDate, timeZone);

    await alertService.createAlert({
      userId,
      snapshotId: currentSnapshot.id,
      type: 'bill_due',
      severity: daysUntilDue <= 1 ? 'warning' : 'info',
      title: `Bill due ${daysUntilDue === 0 ? 'today' : `in ${daysUntilDue} days`}`,
      message: billAmount.gt(0)
        ? `"${bill.name}" of ${pesos(billAmount)} is due on ${dueDateStr}.`
        : `"${bill.name}" is due on ${dueDateStr}.`,
      reasonData: {
        billName: bill.name,
        amount: billAmount,
        dueDate: dueDateStr,
        daysUntilDue,
      },
      effectiveDate: now,
      deduplicationKey: key,
    });
  }

  if (usesSplit) return;

  // --- High Expense Spike / Deficit Alert ---
  const expensesMTD = toDecimalOrZero(currentSnapshot.expensesMonthToDate);
  const incomeMTD = toDecimalOrZero(currentSnapshot.incomeMonthToDate);

  // Compared with this month's pay (pay per payout × its paydays) when that is
  // higher than what has been recorded so far; with neither there is nothing
  // to compare spending with.
  const monthlyPay = payInMonth(toDecimalOrZero(user.salaryAmount), ledgerDay(now, timeZone), {
    paydayFrequency: user.paydayFrequency,
    paydaySchedule: user.paydaySchedule,
  });
  const usualIncome = Decimal.max(incomeMTD, monthlyPay);
  const incomeLabel = monthlyPay.gt(incomeMTD) ? 'monthly pay' : 'recorded income';
  if (usualIncome.gt(0) && expensesMTD.gt(usualIncome.times(0.8))) {
    const key = `${userId}:expense_spike:${currentYearMonth}`;
    const severity = expensesMTD.gt(usualIncome) ? 'critical' : 'warning';
    await alertService.createAlert({
      userId,
      snapshotId: currentSnapshot.id,
      type: 'budget_overrun',
      severity,
      title: severity === 'critical' ? 'High expense spike warning' : 'Elevated spending rate',
      message: `Your month-to-date expenses (${pesos(expensesMTD)}) reach ${expensesMTD.div(usualIncome).times(100).toFixed(0, Decimal.ROUND_DOWN)}% of your ${incomeLabel} (${pesos(usualIncome)}).`,
      reasonData: { expensesMTD: expensesMTD.toNumber(), incomeMTD: incomeMTD.toNumber() },
      effectiveDate: now,
      deduplicationKey: key,
    });
  } else {
    await alertService.resolveAlertsByKey(userId, `${userId}:expense_spike:`);
  }

  // --- Health Score Alert ---
  const healthGrade = currentSnapshot.healthGrade;
  const hasFinancialActivity =
    toDecimalOrZero(currentSnapshot.incomeMonthToDate).gt(0) ||
    toDecimalOrZero(currentSnapshot.expensesMonthToDate).gt(0) ||
    toDecimalOrZero(currentSnapshot.actualBalance).gt(0);

  const hasPaySetup = toDecimalOrZero(user.salaryAmount).gt(0);
  // The welcome asks for pay settings, so it goes once they are saved.
  if (hasPaySetup) {
    await alertService.resolveAlertsByKey(userId, `${userId}:welcome`);
  }

  if (!hasFinancialActivity && !hasPaySetup) {
    // New account with no transactions or balance yet: clear premature health warnings
    await alertService.resolveAlertsByKey(userId, `${userId}:health_score:`);

    // Surface the onboarding notification matching Figma Node 13:6204
    const welcomeKey = `${userId}:welcome`;
    await alertService.createAlert({
      userId,
      snapshotId: currentSnapshot.id,
      type: 'month_end',
      severity: 'info',
      title: 'Welcome to KasyaBa?',
      message: 'Set up your monthly split to see what you can spend.',
      reasonData: { isNewUser: true },
      effectiveDate: now,
      deduplicationKey: welcomeKey,
    });
  } else if (healthGrade === 'Needs Attention' || healthGrade === 'Fair') {
    const key = `${userId}:health_score:${currentYearMonth}`;
    await alertService.createAlert({
      userId,
      snapshotId: currentSnapshot.id,
      type: 'month_end',
      severity: healthGrade === 'Needs Attention' ? 'critical' : 'warning',
      title: `Financial Health: ${healthGrade}`,
      message: `Your health score needs attention due to high spending relative to income or balance threshold. Open KasyaBa? to review your numbers.`,
      reasonData: { healthGrade, healthScore: currentSnapshot.healthScore },
      effectiveDate: now,
      deduplicationKey: key,
    });
  } else {
    await alertService.resolveAlertsByKey(userId, `${userId}:health_score:`);
  }
}

// ── Financial health score (revision plan, formula 9) ─────────────────

export interface HealthInput {
  /** Income, saved and spent: the last 30 days. */
  income: Decimal;
  saved: Decimal;
  /** All expenses. */
  spent: Decimal;
  /** Bills over the last 3 months; cancelled ones are not counted. */
  billsPaid: number;
  billsOverdue: number;
}

export interface HealthOutput {
  /** Null when there was no income to score against. */
  score: number | null;
  grade: HealthGrade;
  parts: { savings: number; bills: number; spending: number } | null;
}

/**
 * Three parts whose points add straight to 100. The raw ratios are compared,
 * not rounded percentages, so 9.5% gets 10 points and 90.5% gets 15.
 */
export function computeHealthScore(input: HealthInput): HealthOutput {
  if (input.income.lte(0)) return { score: null, grade: 'Not enough data', parts: null };

  const s = input.saved.div(input.income);
  const savings = s.gte(0.2) ? 40 : s.gte(0.1) ? 25 : s.gt(0) ? 10 : 0;

  const due = input.billsPaid + input.billsOverdue;
  const b = due === 0 ? null : input.billsPaid / due;
  const bills = b == null ? 30 : b >= 0.95 ? 30 : b >= 0.8 ? 20 : b >= 0.5 ? 10 : 0;

  const x = input.spent.div(input.income);
  const spending = x.lte(0.9) ? 30 : x.lte(1) ? 15 : 0;

  const score = savings + bills + spending;
  const grade: HealthGrade = score >= 85
    ? 'Excellent'
    : score >= 70 ? 'Good' : score >= 50 ? 'Fair' : 'Needs Attention';
  return { score, grade, parts: { savings, bills, spending } };
}
