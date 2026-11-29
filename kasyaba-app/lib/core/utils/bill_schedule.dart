/// Dates for bills that end after a set number of payments, such as a loan.
library;

/// [months] after [from], on the same day of the month, or the last day of a
/// shorter month. Matches how the server repeats a monthly bill.
DateTime addMonthsClamped(DateTime from, int months) {
  final lastDay = DateTime(from.year, from.month + months + 1, 0).day;
  return DateTime(
    from.year,
    from.month + months,
    from.day < lastDay ? from.day : lastDay,
  );
}

/// The date of the last of [count] payments starting on [first].
/// [recurrence] is `weekly`, `biweekly` or `monthly`.
DateTime lastPaymentDate(DateTime first, String recurrence, int count) {
  final later = count < 1 ? 0 : count - 1;
  return switch (recurrence) {
    'weekly' => DateTime(first.year, first.month, first.day + 7 * later),
    'biweekly' => DateTime(first.year, first.month, first.day + 14 * later),
    _ => addMonthsClamped(first, later),
  };
}
