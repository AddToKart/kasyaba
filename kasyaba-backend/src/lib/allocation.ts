/**
 * The split of the monthly pay into parts ("buckets"), and what is left in each.
 *
 * Rules:
 * - Every pay is split by the plan in effect on its payday.
 * - Unpaid bills due before the next payday are set aside in Bills (the `needs`
 *   kind) first. The `wants` kind is shown as Extras.
 * - Spending comes out of the part its category is tagged to.
 * - Goals are paid from Savings.
 * - What is not spent stays in its part until the user moves it.
 *
 * Dates are calendar days held at midnight UTC.
 */
import Decimal from 'decimal.js';

const DAY_MS = 86_400_000;

export const BUCKET_KINDS = ['needs', 'savings', 'wants', 'custom'] as const;
export type BucketKind = (typeof BUCKET_KINDS)[number];

export interface Bucket {
  key: string;
  name: string;
  kind: BucketKind;
  percent: number;
  categoryIds: string[];
  /** The user's own note, such as the bank their savings sit in. */
  note?: string;
}

export interface Plan {
  effectiveFrom: Date;
  monthlyIncome: Decimal;
  payday: number;
  buckets: Bucket[];
}

export interface PayEntry {
  amount: Decimal;
  payPeriod: Date | null;
  bucketKey: string | null;
}

export interface Spend {
  amount: Decimal;
  spentAt: Date;
  bucketKey: string;
  categoryId: string;
  categoryName: string;
  isBill: boolean;
}

export interface Move {
  fromKey: string;
  toKey: string;
  amount: Decimal;
  reason: string;
  payBack: boolean;
  settled: boolean;
}

export interface LedgerInput {
  today: Date;
  /** Oldest first. At least one. */
  plans: Plan[];
  /** The day the split was first set up. */
  trackingStart: Date;
  incomes: PayEntry[];
  spends: Spend[];
  moves: Move[];
  /** bucketKey is set for a bill paid from a part other than Needs. */
  unpaidBills: { amount: Decimal; dueDate: Date; bucketKey?: string | null }[];
}

const ZERO = new Decimal(0);

const sum = (values: Decimal[]) => values.reduce((a, b) => a.plus(b), ZERO);

function utcDay(year: number, month: number, date: number): Date {
  return new Date(Date.UTC(year, month, date));
}

/** The payday in a month; a day past month-end becomes its last day. */
function paydayIn(year: number, month: number, payday: number): Date {
  const last = utcDay(year, month + 1, 0).getUTCDate();
  return utcDay(year, month, Math.min(payday, last));
}

/** The pay period `today` falls in: from the last payday up to the next one. */
export function payPeriod(today: Date, payday: number): { start: Date; end: Date } {
  const year = today.getUTCFullYear();
  const month = today.getUTCMonth();
  const thisMonth = paydayIn(year, month, payday);
  return thisMonth.getTime() <= today.getTime()
    ? { start: thisMonth, end: paydayIn(year, month + 1, payday) }
    : { start: paydayIn(year, month - 1, payday), end: thisMonth };
}

/** The latest plan that had started by `day`, else the first one. */
export function planOn(plans: Plan[], day: Date): Plan {
  let chosen = plans[0];
  for (const plan of plans) {
    if (plan.effectiveFrom.getTime() <= day.getTime()) chosen = plan;
  }
  return chosen;
}

/**
 * The pay cut into its parts, to the centavo. Each part is rounded down and
 * what is left over from rounding goes to Savings, so the parts add up exactly.
 */
export function splitPay(
  amount: Decimal,
  buckets: Bucket[],
  plannedPay?: Decimal,
): Map<string, Decimal> {
  const needs = buckets.find((b) => b.kind === 'needs');
  if (plannedPay && needs && !amount.equals(plannedPay)) {
    return splitDifferentPay(amount, buckets, needs, plannedPay);
  }
  const parts = new Map<string, Decimal>();
  for (const bucket of buckets) {
    parts.set(
      bucket.key,
      amount.mul(bucket.percent).div(100).toDecimalPlaces(2, Decimal.ROUND_DOWN),
    );
  }
  const spare = amount.minus(sum([...parts.values()]));
  const savings = buckets.find((b) => b.kind === 'savings') ?? buckets[0];
  parts.set(savings.key, parts.get(savings.key)!.plus(spare));
  return parts;
}

