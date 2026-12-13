import { describe, expect, it } from 'vitest';
import Decimal from 'decimal.js';
import {
  Bucket,
  LedgerInput,
  Plan,
  bucketForCategory,
  computeLedger,
  payPeriod,
  splitPay,
} from './allocation';

const day = (iso: string) => new Date(`${iso}T00:00:00Z`);
const money = (n: number | string) => new Decimal(n);

const buckets: Bucket[] = [
  { key: 'needs', name: 'Needs', kind: 'needs', percent: 65, categoryIds: [] },
  { key: 'savings', name: 'Savings', kind: 'savings', percent: 25, categoryIds: [] },
  { key: 'wants', name: 'Wants', kind: 'wants', percent: 10, categoryIds: ['c-food'] },
];

const plan: Plan = {
  effectiveFrom: day('2026-11-30'),
  monthlyIncome: money(100000),
  payday: 30,
  buckets,
};

function spend(amount: number, iso: string, extra: Partial<LedgerInput['spends'][number]> = {}) {
  return {
    amount: money(amount),
    spentAt: day(iso),
    bucketKey: 'wants',
    categoryId: 'c-food',
    categoryName: 'Food',
    isBill: false,
    ...extra,
  };
}

function input(overrides: Partial<LedgerInput> = {}): LedgerInput {
  return {
    today: day('2026-12-18'),
    plans: [plan],
    trackingStart: day('2026-11-30'),
    incomes: [{ amount: money(100000), payPeriod: day('2026-11-30'), bucketKey: null }],
    spends: [],
    moves: [],
    unpaidBills: [],
    ...overrides,
  };
}

const part = (ledger: ReturnType<typeof computeLedger>, key: string) =>
  ledger.buckets.find((b) => b.key === key)!;

describe('payPeriod', () => {
  it('runs from the last payday up to the next one', () => {
    expect(payPeriod(day('2026-12-18'), 30)).toEqual({ start: day('2026-11-30'), end: day('2026-12-30') });
    expect(payPeriod(day('2026-12-30'), 30)).toEqual({ start: day('2026-12-30'), end: day('2027-01-30') });
  });

  it('uses the last day of a short month', () => {
    expect(payPeriod(day('2027-03-01'), 30)).toEqual({ start: day('2027-02-28'), end: day('2027-03-30') });
  });
});

describe('splitPay', () => {
  it('adds up to the pay exactly, with spare centavos in Savings', () => {
    const thirds: Bucket[] = [
      { ...buckets[0], percent: 33.33 },
      { ...buckets[1], percent: 33.34 },
      { ...buckets[2], percent: 33.33 },
    ];
    const parts = splitPay(money('100.01'), thirds);
    expect([...parts.values()].reduce((a, b) => a.plus(b)).toFixed(2)).toBe('100.01');
    expect(parts.get('needs')!.toFixed(2)).toBe('33.33');
  });

  it('gives bills exactly what they cost: 24.69134% of 50,000 is 12,345.67', () => {
    const split: Bucket[] = [
      { ...buckets[0], percent: 24.69134 },
      { ...buckets[1], percent: 75.3 },
      { ...buckets[2], percent: 0 },
    ];
    const parts = splitPay(money('50000.00'), split);
    expect(parts.get('needs')!.toFixed(2)).toBe('12345.67');
    // The 0.00866% not placed (4.33) goes to Savings; the parts add up to the pay.
    expect(parts.get('savings')!.toFixed(2)).toBe('37654.33');
    expect([...parts.values()].reduce((a, b) => a.plus(b)).toFixed(2)).toBe('50000.00');
  });
});

