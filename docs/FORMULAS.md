# KasyaBa? formulas, solved by hand

Every number in the app is a sum, a difference, or one division of numbers you
can see on screen. There is no guessing model. The examples are also tests, so
the app and this page cannot drift apart.

Amounts are shown to the centavo. The only rounding is at the end of a division
or a percent, at the centavo.

The examples use one person: monthly pay **₱100,000** on the **30th**, split
into Recurring bills 65%, Savings 25% and Personal spending 10%. Today is **Dec 18**, so the next
payday is Dec 30, 12 days away.

## 1. Your split

    A part = Monthly pay × the part's percent

Rounded down to the centavo. Spare centavos go to Savings. The percents must add
up to exactly 100, and Savings must be more than 0.

Recurring bills ₱65,000, Savings ₱25,000, Personal spending ₱10,000.

Pay is split only after you answer **Yes, I got paid**.

## 2. Bills come first

    Bills percent = Monthly bills ÷ Monthly pay × 100

Rounded up to 2 decimals. The setup fills this in from your bill list. Example: ₱18,500 of bills on ₱100,000 is 18.5%.
₱10,000 of bills on ₱30,000 is 33.333…%, so Recurring bills is **33.34%**.

## 3. What is left in a part

    Left = Every share of your pay + other money you put in it
         + money moved in − money moved out − spending from it
         − unpaid bills due before the next payday

Goal money comes out of Savings. What you do not spend stays in its part.

Example: Bills got ₱65,000. ₱50,000 of bills are paid and ₱15,000 is still due
on Dec 25, so Recurring bills has ₱0 left. Personal spending got ₱10,000 and you spent ₱8,800, so
Personal spending has **₱1,200** left.

## 4. Personal spending, and a day

    Personal spending = Left in the Personal spending part
    About a day = Personal spending ÷ Days until payday

A day is rounded down to the centavo, so it never promises more than there is.
Today counts as one of the days.

Money in other parts is not counted.

Example: ₱10,000 − ₱8,800 spent = **₱1,200**. ₱1,200 ÷ 12 days = **₱100** a
day.

## 5. At this pace

    Spent a day = Spent from Personal spending ÷ Days tracked, counting today
    Days it lasts = Personal spending ÷ Spent a day, rounded down

It shows after 3 days of records, and only when the money would run out before
payday.

Example: ₱8,800 spent in the 19 days from Nov 30 to today is ₱463.15 a day. ₱1,200 lasts 2 days: around
**Dec 20**.

## 6. Saving for a goal

    Save each pay = (Goal − Saved so far) ÷ Pays left until the goal date

Rounded up to the centavo.

Example: ₱6,000 goal, ₱1,500 saved, 3 pays left (Dec 30, Jan 30, Feb 28).
(₱6,000 − ₱1,500) ÷ 3 = **₱1,500** each pay. ₱10,000 ÷ 3 = **₱3,333.34**.

When you buy it, tap **Goal Achieved** and enter the price. What was set aside
goes back to Savings and the price is taken from Savings, so it counts once.

### Share of spending

    Share = Spent on it ÷ Everything spent × 100   (rounded down)

Example: ₱3,000 on Food out of ₱6,000 spent is 50%.

### Do your goals fit?

    Needed by a date = What every goal due by then still needs
    Savings on that date = Savings now + each pay to Savings × pays until then

Payment plans and planned purchases from Savings come off first. Paused and
"Save when I can" goals are not counted.

Example: ₱2,700 goes to Savings each pay. ₱5,000 due in 2 pays: ₱5,400 is
enough. ₱10,000 more due in 6 pays: ₱15,000 needed, ₱16,200 there.

## 7. Installment

    Monthly payment = Price ÷ Months

The payment is rounded up to the centavo.

Example: ₱24,000 for 12 months. ₱24,000 ÷ 12 = **₱2,000** a month.

## 8. KasyaBa? answer

A purchase is checked against **Personal spending**, or against **Savings** when
you choose it. The money for bills is never counted.

    Percent used = Cost ÷ The chosen part on that day

| Percent used | Answer |
| --- | --- |
| 50% or less | Kasya |
| Over 50%, up to 100% | Medyo kasya |
| Over 100%, or nothing in that part | Hindi kasya |

With ₱25,000 in Savings: ₱10,000 is 40% → Kasya. ₱20,000 is 80% → Medyo kasya.
₱30,000 is 120% → Hindi kasya, short by ₱5,000.

**A later date** adds what will reach Savings by then, and takes off what you
already planned to buy:

    Savings on that day = Savings now
                        + (Savings share − Monthly payments from Savings) × Paydays until then
                        − Planned purchases up to then

A payment plan stops being taken off after its last payment.

Example: on Jan 31, with ₱5,000 planned: ₱25,000 + 2 × ₱25,000 − ₱5,000 =
**₱70,000**.

**Installments are checked twice, and the lower answer wins.** The first payment
uses the rule above. The monthly payment uses the same limits against:

    Free each month = Savings share − Monthly payments already taken from Savings

Example: ₱25,000 − ₱1,500 = ₱23,500. A ₱2,000 payment is 9% → Kasya. A
₱13,000 payment is 55% → Medyo kasya.

## 9. How percentages are rounded

* **Your split** keeps up to 2 decimals, such as 33.34%.
* **KasyaBa? percent used** is a whole number that never crosses a limit by
  rounding: 50.4% is shown as 51% (Medyo kasya), and 100.2% as 101% (Hindi
  kasya).
* **Goal progress** is rounded **down**, so 100% means the goal is reached.

## 10. Alerts

With a monthly split, the app sends bill reminders and goal reminders. They
follow the dates you entered.