/**
 * A pay that is not the planned amount. The bills are a fixed peso amount (what
 * the planned pay gives the Recurring bills part), so they come first, up to
 * the pay. What is left is shared by the other parts in proportion to their
 * percents; with none to share it, it all goes to Savings.
 */
function splitDifferentPay(
  amount: Decimal,
  buckets: Bucket[],
  needs: Bucket,
  plannedPay: Decimal,
): Map<string, Decimal> {
  const planned = plannedPay.mul(needs.percent).div(100).toDecimalPlaces(2, Decimal.ROUND_DOWN);
  const bills = Decimal.min(amount, planned);
  const rest = amount.minus(bills);
  const others = buckets.filter((b) => b !== needs);
  const weight = others.reduce((total, b) => total.plus(b.percent), ZERO);

  const parts = new Map<string, Decimal>([[needs.key, bills]]);
  for (const bucket of others) {
    parts.set(
      bucket.key,
      weight.gt(0)
        ? rest.mul(bucket.percent).div(weight).toDecimalPlaces(2, Decimal.ROUND_DOWN)
        : ZERO,
    );
  }
  const spare = amount.minus(sum([...parts.values()]));
  const savings = buckets.find((b) => b.kind === 'savings') ?? buckets[0];
  parts.set(savings.key, parts.get(savings.key)!.plus(spare));
  return parts;
}

/** Where a category's spending comes from when it has no tag of its own. */
// Bills holds only what the listed bills take, so food and fare come from Extras.
const NEEDS_CATEGORIES = new Set(['utilities', 'rent', 'amortization']);

export function bucketForCategory(plan: Plan, categoryId: string, categoryName: string): string {
  const tagged = plan.buckets.find((b) => b.categoryIds.includes(categoryId));
  if (tagged) return tagged.key;
  const needs = plan.buckets.find((b) => b.kind === 'needs')!;
  const wants = plan.buckets.find((b) => b.kind === 'wants');
  if (NEEDS_CATEGORIES.has(categoryName.trim().toLowerCase())) return needs.key;
  return (wants ?? needs).key;
}

