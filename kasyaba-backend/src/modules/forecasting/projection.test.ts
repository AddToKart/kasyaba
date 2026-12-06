import Decimal from 'decimal.js';
import {
  addMonthsClamped,
  billDatesBetween,
  computeProjection,
  paydaysBetween,
  type ProjectionInput,
  type RecurringBill,
} from './projection';

const day = (text: string) => new Date(`${text}T00:00:00Z`);
const d = (value: number | string) => new Decimal(value);
const iso = (date: Date) => date.toISOString().slice(0, 10);

const bill = (over: Partial<RecurringBill> = {}): RecurringBill => ({
  id: 'rent',
  name: 'Rent',
  amount: d(5000),
  recurrence: 'monthly',
  startsOn: day('2026-11-20'),
  isLoan: false,
  ...over,
});

const input = (over: Partial<ProjectionInput> = {}): ProjectionInput => ({
  today: day('2026-11-10'),
  months: 12,
  startingBalance: d(10000),
  // Pay per payout, as entered: ₱15,000 every 15th and 30th.
  payPerPayout: d(15000),
  pay: { paydayFrequency: 'semi-monthly', paydaySchedule: '15th & 30th' },
  paidToday: false,
  everyday: { daily: d(0), days: 0, recordedDays: 0 },
  plannedIncome: [],
  plannedExpenses: [],
  recurring: [],
  billRecords: [],
  goals: [],
  thisMonth: { incomeReceived: d(0), payReceived: d(0), everydaySpent: d(0), billsPaid: d(0), loansPaid: d(0) },
  ...over,
});

describe('a saved payment plan', () => {
  // The app shows the installment dates, then saves one bill that starts on the
  // first of them and ends on the last. Both must fall on the same days.
  it.each(['2026-11-20', '2026-12-31', '2027-01-29', '2027-01-31'])(
    'falls on the days that were forecast, starting %s',
    (first) => {
      const count = 6;
      const forecast = computeProjection(
        input({
          today: day('2026-11-20'),
          installment: { monthly: d(1000), count, firstPaymentOn: day(first) },
        }),
      ).installmentPayments.map((p) => p.date);
      const saved = billDatesBetween(
        bill({
          startsOn: day(first),
          dayOfMonth: day(first).getUTCDate(),
          endsOn: addMonthsClamped(day(first), count - 1),
        }),
        day('2026-11-20'),
        day('2027-12-31'),
      ).map(iso);

      expect(forecast).toHaveLength(count);
      expect(saved).toEqual(forecast);
    },
  );
});

describe('billDatesBetween', () => {
  const dates = (b: RecurringBill, from: string, to: string) =>
    billDatesBetween(b, day(from), day(to)).map(iso);

  it('repeats monthly on the same day, using the last day of short months', () => {
    expect(dates(bill({ startsOn: day('2027-01-31') }), '2027-01-01', '2027-04-30')).toEqual([
      '2027-01-31', '2027-02-28', '2027-03-31', '2027-04-30',
    ]);
  });

  it('stops after the last payment of a loan', () => {
    const loan = bill({ startsOn: day('2026-11-20'), endsOn: day('2027-01-20') });
    expect(dates(loan, '2026-11-01', '2027-12-31')).toEqual([
      '2026-11-20', '2026-12-20', '2027-01-20',
    ]);
  });

  it('keeps a fortnightly bill on its own weeks', () => {
    const b = bill({ recurrence: 'biweekly', startsOn: day('2026-11-02') });
    expect(dates(b, '2026-11-10', '2026-12-15')).toEqual(['2026-11-16', '2026-11-30', '2026-12-14']);
  });

  it('shows a one-time bill once', () => {
    const b = bill({ recurrence: 'none', startsOn: day('2026-12-05') });
    expect(dates(b, '2026-11-01', '2027-11-01')).toEqual(['2026-12-05']);
  });
});

describe('paydaysBetween', () => {
  const pay = { paydayFrequency: 'semi-monthly', paydaySchedule: '15th & 30th' };
  const between = (today: string, paidToday: boolean) =>
    paydaysBetween({ today: day(today), end: day('2026-12-31'), pay, paidToday }).map(iso);

  it('lists every payday still to come', () => {
    expect(between('2026-11-10', false)).toEqual([
      '2026-11-15', '2026-11-30', '2026-12-15', '2026-12-30',
    ]);
  });

  it('counts today only when the pay has not arrived', () => {
    expect(between('2026-11-15', false)[0]).toBe('2026-11-15');
    expect(between('2026-11-15', true)[0]).toBe('2026-11-30');
  });
});

