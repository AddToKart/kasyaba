/**
 * Projected money for the rest of this month and the next 12 months.
 *
 * It is a plain, repeatable calculation, not a prediction model. It walks the
 * calendar day by day: each payday adds pay on its own date, and each bill,
 * loan payment, planned entry, goal saving and installment is taken out on its
 * date. That way every payment is checked against the money that has actually
 * arrived by then, including the paydays before it.
 *
 *   New balance = Previous balance + Inflows that day − Outflows that day
 *
 * Each payday brings the pay per payout as entered. Everyday spending is the one
 * estimate: the average daily spending of the last 14 to 30 days (formula 6).
 */
import Decimal from 'decimal.js';
import { isPayday, nextPayday, payPeriodDays, type PaySettings } from '../../lib/paydays';
import { countsInReserve, paydaysLeftForGoal, remainingFor, savePerPayday } from '../../lib/goal-savings';

const DAY_MS = 86_400_000;

/** An income source that is the regular pay itself. */
export const PAY_SOURCE_PATTERN = /salary|payday|pay ?check|allowance|sweldo/i;

export interface DatedAmount {
  date: Date;
  amount: Decimal;
  label?: string;
}

export interface RecurringBill {
  id: string;
  name: string;
  amount: Decimal;
  recurrence: 'none' | 'weekly' | 'biweekly' | 'monthly';
  startsOn: Date;
  endsOn?: Date | null;
  dayOfMonth?: number | null;
  dayOfWeek?: number | null;
  isLoan: boolean;
}

export interface BillRecord {
  templateId: string | null;
  name: string;
  amount: Decimal;
  dueDate: Date;
  status: 'upcoming' | 'paid' | 'overdue' | 'cancelled';
  isLoan: boolean;
}

export interface ProjectionGoal {
  target: Decimal;
  saved: Decimal;
  savedThisMonth: Decimal;
  targetDate: Date | null;
  status: string;
  skipUntil?: Date | null;
}

export interface Installment {
  monthly: Decimal;
  count: number;
  firstPaymentOn: Date;
}

export interface ProjectionInput {
  /** Calendar days are held at midnight UTC, like ledger dates. */
  today: Date;
  /** Full months to show after the rest of this month. */
  months: number;
  startingBalance: Decimal;
  /** Pay per payout, as entered. */
  payPerPayout: Decimal;
  pay: PaySettings;
  /** True when income has already been recorded on today's payday. */
  paidToday: boolean;
  /** Average daily everyday spending and the N days it is taken over. */
  everyday: { daily: Decimal; days: number; recordedDays: number };
  plannedIncome: DatedAmount[];
  plannedExpenses: DatedAmount[];
  recurring: RecurringBill[];
  billRecords: BillRecord[];
  goals: ProjectionGoal[];
  /** What has already happened this month, for the month's own summary. */
  thisMonth: {
    incomeReceived: Decimal;
    /** The part of it recorded as regular pay. */
    payReceived: Decimal;
    everydaySpent: Decimal;
    billsPaid: Decimal;
    loansPaid: Decimal;
  };
  installment?: Installment | null;
  purchase?: DatedAmount | null;
}

type EventKind =
  | 'income'
  | 'everyday'
  | 'bills'
  | 'loans'
  | 'goals'
  | 'planned'
  | 'installment'
  | 'purchase';

interface LedgerEvent {
  date: Date;
  kind: EventKind;
  amount: Decimal;
  isPayday?: boolean;
}

const zero = () => new Decimal(0);
const money = (value: Decimal) => value.toDecimalPlaces(2).toFixed(2);
const iso = (date: Date) => date.toISOString().slice(0, 10);

function utcDay(year: number, monthIndex: number, date: number): Date {
  return new Date(Date.UTC(year, monthIndex, date));
}

export function addMonthsClamped(date: Date, months: number, dayOfMonth = date.getUTCDate()): Date {
  const first = utcDay(date.getUTCFullYear(), date.getUTCMonth() + months, 1);
  const last = utcDay(first.getUTCFullYear(), first.getUTCMonth() + 1, 0).getUTCDate();
  return utcDay(first.getUTCFullYear(), first.getUTCMonth(), Math.min(dayOfMonth, last));
}

const toDay = (date: Date) =>
  utcDay(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate());

const daysInMonthOf = (date: Date) =>
  utcDay(date.getUTCFullYear(), date.getUTCMonth() + 1, 0).getUTCDate();

/**
 * The due dates of a bill between [from] and [to], following the same rules the
 * server uses when it creates bills. Those are only created about two months
 * ahead, so a year needs working out from the bill itself.
 */
