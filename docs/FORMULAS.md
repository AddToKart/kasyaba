# KasyaBa? formulas, solved by hand

KasyaBa? is a manual financial tracker. Every number in the app is a sum, a
difference, or one division of numbers you can see on screen. There is no
guessing model. The examples below are also tests, so the app, the "How we
calculate" page in Profile, and this document cannot drift apart.

Amounts are shown to the centavo. The only rounding is at the end of a division
or a percent, at the centavo.

## How the money moves

| Where | What it does |
| --- | --- |
| Quick Setup | Your **estimated** monthly income and how you want to split it. It is a plan, not money you have. |
| Profile, My setup | Done **once**: replaces the estimate with the first actual salary. |
| Activity | You record every income and expense yourself. You choose the part for each peso of income. |
| Home | Shows what is in each part. It updates from what you record. |
| Goals | Savings goals. |
| Bills | Reminders of due dates only. Marking a bill paid moves no money. |

The three parts are fixed: **Recurring bills**, **Savings** and **Personal
spending**. Their percents must add up to exactly 100.

The examples use one person. Estimate ₱15,000, then an actual salary of
₱18,000 on the **30th**. Today is **Dec 18**, so the next payday is Dec 30,
12 days away.

## 1. Your split

    A part = Pay × the part's percent

Rounded down to the centavo. Spare centavos go to Savings, so the parts always
add up to the pay exactly.

Estimate ₱15,000 at 40% / 30% / 30%:
Recurring bills ₱6,000, Savings ₱4,500, Personal spending ₱4,500.

Rounding example: ₱10,001 at 33.33% / 33.33% / 33.34% gives ₱3,333.33,
₱3,333.33 and ₱3,334.33. That is ₱10,000.99, so the spare ₱0.01 goes to
Savings: **₱3,333.34**.

Savings may be 0%. The estimate is not income and is not in Activity.

## 2. Replacing the estimate with the first actual salary

In My setup you enter the actual salary and the percents once.

    The estimate is replaced, not added to.

Actual salary ₱18,000 at 50% / 30% / 20%:
Recurring bills ₱9,000, Savings ₱5,400, Personal spending ₱3,600.
Home counts **₱18,000**, not ₱15,000 + ₱18,000. In Activity the salary shows as
income. After this, a change in My setup only applies from the next payday and
never rewrites money you already recorded.

If you add your first salary in Activity instead, the switch **This is my first
real salary** removes the estimate, so the same money is not counted twice.

## 3. Adding income in Activity

    Left to place = Income − what you placed in the parts

You type an amount for each part. Nothing is split for you and the old
percents are not used. You can save only when **Left to place** is ₱0.00.

Income ₱15,000: Recurring bills ₱5,000, Savings ₱6,000, Personal spending
₱4,000. ₱15,000 − (₱5,000 + ₱6,000 + ₱4,000) = **₱0.00**.

Over by: ₱100 income with ₱150 placed is over by **₱50.00**.

## 4. What is in a part

    Left = Money in − Money out

Money in is the pay and the income you placed in it, plus money moved in. Money
out is what you spent from it, plus money moved out. Goal money stays in
Savings (a goal only labels it). What you do not spend stays in its part.

Example, after the ₱18,000 salary: Recurring bills ₱9,000 − ₱4,000 spent =
**₱5,000**. Personal spending ₱3,600 − ₱2,400 spent = **₱1,200**.

    Short by = Money out − Money in the part     (when a part is below zero)

## 5. Your money this month

Each line on Home shows two numbers for a part:

    Left  = money still in the part
    Total = what is in the part + what you spent from it this month

Recurring bills ₱5,000 of ₱9,000. Savings ₱5,400 of ₱5,400. Personal spending
₱1,200 of ₱3,600. The left total is ₱5,000 + ₱5,400 + ₱1,200 = **₱11,600**,
out of ₱18,000.

## 6. Personal spending, and a day

    Personal spending = Money in Personal spending − What you spent
    About a day       = Personal spending ÷ Days until payday

A day is rounded down to the centavo, so it never promises more than there is.
Today counts as one of the days. Money in other parts is not counted.

Example: ₱3,600 − ₱2,400 spent = **₱1,200**. ₱1,200 ÷ 12 days = **₱100** a
day.

### At this pace

    Spent a day = Spent from Personal spending ÷ Days tracked, counting today
    Days it lasts = Personal spending ÷ Spent a day, rounded down

It shows after 3 days of records, and only when the money would run out before
payday.