describe('splitPay when the pay is not the planned pay (bills first)', () => {
  const planned = money(100000);
  const at = (parts: Map<string, Decimal>, key: string) => parts.get(key)!.toFixed(2);
  const total = (parts: Map<string, Decimal>) =>
    [...parts.values()].reduce((a, b) => a.plus(b)).toFixed(2);

  it('is the planned split when the pay is the planned pay', () => {
    const parts = splitPay(planned, buckets, planned);
    expect([at(parts, 'needs'), at(parts, 'savings'), at(parts, 'wants')]).toEqual([
      '65000.00',
      '25000.00',
      '10000.00',
    ]);
  });

  it('keeps bills at their peso amount and shares the extra of a bigger pay', () => {
    const parts = splitPay(money(120000), buckets, planned);
    expect(at(parts, 'needs')).toBe('65000.00');
    // 55,000 shared 25 : 10; the spare centavo goes to Savings.
    expect(at(parts, 'wants')).toBe('15714.28');
    expect(at(parts, 'savings')).toBe('39285.72');
    expect(total(parts)).toBe('120000.00');
  });

  it('pays the bills in full first when the pay is smaller', () => {
    const parts = splitPay(money(80000), buckets, planned);
    expect(at(parts, 'needs')).toBe('65000.00');
    expect(at(parts, 'wants')).toBe('4285.71');
    expect(at(parts, 'savings')).toBe('10714.29');
    expect(total(parts)).toBe('80000.00');
  });

  it('puts all of a pay below the bills into Bills', () => {
    const parts = splitPay(money(50000), buckets, planned);
    expect(at(parts, 'needs')).toBe('50000.00');
    expect(at(parts, 'savings')).toBe('0.00');
    expect(at(parts, 'wants')).toBe('0.00');
  });

  it('sends the extra to Savings when no other part has a percent', () => {
    const onlyBills: Bucket[] = [
      { ...buckets[0], percent: 100 },
      { ...buckets[1], percent: 0 },
      { ...buckets[2], percent: 0 },
    ];
    const parts = splitPay(money(120000), onlyBills, planned);
    expect(at(parts, 'needs')).toBe('100000.00');
    expect(at(parts, 'savings')).toBe('20000.00');
  });

  it('shares the extra with a custom part too', () => {
    const withCustom: Bucket[] = [
      { ...buckets[0], percent: 50 },
      { ...buckets[1], percent: 20 },
      { ...buckets[2], percent: 20 },
      { key: 'pet', name: 'Pets', kind: 'custom', percent: 10, categoryIds: [] },
    ];
    const parts = splitPay(money(70000), withCustom, planned);
    expect(at(parts, 'needs')).toBe('50000.00');
    expect(at(parts, 'savings')).toBe('8000.00');
    expect(at(parts, 'wants')).toBe('8000.00');
    expect(at(parts, 'pet')).toBe('4000.00');
  });

  it('always adds up to the pay, and bills never take more than planned or the pay', () => {
    let seed = 24681357;
    const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
    for (let i = 0; i < 3000; i++) {
      const plan = money(Math.floor(rnd() * 20_000_000) + 1).div(100);
      const pay = money(Math.floor(rnd() * 30_000_000) + 1).div(100);
      const a = Math.floor(rnd() * 10001);
      const b = Math.floor(rnd() * (10001 - a));
      const set: Bucket[] = [
        { ...buckets[0], percent: a / 100 },
        { ...buckets[1], percent: b / 100 },
        { ...buckets[2], percent: (10000 - a - b) / 100 },
      ];
      const parts = splitPay(pay, set, plan);
      expect(total(parts)).toBe(pay.toFixed(2));
      const billsPlanned = plan.mul(set[0].percent).div(100).toDecimalPlaces(2, Decimal.ROUND_DOWN);
      expect(parts.get('needs')!.lte(Decimal.min(pay, billsPlanned))).toBe(true);
      for (const value of parts.values()) expect(value.gte(0)).toBe(true);
    }
  });

  it('a bigger pay lifts only Savings and Personal spending in the ledger', () => {
    const ledger = computeLedger(
      input({ incomes: [{ amount: money(120000), payPeriod: day('2026-11-30'), bucketKey: null }] }),
    );
    expect(part(ledger, 'needs').balance.toFixed(2)).toBe('65000.00');
    expect(part(ledger, 'savings').balance.toFixed(2)).toBe('39285.72');
    expect(part(ledger, 'wants').balance.toFixed(2)).toBe('15714.28');
    // The plan's own figures are still those of the planned pay.
    expect(part(ledger, 'needs').amount.toFixed(2)).toBe('65000.00');
  });
});