export function computeLedger(input: LedgerInput) {
  const { today, plans } = input;
  const plan = planOn(plans, today);
  const pending = plans.find((p) => p.effectiveFrom.getTime() > today.getTime()) ?? null;
  const period = payPeriod(today, plan.payday);

  const keys = new Set(plan.buckets.map((b) => b.key));
  const needsKey = plan.buckets.find((b) => b.kind === 'needs')!.key;
  const savingsKey = plan.buckets.find((b) => b.kind === 'savings')!.key;
  // Money in a part that has since been removed counts in Extras.
  const fallback = plan.buckets.find((b) => b.kind === 'wants')?.key ?? savingsKey;
  const known = (key: string) => (keys.has(key) ? key : fallback);

  const balance = new Map<string, Decimal>(plan.buckets.map((b) => [b.key, ZERO]));
  const add = (key: string, amount: Decimal) =>
    balance.set(known(key), balance.get(known(key))!.plus(amount));

  for (const income of input.incomes) {
    if (income.payPeriod) {
      const paidPlan = planOn(plans, income.payPeriod);
      // Bills are reminders and hold no fixed amount, so a pay of any size is
      // cut by the percents.
      for (const [key, part] of splitPay(income.amount, paidPlan.buckets)) {
        add(key, part);
      }
    } else if (income.bucketKey) {
      add(income.bucketKey, income.amount);
    }
  }
  for (const spend of input.spends) add(spend.bucketKey, spend.amount.neg());
  for (const move of input.moves) {
    add(move.fromKey, move.amount.neg());
    add(move.toKey, move.amount);
  }

  const dueBills = input.unpaidBills.filter((bill) => bill.dueDate.getTime() < period.end.getTime());

  const inPeriod = (d: Date) =>
    d.getTime() >= period.start.getTime() && d.getTime() < period.end.getTime();
  const periodSpends = input.spends.filter((s) => inPeriod(s.spentAt));
  const everyday = periodSpends.filter((s) => !s.isBill && known(s.bucketKey) !== savingsKey);

  const buckets = plan.buckets.map((bucket) => {
    const held = sum(
      dueBills
        .filter((bill) => (bill.bucketKey && keys.has(bill.bucketKey) ? bill.bucketKey : needsKey) === bucket.key)
        .map((bill) => bill.amount),
    );
    return {
      key: bucket.key,
      name: bucket.name,
      kind: bucket.kind,
      percent: bucket.percent,
      categoryIds: bucket.categoryIds,
      note: bucket.note,
      amount: splitPay(plan.monthlyIncome, plan.buckets).get(bucket.key)!,
      balance: balance.get(bucket.key)!,
      reserved: held,
      left: balance.get(bucket.key)!.minus(held),
      spent: sum(periodSpends.filter((s) => known(s.bucketKey) === bucket.key).map((s) => s.amount)),
    };
  });

  // What can be spent until payday is the Personal spending part alone. A split
  // saved without one counts everything but Savings.
  const wantsKey = plan.buckets.find((b) => b.kind === 'wants')?.key;
  const isSpending = (key: string) => (wantsKey ? key === wantsKey : key !== savingsKey);
  const spendable = Decimal.max(
    ZERO,
    sum(buckets.filter((b) => isSpending(b.key)).map((b) => b.left)),
  );
  const personal = everyday.filter((s) => isSpending(known(s.bucketKey)));
  const spentToday = sum(
    personal.filter((s) => s.spentAt.getTime() === today.getTime()).map((s) => s.amount),
  );
  const daysLeft = Math.max(1, Math.round((period.end.getTime() - today.getTime()) / DAY_MS));
  // What is left, shared over the days up to payday. Today counts as one.
  const perDay = spendable.div(daysLeft).toDecimalPlaces(2, Decimal.ROUND_DOWN);

  // How fast money is going, from the days actually tracked this period. Today
  // counts, because what was spent today is in the total.
  const firstSpend = Math.min(...everyday.map((s) => s.spentAt.getTime()));
  const paceStart = Math.max(period.start.getTime(), Math.min(input.trackingStart.getTime(), firstSpend));
  const daysElapsed = Math.max(1, Math.round((today.getTime() - paceStart) / DAY_MS) + 1);
  const spentThisPeriod = sum(everyday.map((s) => s.amount));
  const personalSpent = sum(personal.map((s) => s.amount));
  const pace = personalSpent.div(daysElapsed).toDecimalPlaces(2, Decimal.ROUND_DOWN);
  let runsOutOn: Date | null = null;
  if (daysElapsed >= 3 && pace.gt(0) && spendable.gt(0)) {
    // From the unrounded pace, so a rounded centavo cannot move the date.
    const days = spendable.mul(daysElapsed).div(personalSpent).floor().toNumber();
    if (today.getTime() + days * DAY_MS < period.end.getTime()) {
      runsOutOn = new Date(today.getTime() + days * DAY_MS);
    }
  }

  const categories = new Map<string, { categoryId: string; name: string; total: Decimal }>();
  for (const spend of everyday) {
    const row = categories.get(spend.categoryId) ?? {
      categoryId: spend.categoryId,
      name: spend.categoryName,
      total: ZERO,
    };
    row.total = row.total.plus(spend.amount);
    categories.set(spend.categoryId, row);
  }

  const owed = input.moves.filter(
    (m) => m.reason === 'cover' && !m.settled && known(m.fromKey) === savingsKey,
  );
  // Which parts would give it back.
  const owedByPart: Record<string, Decimal> = {};
  for (const m of owed) owedByPart[known(m.toKey)] = (owedByPart[known(m.toKey)] ?? ZERO).plus(m.amount);

  return {
    plan,
    pending,
    period,
    daysLeft,
    buckets,
    spendable,
    spentToday,
    perDay,
    spentThisPeriod,
    pace,
    runsOutOn,
    spentByCategory: [...categories.values()].sort((a, b) => b.total.cmp(a.total)),
    owedToSavings: sum(owed.map((m) => m.amount)),
    owedByPart,
    payBackOn: owed.some((m) => m.payBack),
    payBackAmount: sum(owed.filter((m) => m.payBack).map((m) => m.amount)),
  };
}

export type Ledger = ReturnType<typeof computeLedger>;