export function billDatesBetween(bill: RecurringBill, from: Date, to: Date): Date[] {
  const startsOn = toDay(bill.startsOn);
  const endsOn = bill.endsOn ? toDay(bill.endsOn) : null;
  const dates: Date[] = [];
  const isInside = (date: Date) =>
    date >= startsOn && date >= from && date <= to && (!endsOn || date <= endsOn);

  if (bill.recurrence === 'none') {
    if (isInside(startsOn)) dates.push(startsOn);
    return dates;
  }

  if (bill.recurrence === 'monthly') {
    const monthDay = bill.dayOfMonth ?? startsOn.getUTCDate();
    for (let offset = 0; ; offset += 1) {
      const date = addMonthsClamped(startsOn, offset, monthDay);
      if (date > to || (endsOn && date > endsOn)) break;
      if (isInside(date)) dates.push(date);
    }
    return dates;
  }

  const period = (bill.recurrence === 'weekly' ? 7 : 14) * DAY_MS;
  const shift = bill.recurrence === 'weekly'
    ? ((bill.dayOfWeek ?? startsOn.getUTCDay()) - startsOn.getUTCDay() + 7) % 7
    : 0;
  let date = new Date(startsOn.getTime() + shift * DAY_MS);
  if (date < from) {
    date = new Date(date.getTime() + Math.ceil((from.getTime() - date.getTime()) / period) * period);
  }
  while (date <= to && (!endsOn || date <= endsOn)) {
    if (isInside(date)) dates.push(date);
    date = new Date(date.getTime() + period);
  }
  return dates;
}

/** Every payday after today up to [end]; today counts if it has not arrived. */
export function paydaysBetween(input: {
  today: Date;
  end: Date;
  pay: PaySettings;
  paidToday: boolean;
}): Date[] {
  const { today, end, pay, paidToday } = input;
  const dated = /^from \d{4}-\d{2}-\d{2}$/.test((pay.paydaySchedule ?? '').trim());
  const period = payPeriodDays(pay.paydayFrequency);

  const days: Date[] = [];
  if (!paidToday && isPayday(today, pay)) days.push(today);
  let next = nextPayday(today, pay);
  while (next <= end) {
    days.push(next);
    // Without a known payday, periods are simply counted forward.
    next = period != null && !dated
      ? new Date(next.getTime() + period * DAY_MS)
      : nextPayday(next, pay);
  }
  return days;
}

/**
 * How many paydays of this month are already behind: those before today, and
 * today's once it has been received.
 */
export function paydaysEarlierThisMonth(
  today: Date,
  pay: PaySettings,
  paidToday: boolean,
): number {
  const dated = /^from \d{4}-\d{2}-\d{2}$/.test((pay.paydaySchedule ?? '').trim());
  // A weekly pay without a known payday gives nothing to count back from.
  if (payPeriodDays(pay.paydayFrequency) != null && !dated) return 0;

  const monthStart = utcDay(today.getUTCFullYear(), today.getUTCMonth(), 1);
  let count = 0;
  for (let date = monthStart; date < today; date = new Date(date.getTime() + DAY_MS)) {
    if (isPayday(date, pay)) count += 1;
  }
  return count + (paidToday && isPayday(today, pay) ? 1 : 0);
}