describe('splitPay on many pays and percents', () => {
  it('always adds up to the pay to the centavo, and never gives a part more than its share', () => {
    let seed = 987654;
    const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
    for (let i = 0; i < 3000; i++) {
      const cents = Math.floor(rnd() * (i % 3 === 0 ? 1000 : 99_999_999)) + 1;
      const a = Math.floor(rnd() * 10001);
      const b = Math.floor(rnd() * (10001 - a));
      const set: Bucket[] = [
        { ...buckets[0], percent: a / 100 },
        { ...buckets[1], percent: b / 100 },
        { ...buckets[2], percent: (10000 - a - b) / 100 },
      ];
      const pay = money(cents).div(100);
      const parts = splitPay(pay, set);
      const total = [...parts.values()].reduce((x, y) => x.plus(y));
      expect(total.toFixed(2)).toBe(pay.toFixed(2));
      // Only Savings may hold more than its own share (the spare centavos).
      for (const bucket of [set[0], set[2]]) {
        const exact = pay.mul(bucket.percent).div(100);
        expect(parts.get(bucket.key)!.lte(exact)).toBe(true);
        expect(exact.minus(parts.get(bucket.key)!).lt('0.01')).toBe(true);
      }
    }
  });
});

describe('computeLedger, the designed example', () => {
  const bills = [17000, 40000, 5000, 2000, 1000];

  it('sets every unpaid bill aside before anything is spendable', () => {
    const ledger = computeLedger(
      input({ unpaidBills: bills.map((b) => ({ amount: money(b), dueDate: day('2026-12-20') })) }),
    );
    expect(part(ledger, 'needs').reserved.toFixed(2)).toBe('65000.00');
    expect(part(ledger, 'needs').left.toFixed(2)).toBe('0.00');
    expect(part(ledger, 'savings').left.toFixed(2)).toBe('25000.00');
    expect(ledger.spendable.toFixed(2)).toBe('10000.00');
  });

  it('paying a bill does not change what is left', () => {
    const ledger = computeLedger(
      input({
        spends: [spend(17000, '2026-12-05', { bucketKey: 'needs', isBill: true })],
        unpaidBills: bills.slice(1).map((b) => ({ amount: money(b), dueDate: day('2026-12-20') })),
      }),
    );
    expect(part(ledger, 'needs').left.toFixed(2)).toBe('0.00');
    expect(ledger.spentThisPeriod.toFixed(2)).toBe('0.00');
  });

  it('gives ₱100 a day and a run-out date of Dec 20', () => {
    const ledger = computeLedger(
      input({
        unpaidBills: [{ amount: money(65000), dueDate: day('2026-12-20') }],
        spends: [spend(8800, '2026-12-10')],
      }),
    );
    expect(ledger.spendable.toFixed(2)).toBe('1200.00');
    expect(ledger.daysLeft).toBe(12);
    expect(ledger.perDay.toFixed(2)).toBe('100.00');
    expect(ledger.pace.toFixed(2)).toBe('463.15');
    expect(ledger.runsOutOn).toEqual(day('2026-12-20'));
  });

  it('takes the shortfall from Savings and remembers it is owed', () => {
    const ledger = computeLedger(
      input({
        spends: [spend(10000, '2026-12-10'), spend(500, '2026-12-18')],
        moves: [
          { fromKey: 'savings', toKey: 'wants', amount: money(500), reason: 'cover', payBack: true, settled: false },
        ],
        unpaidBills: [{ amount: money(65000), dueDate: day('2026-12-20') }],
      }),
    );
    expect(part(ledger, 'wants').left.toFixed(2)).toBe('0.00');
    expect(part(ledger, 'savings').left.toFixed(2)).toBe('24500.00');
    expect(ledger.owedToSavings.toFixed(2)).toBe('500.00');
    expect(ledger.payBackAmount.toFixed(2)).toBe('500.00');
  });

  it('after paying back on the next pay: Savings 25,500 and Wants 9,500', () => {
    const ledger = computeLedger(
      input({
        today: day('2026-12-30'),
        incomes: [
          { amount: money(100000), payPeriod: day('2026-11-30'), bucketKey: null },
          { amount: money(100000), payPeriod: day('2026-12-30'), bucketKey: null },
        ],
        spends: [spend(10500, '2026-12-18'), spend(65000, '2026-12-20', { bucketKey: 'needs', isBill: true })],
        moves: [
          { fromKey: 'savings', toKey: 'wants', amount: money(500), reason: 'cover', payBack: true, settled: true },
          { fromKey: 'wants', toKey: 'savings', amount: money(500), reason: 'payback', payBack: true, settled: true },
        ],
      }),
    );
    // Savings carries last month's 25,000 plus this month's 25,000.
    expect(part(ledger, 'savings').balance.toFixed(2)).toBe('50000.00');
    expect(part(ledger, 'wants').left.toFixed(2)).toBe('9500.00');
    expect(ledger.owedToSavings.toFixed(2)).toBe('0.00');
  });

  it('keeps money put toward a goal in Savings, and takes a bought goal out of it', () => {
    // A deposit moves Personal spending into Savings; the goal only labels it.
    const saved = computeLedger(
      input({
        moves: [{ fromKey: 'wants', toKey: 'savings', amount: money(5000), reason: 'goal', payBack: false, settled: false }],
      }),
    );
    expect(part(saved, 'savings').left.toFixed(2)).toBe('30000.00');
    expect(part(saved, 'wants').left.toFixed(2)).toBe('5000.00');
    // Goal achieved is an expense from Savings, once.
    const bought = computeLedger(
      input({
        moves: [{ fromKey: 'wants', toKey: 'savings', amount: money(5000), reason: 'goal', payBack: false, settled: false }],
        spends: [spend(5000, '2026-12-10', { bucketKey: 'savings', categoryId: 'c-goal', categoryName: 'Goal' })],
      }),
    );
    expect(part(bought, 'savings').left.toFixed(2)).toBe('25000.00');
    expect(part(bought, 'wants').left.toFixed(2)).toBe('5000.00');
  });

  it('counts nothing until the pay is confirmed', () => {
    const ledger = computeLedger(input({ incomes: [] }));
    expect(ledger.spendable.toFixed(2)).toBe('0.00');
    expect(part(ledger, 'needs').amount.toFixed(2)).toBe('65000.00');
  });

  it('puts other money in the part chosen for it', () => {
    const ledger = computeLedger(
      input({
        incomes: [
          { amount: money(100000), payPeriod: day('2026-11-30'), bucketKey: null },
          { amount: money(2000), payPeriod: null, bucketKey: 'savings' },
          // Recorded before setup: not part of the split.
          { amount: money(999), payPeriod: null, bucketKey: null },
        ],
      }),
    );
    expect(part(ledger, 'savings').left.toFixed(2)).toBe('27000.00');
    // Only Personal spending: Recurring bills and Savings are not counted.
    expect(ledger.spendable.toFixed(2)).toBe('10000.00');
  });

  it('keeps spending from other parts out of the daily figures', () => {
    const ledger = computeLedger(
      input({
        unpaidBills: [{ amount: money(65000), dueDate: day('2026-12-20') }],
        spends: [
          spend(8800, '2026-12-10'),
          spend(5000, '2026-12-18', { bucketKey: 'needs' }),
        ],
      }),
    );
    expect(ledger.spendable.toFixed(2)).toBe('1200.00');
    expect(ledger.spentToday.toFixed(2)).toBe('0.00');
    expect(ledger.pace.toFixed(2)).toBe('463.15');
    expect(ledger.runsOutOn).toEqual(day('2026-12-20'));
    // Spending habits still shows everything.
    expect(ledger.spentThisPeriod.toFixed(2)).toBe('13800.00');
  });

  it('applies a split changed for the next payday only from that pay', () => {
    const next: Plan = {
      ...plan,
      effectiveFrom: day('2026-12-30'),
      buckets: [
        { ...buckets[0], percent: 66 },
        buckets[1],
        { ...buckets[2], percent: 9 },
      ],
    };
    const before = computeLedger(input({ plans: [plan, next] }));
    expect(part(before, 'wants').left.toFixed(2)).toBe('10000.00');
    expect(before.pending).toBe(next);

    const rightNow = computeLedger(input({ plans: [{ ...next, effectiveFrom: day('2026-11-30') }] }));
    expect(part(rightNow, 'wants').left.toFixed(2)).toBe('9000.00');
  });

  it('counts a removed part in Wants', () => {
    const ledger = computeLedger(
      input({ spends: [spend(100, '2026-12-10', { bucketKey: 'gone' })] }),
    );
    expect(part(ledger, 'wants').left.toFixed(2)).toBe('9900.00');
  });
});