Example: ₱2,400 spent in the 19 days from Nov 30 to today is ₱126.31 a day.
₱1,200 ÷ ₱126.31 lasts 9 days: around **Dec 27**.

### Pay back to Savings

    Pay back = Add up what you took from Savings and have not paid back

Example: ₱300 + ₱200 = **₱500**.

## 7. Goals

    Still needed  = Goal price − Saved so far
    Save each pay = Still needed ÷ Pays left until the goal date
    Progress      = Saved ÷ Goal price × 100        (rounded down)
    Total saved   = Add up every goal

Save each pay is rounded up to the centavo.

Example: ₱6,000 goal, ₱1,500 saved, 3 pays left (Dec 30, Jan 30, Feb 28).
(₱6,000 − ₱1,500) ÷ 3 = **₱1,500** each pay. ₱10,000 ÷ 3 = **₱3,333.34**.
₱5,000 saved of ₱20,000 is **25%**.

A goal deposit moves money into Savings and the goal only labels it. When you buy the goal, tap **Goal Achieved** and enter the price:
what was set aside goes back to Savings and the price is taken from Savings,
so it counts once.

### Do your goals fit?

    Needed by a date = What every goal due by then still needs
    Savings on that date = Savings now + each pay to Savings × pays until then

Payment plans and planned purchases from Savings come off first. Paused and
"Save when I can" goals are not counted.

Example: ₱2,700 goes to Savings each pay. ₱5,000 due in 2 pays: ₱5,400 is
enough. ₱15,000 needed in 6 pays: ₱16,200 is there.

## 8. Installment

    Monthly payment = Price ÷ Months

The payment is rounded up to the centavo.

Example: ₱24,000 for 12 months. ₱24,000 ÷ 12 = **₱2,000** a month.
₱50,000 for 12 months is ₱4,166.666…, so **₱4,166.67**.

## 9. KasyaBa? answer

A purchase is checked against **Personal spending**, or against **Savings** when
you choose it. Bills are never counted: they only remind.

    Percent used = Cost ÷ The chosen part on that day × 100

| Percent used | Answer |
| --- | --- |
| 50% or less | Kasya |
| Over 50%, up to 100% | Medyo kasya |
| Over 100%, or nothing in that part | Hindi kasya |

With ₱25,000 in Savings: ₱10,000 is 40% → Kasya. ₱20,000 is 80% → Medyo kasya.
₱30,000 is 120% → Hindi kasya, short by ₱5,000.

    Left after buying = Your money in that part − What you pay

**A later date** adds what will reach Savings by then, and takes off what you
already planned to buy:

    Savings on that day = Savings now
                        + (Savings share − Monthly payments from Savings) × Paydays until then
                        − Planned purchases up to then

Example: on Jan 31, with ₱5,000 planned: ₱25,000 + 2 × ₱25,000 − ₱5,000 =
**₱70,000**.

**Installments are checked twice, and the lower answer wins.** The first payment
uses the rule above. The monthly payment uses the same limits against:

    Free each month = Savings share − Monthly payments already taken from Savings

Example: ₱25,000 − ₱1,500 = ₱23,500. A ₱2,000 payment is 9% → Kasya. A
₱13,000 payment is 55% → Medyo kasya.

## 10. This month

    Income = Add up all income this month (the estimate is not income)
    Spent  = Add up all expenses this month
    Net    = Income − Spent
    Share of spending = Spent on it ÷ Everything spent × 100   (rounded down)
    After this expense = Left now − This expense

Example: ₱25,000 − ₱18,000 = **₱7,000**. ₱3,000 on Food out of ₱6,000 spent is
**50%**. ₱1,200 left − a ₱200 expense = **₱1,000**.

## 11. How percentages are rounded

* **Your split** keeps up to 2 decimals, such as 33.34%.
* **KasyaBa? percent used** is a whole number that never crosses a limit by
  rounding: 50.4% is shown as 51% (Medyo kasya), and 100.2% as 101% (Hindi
  kasya).
* **Goal progress** is rounded **down**, so 100% means the goal is reached.

## 12. Bills

Bills are reminders. A reminder has a name and a due date and sits in
**Upcoming**, **Paid** or **Overdue**. **Mark as Paid** only moves it to Paid.
It does not deduct money and does not create an expense. To count a payment you
record it as an expense in Activity and pick the part it comes out of.

## 13. Alerts

The app sends bill reminders and goal reminders on the dates you entered. They
do not change any number above.
