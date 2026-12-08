# KasyaBa? formulas, solved by hand

Every number in the app is a sum, a difference, or one division of numbers you
can see on screen. There is no guessing model. Each example below is also a
test (`test/unit/`), so the app and this page cannot drift apart.

Amounts are shown to the centavo (₱1,437.50). Nothing is rounded to a whole
peso; the only rounding is at the end of a division, at the centavo. "Pay" is the salary or allowance you get each
time, exactly as you entered it. "Next pay" is the next day you get it.

## 1. Money after bills (until your next pay)

    Money after bills = Cash
                    − Bills due by your next pay
                    − Savings for goals this pay
                    − Planned expenses before your next pay

Example: Cash ₱20,000. Bills ₱2,000 + ₱1,000. Goal savings ₱1,500. Planned
expense ₱500.
₱20,000 − ₱3,000 − ₱1,500 − ₱500 = **₱15,000**. Never shown below ₱0.

## 2. Daily budget

    Daily budget = (Money after bills + Spent today) ÷ Days until your next pay
    Left today   = Daily budget − Spent today

Rounded down to the centavo, so it never promises more than you have.
Spending today is added back first, so spending
does not shrink the budget you started the day with.

Example: money after bills ₱15,000 after spending ₱400 today, 8 days to your next pay.
(₱15,000 + ₱400) ÷ 8 = **₱1,925** a day. Left today ₱1,925 − ₱400 = **₱1,525**.
Another: ₱11,500 ÷ 8 days = **₱1,437.50** a day (8 × ₱1,437.50 = ₱11,500.00).
₱10,000 ÷ 7 = ₱1,428.5714… is rounded down to **₱1,428.57**; 7 × ₱1,428.57 =
₱9,999.99, so one centavo is left over, never more.

## 3. Saving for a goal

    Save each pay = (Goal − Saved so far) ÷ Pays left until the goal date

Rounded up to the centavo. A paused or "save when I can" goal is not counted.

Example: ₱6,000 goal, ₱1,500 saved, 3 pays left.
(₱6,000 − ₱1,500) ÷ 3 = **₱1,500** each pay. ₱10,000 ÷ 3 pays = ₱3,333.3333…
is rounded up to **₱3,333.34**; the last pay asks for what is left, ₱3,333.32.

## 4. Installment

    Monthly payment = (Price + Price × Monthly rate × Months) ÷ Months

Interest is rounded to the centavo and the monthly payment is rounded up to the
centavo, so the payments cover the total.

Example: ₱24,000 at 1.5% a month for 12 months.
Interest ₱24,000 × 0.015 × 12 = ₱4,320. (₱24,000 + ₱4,320) ÷ 12 = **₱2,360**.

## 5. KasyaBa? answer

    Percent used = Cost ÷ Money after bills

| Percent used | Answer |
| --- | --- |
| 50% or less | Kasya |
| Over 50%, up to 100% | Medyo kasya |
| Over 100%, or nothing left after bills | Hindi kasya |

Example: money after bills ₱15,000. A ₱6,000 purchase is 40% → Kasya. ₱9,000 is
60% → Medyo kasya. ₱16,000 is 107% → Hindi kasya.

**Installments are checked twice, and the lower answer wins.** The first
payment uses the rule above. The monthly payment uses the same limits against
the free money in a month:

    Free money each month = Pay in the lowest-paid month
                            − Bills in a month
                            − Goal savings in a month

Example: pay ₱20,000 × 2 pays = ₱40,000. Bills ₱12,000. Goals ₱1,800 × 2 =
₱3,600. ₱40,000 − ₱12,000 − ₱3,600 = **₱24,400** free. A ₱2,360 payment is
10% → Kasya. A ₱13,000 payment is 53% → Medyo kasya.

## 6. Money you will have by the end of the month

    Left = Money now + Pay coming + Extra money coming
           − Bills to pay − Savings for goals − Planned expenses
    A day for everyday spending = Left ÷ Days left in the month