describe('bucketForCategory', () => {
  it('follows the tag first, then the usual place', () => {
    expect(bucketForCategory(plan, 'c-food', 'Food')).toBe('wants');
    expect(bucketForCategory(plan, 'c-rent', 'Rent')).toBe('needs');
    expect(bucketForCategory(plan, 'c-shop', 'Shopping')).toBe('wants');
  });

  it('keeps only bill-like categories in Bills', () => {
    const untagged = { ...plan, buckets: plan.buckets.map((b) => ({ ...b, categoryIds: [] })) };
    for (const name of ['Rent', 'Utilities', 'Amortization']) {
      expect(bucketForCategory(untagged, 'x', name)).toBe('needs');
    }
    for (const name of ['Food', 'Transportation', 'Healthcare', 'Education']) {
      expect(bucketForCategory(untagged, 'x', name)).toBe('wants');
    }
  });
});

describe('docs/FORMULAS.md examples (sections 3 to 5)', () => {
  const ledger = computeLedger(
    input({
      spends: [
        spend(50000, '2026-12-05', { bucketKey: 'needs', isBill: true }),
        spend(8800, '2026-12-10'),
      ],
      unpaidBills: [{ amount: money(15000), dueDate: day('2026-12-25') }],
    }),
  );

  it('leaves nothing in Needs and 1,200 in Wants', () => {
    expect(part(ledger, 'needs').left.toNumber()).toBe(0);
    expect(part(ledger, 'wants').left.toNumber()).toBe(1200);
    expect(ledger.spendable.toNumber()).toBe(1200);
  });

  it('is 100 a day for 12 days, running out around Dec 20', () => {
    expect(ledger.daysLeft).toBe(12);
    expect(ledger.perDay.toNumber()).toBe(100);
    expect(ledger.pace.toNumber()).toBe(463.15);
    expect(ledger.runsOutOn).toEqual(day('2026-12-20'));
  });
});