export function computeProjection(input: ProjectionInput) {
  const today = toDay(input.today);
  const end = utcDay(today.getUTCFullYear(), today.getUTCMonth() + input.months + 1, 0);
  const monthKey = (date: Date) => iso(date).slice(0, 7);
  const thisMonthKey = monthKey(today);
  const events: LedgerEvent[] = [];
  const add = (date: Date, kind: EventKind, amount: Decimal, extra: Partial<LedgerEvent> = {}) => {
    if (date >= today && date <= end && amount.gt(0)) events.push({ date, kind, amount, ...extra });
  };

  // ── Pay ──────────────────────────────────────────────────────────
  const hasPay = input.payPerPayout.gt(0);
  const paydays = hasPay
    ? paydaysBetween({ today, end, pay: input.pay, paidToday: input.paidToday })
    : [];
  const paycheck = hasPay ? input.payPerPayout : zero();
  for (const date of paydays) add(date, 'income', paycheck, { isPayday: true });

  for (const entry of input.plannedIncome) {
    // With pay set up, a planned "salary" is the paycheck already counted.
    if (hasPay && PAY_SOURCE_PATTERN.test(entry.label ?? '')) continue;
    add(toDay(entry.date), 'income', entry.amount);
  }

  // ── Bills and loan payments ──────────────────────────────────────
  const recordKey = (templateId: string, date: Date) => `${templateId}|${iso(toDay(date))}`;
  const records = new Map(
    input.billRecords
      .filter((r) => r.templateId != null)
      .map((r) => [recordKey(r.templateId!, r.dueDate), r]),
  );
  const counted = new Set<BillRecord>();
  for (const bill of input.recurring) {
    for (const date of billDatesBetween(bill, today, end)) {
      const record = records.get(recordKey(bill.id, date));
      if (record) {
        counted.add(record);
        if (record.status === 'paid' || record.status === 'cancelled') continue;
      }
      add(date, bill.isLoan ? 'loans' : 'bills', record?.amount ?? bill.amount);
    }
  }
  for (const record of input.billRecords) {
    if (counted.has(record) || record.status === 'paid' || record.status === 'cancelled') continue;
    // An overdue bill still has to be paid, so it counts from today.
    const due = toDay(record.dueDate);
    add(due < today ? today : due, record.isLoan ? 'loans' : 'bills', record.amount);
  }

  // ── Planned expenses ─────────────────────────────────────────────
  for (const entry of input.plannedExpenses) add(toDay(entry.date), 'planned', entry.amount);

  // ── Everyday spending, spread over the days after today ──────────
  const daily = input.everyday.daily;
  for (let date = new Date(today.getTime() + DAY_MS); date <= end; date = new Date(date.getTime() + DAY_MS)) {
    add(date, 'everyday', daily);
  }

  // ── Goal savings: save per payday, on each payday ─────────────────
  // Only goals counted in the reserve on that payday, up to the goal date and
  // never more than what is left to save.
  for (const goal of input.goals) {
    const perPayday = savePerPayday(goal, today, input.pay);
    if (perPayday.lte(0)) continue;
    let remaining = remainingFor(goal);
    if (paydaysLeftForGoal(goal, today, input.pay) === 0) {
      // The goal date has passed: what is left is due now.
      if (countsInReserve(goal, today)) add(today, 'goals', remaining);
      continue;
    }
    for (const date of paydays) {
      if (remaining.lte(0)) break;
      if (goal.targetDate && date > toDay(goal.targetDate)) break;
      if (!countsInReserve(goal, date)) continue;
      const amount = Decimal.min(perPayday, remaining);
      remaining = remaining.minus(amount);
      add(date, 'goals', amount);
    }
  }

  // ── The purchase being considered ────────────────────────────────
  const installmentDates: Date[] = [];
  if (input.installment) {
    const firstOn = toDay(input.installment.firstPaymentOn);
    for (let i = 0; i < input.installment.count; i += 1) {
      const date = addMonthsClamped(firstOn, i, firstOn.getUTCDate());
      installmentDates.push(date);
      add(date, 'installment', input.installment.monthly);
    }
  }
  if (input.purchase) add(toDay(input.purchase.date), 'purchase', input.purchase.amount);

  // ── Walk the days. Money in comes before money out on each day. ──
  events.sort(
    (a, b) => a.date.getTime() - b.date.getTime()
      || Number(b.kind === 'income') - Number(a.kind === 'income'),
  );

  const emptyTotals = (): Record<EventKind, Decimal> => ({
    income: zero(),
    everyday: zero(),
    bills: zero(),
    loans: zero(),
    goals: zero(),
    planned: zero(),
    installment: zero(),
    purchase: zero(),
  });

  let balance = input.startingBalance;
  let lowest = { balance, date: today };
  let firstShortfall: Date | null = balance.lt(0) ? today : null;
  const paymentBalances = new Map<string, Decimal>();
  const months = [] as {
    key: string;
    opening: Decimal;
    closing: Decimal;
    lowest: Decimal;
    lowestOn: Date;
    totals: Record<EventKind, Decimal>;
    paydays: Date[];
  }[];

  let index = 0;
  for (let offset = 0; offset <= input.months; offset += 1) {
    const first = utcDay(today.getUTCFullYear(), today.getUTCMonth() + offset, 1);
    const key = monthKey(first);
    const month = {
      key,
      opening: balance,
      closing: balance,
      lowest: balance,
      lowestOn: offset === 0 ? today : first,
      totals: emptyTotals(),
      paydays: paydays.filter((d) => monthKey(d) === key),
    };

    while (index < events.length && monthKey(events[index].date) === key) {
      // A day is judged after everything on it has happened.
      const date = events[index].date;
      while (index < events.length && events[index].date.getTime() === date.getTime()) {
        const event = events[index];
        balance = event.kind === 'income' ? balance.plus(event.amount) : balance.minus(event.amount);
        month.totals[event.kind] = month.totals[event.kind].plus(event.amount);
        index += 1;
      }
      paymentBalances.set(iso(date), balance);
      if (balance.lt(month.lowest)) {
        month.lowest = balance;
        month.lowestOn = date;
      }
      if (balance.lt(lowest.balance)) lowest = { balance, date };
      if (balance.lt(0) && !firstShortfall) firstShortfall = date;
    }

    month.closing = balance;
    months.push(month);
  }

  const outgoing = (totals: Record<EventKind, Decimal>) =>
    totals.everyday
      .plus(totals.bills)
      .plus(totals.loans)
      .plus(totals.goals)
      .plus(totals.planned)
      .plus(totals.installment)
      .plus(totals.purchase);

  // ── This whole calendar month: what happened plus what is expected ─
  const current = months[0].totals;
  const savedThisMonth = input.goals.reduce((sum, g) => sum.plus(g.savedThisMonth), zero());
  // Pay from earlier paydays is usually already in the wallet without being
  // recorded, for example in the starting balance of a new account.
  const unrecordedPay = hasPay
    ? Decimal.max(
        0,
        paycheck
          .times(paydaysEarlierThisMonth(today, input.pay, input.paidToday))
          .minus(input.thisMonth.payReceived),
      )
    : zero();
  const monthSummary = {
    income: input.thisMonth.incomeReceived.plus(unrecordedPay).plus(current.income),
    everyday: input.thisMonth.everydaySpent.plus(current.everyday),
    planned: current.planned.plus(current.purchase),
    bills: input.thisMonth.billsPaid.plus(current.bills),
    loans: input.thisMonth.loansPaid.plus(current.loans).plus(current.installment),
    goals: savedThisMonth.plus(current.goals),
  };
  const expenses = monthSummary.everyday.plus(monthSummary.planned);
  const obligations = monthSummary.bills.plus(monthSummary.loans).plus(monthSummary.goals);

  const upcomingPayday = paydays.find((d) => d > today) ?? null;

  return {
    asOf: iso(today),
    startingBalance: money(input.startingBalance),
    nextPayday: upcomingPayday ? { date: iso(upcomingPayday), amount: money(paycheck) } : null,
    months: months.map((m, i) => ({
      month: m.key,
      isRestOfMonth: i === 0,
      openingBalance: money(m.opening),
      income: money(m.totals.income),
      paydays: m.paydays.map(iso),
      everydaySpending: money(m.totals.everyday),
      bills: money(m.totals.bills),
      loans: money(m.totals.loans),
      goalSavings: money(m.totals.goals),
      plannedExpenses: money(m.totals.planned),
      installment: money(m.totals.installment),
      purchase: money(m.totals.purchase),
      leftOver: money(m.totals.income.minus(outgoing(m.totals))),
      closingBalance: money(m.closing),
      lowestBalance: money(m.lowest),
      lowestOn: iso(m.lowestOn),
    })),
    lowest: { balance: money(lowest.balance), date: iso(lowest.date) },
    firstShortfallOn: firstShortfall ? iso(firstShortfall) : null,
    thisMonth: {
      month: thisMonthKey,
      income: money(monthSummary.income),
      unrecordedPay: money(unrecordedPay),
      expenses: {
        everyday: money(monthSummary.everyday),
        planned: money(monthSummary.planned),
        total: money(expenses),
      },
      obligations: {
        bills: money(monthSummary.bills),
        loans: money(monthSummary.loans),
        goalSavings: money(monthSummary.goals),
        total: money(obligations),
      },
      moneyLeft: money(monthSummary.income.minus(expenses).minus(obligations)),
    },
    // Each installment payment, the payday that comes before it, and the money
    // left on that day after everything due has been paid.
    installmentPayments: installmentDates
      .filter((date) => date >= today && date <= end)
      .map((date, i) => {
        const before = [...paydays].reverse().find((d) => d <= date) ?? null;
        const after = paymentBalances.get(iso(date)) ?? input.startingBalance;
        return {
          number: i + 1,
          date: iso(date),
          amount: money(input.installment!.monthly),
          paydayBefore: before ? iso(before) : null,
          balanceAfter: money(after),
          isCovered: after.gte(0),
        };
      }),
    assumptions: {
      hasPay,
      paycheck: money(paycheck),
      everydaySpendingDaily: money(input.everyday.daily),
      // A monthly figure is the daily average × the days in this month.
      everydaySpendingMonthly: money(input.everyday.daily.times(daysInMonthOf(today))),
      everydayBasis: input.everyday.recordedDays === 0
        ? 'none'
        : input.everyday.recordedDays < 14 ? 'recent' : 'history',
      everydayHistoryDays: input.everyday.days,
      everydayRecordedDays: input.everyday.recordedDays,
    },
  };
}

export type Projection = ReturnType<typeof computeProjection>;