Pay coming is the pay times the pays still ahead this month. Extra money is
income you planned (like a 13th month pay); a planned "Salary" is not counted
twice. Bills are the unpaid ones due by the last day. Planned expenses are the
ones planned up to the last day, including one whose date has passed but that
you have not confirmed: it is not out of your money yet, so it still counts
(money after bills counts it the same way). A day is rounded down to the
centavo.

Example (today Dec 7, month ends Dec 31):

| | |
| --- | ---: |
| Money now | ₱10,000 |
| Pay coming: Dec 15 and Dec 30, 2 × ₱15,000 | + ₱30,000 |
| Extra: 13th month pay | + ₱20,000 |
| Bills: ₱3,000 + ₱2,000 | − ₱5,000 |
| Goal: ₱6,000 needed by Dec 30, ₱3,000 × 2 pays | − ₱6,000 |
| Planned expense | − ₱1,000 |
| **Left** | **₱48,000** |

24 days left: ₱48,000 ÷ 24 = **₱2,000 a day**.

## 7. Money coming in

Next pay = the next day you get paid and the pay for it. Days left = days
from today to that day. The bar fills from the last pay to the next:
(days since last pay) ÷ (days between the two pays).

## 8. Alerts (worked out on the server, also plain sums)

* **Budget:** Percent used = Spent so far this month ÷ Budget. An alert shows
  from over 90%. Example: ₱950 spent of a ₱1,000 budget = 95%, "Budget almost
  used". ₱1,200 of ₱1,000 = 120%, "Budget used up". There is no guess about
  the days that are left.
* **Month end:** the same sum as section 6 (money now + pay coming + extra
  income − bills − goal savings − planned spending). It alerts when the answer
  is below ₱0 or below your minimum. Only paydays after today count as pay
  coming (today's pay is in your money once you record it), and a goal skipped
  past today is left out of this month, the same as the app.
* **Spending vs pay:** this month's spending ÷ your monthly pay, shown from 80%.

## 9. How percentages are rounded

Every percentage is one division, shown as a whole number:

* **KasyaBa? percent used** is rounded to the nearest whole percent, except it
  never crosses a limit by rounding: 50% or less is Kasya, 100% or less is not
  Hindi kasya. ₱7,560 of ₱15,000 is 50.4%, shown as 51% (Medyo kasya), not 50%.
  ₱15,030 of ₱15,000 is 100.2%, shown as 101% (Hindi kasya).
* **Goal progress** is rounded **down**, so 100% means the goal is reached.
  ₱4,995 of ₱5,000 is 99.9%, shown as 99%.
* **Budget used and spending shares** are rounded to the nearest whole percent,
  but a budget never shows 100% before it is reached: ₱9,960 of ₱10,000 is
  99.6%, shown as 99%. The red warning follows the number shown. The server
  works to one decimal and cuts it off (99.9%), so it never reaches 100% early.

## 10. Financial health score (server, not shown in the app)

Three parts that add to 100 points, using last 30 days of pay:

* Saved ÷ pay: 20% or more = 40 points, 10% or more = 25, above 0 = 10, else 0.
* Bills paid ÷ bills due (last 3 months): 95% or more = 30, 80% or more = 20,
  50% or more = 10, else 0 (no bills due = 30).
* Spent ÷ pay: 90% or less = 30, up to 100% = 15, over = 0.

85+ is Excellent, 70+ Good, 50+ Fair, below that Needs Attention.

## 11. Spending tips (worked out on the server)

Each tip shows its own numbers and appears only when there is enough data:

* **Pace:** this month's spending ÷ days so far, against earlier months'
  spending ÷ their days.
* **Biggest category:** that category's total ÷ all everyday spending.
* **Busiest weekday:** average spent on that weekday, against the average day.
* **Purchases:** how many in 30 days, and their total ÷ that count.
* **Bills:** repeating bills converted to an average month (weekly × 52 ÷ 12,
  worked as a whole-number fraction so nothing is rounded early) and the share
  of your monthly pay.
* **Income:** the average of recent months and their lowest and highest.

Bill payments are left out of everyday spending, because bills are already
counted in the formulas above.