describe('computeLedger, a pay that setup counted (installed Dec 29, payday the 30th)', () => {
  // Bills ₱12,345.67 are 24.69134% of ₱50,000; the rest is split 25 : 50.3.
  const split: Bucket[] = [
    { key: 'needs', name: 'Recurring bills', kind: 'needs', percent: 24.69134, categoryIds: [] },
    { key: 'savings', name: 'Savings', kind: 'savings', percent: 25, categoryIds: [] },
    { key: 'wants', name: 'Personal spending', kind: 'wants', percent: 50.3, categoryIds: [] },
  ];
  const installed: Plan = {
    effectiveFrom: day('2026-11-30'),
    monthlyIncome: money(50000),
    payday: 30,
    buckets: split,
  };
  const setupPay = { amount: money(50000), payPeriod: day('2026-11-30'), bucketKey: null };
  const rent = { amount: money('12345.67'), dueDate: day('2027-01-01') };

  it('counts the whole monthly pay at once, split to the centavo', () => {
    const ledger = computeLedger({
      today: day('2026-12-29'),
      plans: [installed],
      trackingStart: day('2026-12-29'),
      incomes: [setupPay],
      spends: [],
      moves: [],
      unpaidBills: [rent],
    });
    expect(ledger.period).toEqual({ start: day('2026-11-30'), end: day('2026-12-30') });
    expect(part(ledger, 'needs').balance.toFixed(2)).toBe('12345.67');
    // 25% is 12,500.00, plus the 4.33 the percents leave unplaced (99.99134%).
    expect(part(ledger, 'savings').balance.toFixed(2)).toBe('12504.33');
    expect(part(ledger, 'wants').balance.toFixed(2)).toBe('25150.00');
    const total = ledger.buckets.reduce((a, b) => a.plus(b.balance), money(0));
    expect(total.toFixed(2)).toBe('50000.00');
    // The Jan 1 bill belongs to the next period, so nothing is held yet.
    expect(part(ledger, 'needs').reserved.toFixed(2)).toBe('0.00');
  });

  it('a salary added on the 30th is a new period: its own pay, bills held, nothing counted twice', () => {
    const ledger = computeLedger({
      today: day('2026-12-30'),
      plans: [installed],
      trackingStart: day('2026-12-29'),
      incomes: [setupPay, { amount: money(50000), payPeriod: day('2026-12-30'), bucketKey: null }],
      spends: [],
      moves: [],
      unpaidBills: [rent],
    });
    expect(ledger.period.start).toEqual(day('2026-12-30'));
    const total = ledger.buckets.reduce((a, b) => a.plus(b.balance), money(0));
    expect(total.toFixed(2)).toBe('100000.00');
    expect(part(ledger, 'needs').reserved.toFixed(2)).toBe('12345.67');
    // What was already there for bills stays; the rent is held against it.
    expect(part(ledger, 'needs').left.toFixed(2)).toBe('12345.67');
  });

  it('before the next salary is added a new period shows what was left, not a made-up pay', () => {
    const ledger = computeLedger({
      today: day('2026-12-30'),
      plans: [installed],
      trackingStart: day('2026-12-29'),
      incomes: [setupPay],
      spends: [],
      moves: [],
      unpaidBills: [rent],
    });
    const total = ledger.buckets.reduce((a, b) => a.plus(b.balance), money(0));
    expect(total.toFixed(2)).toBe('50000.00');
    // The rent is now due this period and held out of Bills.
    expect(part(ledger, 'needs').left.toFixed(2)).toBe('0.00');
  });

  it('bills over the pay: Bills takes the whole pay and shows what is short', () => {
    const allBills: Bucket[] = [
      { key: 'needs', name: 'Recurring bills', kind: 'needs', percent: 100, categoryIds: [] },
      { key: 'savings', name: 'Savings', kind: 'savings', percent: 0, categoryIds: [] },
      { key: 'wants', name: 'Personal spending', kind: 'wants', percent: 0, categoryIds: [] },
    ];
    const ledger = computeLedger({
      today: day('2026-12-29'),
      plans: [{ ...installed, buckets: allBills }],
      trackingStart: day('2026-12-29'),
      incomes: [setupPay],
      spends: [],
      moves: [],
      unpaidBills: [{ amount: money(60000), dueDate: day('2026-12-29') }],
    });
    expect(part(ledger, 'needs').balance.toFixed(2)).toBe('50000.00');
    expect(part(ledger, 'needs').left.toFixed(2)).toBe('-10000.00');
    expect(part(ledger, 'wants').balance.toFixed(2)).toBe('0.00');
    expect(ledger.spendable.toFixed(2)).toBe('0.00');
    expect(ledger.perDay.toFixed(2)).toBe('0.00');
  });
});