describe('computeProjection', () => {
  it('shows the rest of this month and then 12 full months', () => {
    const result = computeProjection(input());
    expect(result.months).toHaveLength(13);
    expect(result.months[0]).toMatchObject({ month: '2026-11', isRestOfMonth: true });
    expect(result.months[12].month).toBe('2027-11');
    // Two paychecks in each full month.
    expect(result.months[1].income).toBe('30000.00');
    expect(result.months[1].paydays).toEqual(['2026-12-15', '2026-12-30']);
    expect(result.nextPayday).toEqual({ date: '2026-11-15', amount: '15000.00' });
  });

  it('carries each month into the next', () => {
    const result = computeProjection(
      input({ recurring: [bill()], everyday: { daily: d(200), days: 30, recordedDays: 30 } }),
    );
    for (let i = 1; i < result.months.length; i += 1) {
      expect(result.months[i].openingBalance).toBe(result.months[i - 1].closingBalance);
    }
    const december = result.months[1];
    expect(december.bills).toBe('5000.00');
    expect(Number(december.leftOver)).toBeCloseTo(
      30000 - 5000 - Number(december.everydaySpending), 1,
    );
  });

  it('finds the day money runs short before the next payday', () => {
    // 10,000 now, a 12,000 bill on the 12th, pay only on the 15th.
    const result = computeProjection(
      input({ recurring: [bill({ amount: d(12000), startsOn: day('2026-11-12'), recurrence: 'none' })] }),
    );
    expect(result.firstShortfallOn).toBe('2026-11-12');
    expect(result.lowest).toEqual({ balance: '-2000.00', date: '2026-11-12' });
    // The month still ends well, which a month-end figure alone would hide.
    expect(Number(result.months[0].closingBalance)).toBeGreaterThan(0);
  });

  it('lets pay arriving the same day cover that day\'s payment', () => {
    const result = computeProjection(
      input({ recurring: [bill({ amount: d(20000), startsOn: day('2026-11-15'), recurrence: 'none' })] }),
    );
    expect(result.firstShortfallOn).toBeNull();
  });

  it('does not count a bill twice or after it was paid', () => {
    const result = computeProjection(
      input({
        months: 1,
        recurring: [bill()],
        billRecords: [
          { templateId: 'rent', name: 'Rent', amount: d(5000), dueDate: day('2026-11-20'), status: 'paid', isLoan: false },
          { templateId: 'rent', name: 'Rent', amount: d(5200), dueDate: day('2026-12-20'), status: 'upcoming', isLoan: false },
        ],
      }),
    );
    expect(result.months[0].bills).toBe('0.00');
    expect(result.months[1].bills).toBe('5200.00');
  });

  it('counts an overdue bill from today', () => {
    const result = computeProjection(
      input({
        billRecords: [
          { templateId: null, name: 'Water', amount: d(400), dueDate: day('2026-11-01'), status: 'overdue', isLoan: false },
        ],
      }),
    );
    expect(result.months[0].bills).toBe('400.00');
    expect(result.months[0].lowestOn).toBe('2026-11-10');
  });

  it('keeps loan payments apart and ends them after the last one', () => {
    const result = computeProjection(
      input({
        recurring: [bill({ id: 'car', name: 'Car loan', amount: d(8000), isLoan: true, endsOn: day('2027-01-20') })],
      }),
    );
    expect(result.months.slice(0, 4).map((m) => m.loans)).toEqual(['8000.00', '8000.00', '8000.00', '0.00']);
    expect(result.months[1].bills).toBe('0.00');
  });

  it('lines each installment up with the payday before it', () => {
    const result = computeProjection(
      input({
        startingBalance: d(1000),
        installment: { monthly: d(4000), count: 3, firstPaymentOn: day('2026-11-10') },
      }),
    );
    expect(result.installmentPayments).toEqual([
      // Paid today out of 1,000, before any pay has arrived.
      { number: 1, date: '2026-11-10', amount: '4000.00', paydayBefore: null, balanceAfter: '-3000.00', isCovered: false },
      { number: 2, date: '2026-12-10', amount: '4000.00', paydayBefore: '2026-11-30', balanceAfter: '23000.00', isCovered: true },
      { number: 3, date: '2027-01-10', amount: '4000.00', paydayBefore: '2026-12-30', balanceAfter: '49000.00', isCovered: true },
    ]);
    expect(result.months[1].installment).toBe('4000.00');
  });

  it('sets goal savings aside until the goal is reached', () => {
    const result = computeProjection(
      input({
        // 3,000 over 4 paydays (Nov 15, Nov 30, Dec 15, Dec 30) is 750 each.
        goals: [{ target: d(3000), saved: d(0), savedThisMonth: d(0), targetDate: day('2027-01-09'), status: 'active' }],
      }),
    );
    expect(result.months.slice(0, 4).map((m) => m.goalSavings)).toEqual(['1500.00', '1500.00', '0.00', '0.00']);
  });

  it('leaves paused goals out and counts a skipped goal from its next payday', () => {
    const goal = { target: d(3000), saved: d(0), savedThisMonth: d(0), targetDate: day('2027-01-09') };
    const paused = computeProjection(input({ goals: [{ ...goal, status: 'paused' }] }));
    expect(paused.months.slice(0, 3).map((m) => m.goalSavings)).toEqual(['0.00', '0.00', '0.00']);
    const skipped = computeProjection(
      input({ goals: [{ ...goal, status: 'skip_this_payday', skipUntil: day('2026-11-30') }] }),
    );
    // Nov 15 is skipped; Nov 30, Dec 15 and Dec 30 get 750 each.
    expect(skipped.months.slice(0, 3).map((m) => m.goalSavings)).toEqual(['750.00', '1500.00', '0.00']);
  });

  it('does not count a planned salary on top of the paycheck', () => {
    const result = computeProjection(
      input({
        months: 1,
        plannedIncome: [
          { date: day('2026-12-15'), amount: d(15000), label: 'Salary' },
          { date: day('2026-12-16'), amount: d(2000), label: 'Side job' },
        ],
      }),
    );
    expect(result.months[1].income).toBe('32000.00');
  });

  it('works out what is left this month after expenses and obligations', () => {
    const result = computeProjection(
      input({
        everyday: { daily: d(0), days: 0, recordedDays: 0 },
        recurring: [bill(), bill({ id: 'car', name: 'Car loan', amount: d(3000), isLoan: true })],
        // 3,550 left over 4 paydays is 887.50, asked as 888 each; two are this month.
        goals: [{ target: d(3650), saved: d(100), savedThisMonth: d(100), targetDate: day('2027-01-09'), status: 'active' }],
        thisMonth: { incomeReceived: d(500), payReceived: d(0), everydaySpent: d(2000), billsPaid: d(700), loansPaid: d(0) },
      }),
    );
    // Income: 500 received + two paychecks of 15,000.
    expect(result.thisMonth.income).toBe('30500.00');
    expect(result.thisMonth.expenses.total).toBe('2000.00');
    expect(result.thisMonth.obligations).toMatchObject({ bills: '5700.00', loans: '3000.00' });
    // 100 already saved plus 888 on each of the two paydays left.
    expect(result.thisMonth.obligations.goalSavings).toBe('1876.00');
    const expected = 30500 - 2000 - 5700 - 3000 - 1876;
    expect(Number(result.thisMonth.moneyLeft)).toBeCloseTo(expected, 2);
  });

  it('counts the pay of earlier paydays once, recorded or not', () => {
    const month = (over: Partial<ProjectionInput['thisMonth']>) =>
      computeProjection(
        input({
          today: day('2026-11-29'),
          thisMonth: {
            incomeReceived: d(0), payReceived: d(0), everydaySpent: d(0),
            billsPaid: d(0), loansPaid: d(0), ...over,
          },
        }),
      ).thisMonth;

    // The 15th has passed and the 30th is coming: a full month of pay.
    expect(month({})).toMatchObject({ income: '30000.00', unrecordedPay: '15000.00' });
    // Recorded, it is not added again.
    expect(month({ incomeReceived: d(15000), payReceived: d(15000) }))
      .toMatchObject({ income: '30000.00', unrecordedPay: '0.00' });
    // Other income comes on top of the pay.
    expect(month({ incomeReceived: d(2000) }).income).toBe('32000.00');
  });

  it('does not change balances for pay it assumes arrived', () => {
    const result = computeProjection(input({ today: day('2026-11-29') }));
    expect(result.startingBalance).toBe('10000.00');
    expect(result.months[0].income).toBe('15000.00');
  });

  it('still works for someone without regular pay', () => {
    const result = computeProjection(input({ payPerPayout: d(0), recurring: [bill()] }));
    expect(result.assumptions.hasPay).toBe(false);
    expect(result.nextPayday).toBeNull();
    expect(result.months[1].income).toBe('0.00');
    expect(result.firstShortfallOn).toBe('2027-01-20');
  });
});

describe('pay per payout', () => {
  it('adds the amount entered on every payday, so a month with three gets three', () => {
    // Plan test 7: ₱15,000 every 2 weeks from Nov 27, 2026. April 2027 has 3.
    const result = computeProjection(
      input({
        today: day('2026-12-05'),
        payPerPayout: d(15000),
        pay: { paydayFrequency: 'bi-weekly', paydaySchedule: 'from 2026-11-27' },
      }),
    );
    expect(result.months[0].paydays).toEqual(['2026-12-11', '2026-12-25']);
    const april = result.months.find((m) => m.month === '2027-04')!;
    expect(april.paydays).toEqual(['2027-04-02', '2027-04-16', '2027-04-30']);
    expect(april.income).toBe('45000.00');
  });

  it('spreads the 14 to 30 day average over the days after today', () => {
    const result = computeProjection(
      input({ today: day('2026-12-05'), everyday: { daily: d(500), days: 30, recordedDays: 60 } }),
    );
    // Dec 6 to Dec 31 is 26 days.
    expect(result.months[0].everydaySpending).toBe('13000.00');
    expect(result.assumptions.everydaySpendingDaily).toBe('500.00');
    expect(result.assumptions.everydaySpendingMonthly).toBe('15500.00');
  });
});
