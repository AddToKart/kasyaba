// Setup arithmetic for splitting the monthly pay into parts.
//
// Money is worked out in whole centavos so the parts always add up.

/// The kinds of part. The `needs` kind is Recurring bills, `wants` is Personal
/// spending, and Savings is required.
const String kNeeds = 'needs';
const String kSavings = 'savings';
const String kWants = 'wants';
const String kCustom = 'custom';

/// Categories that count as Bills unless the user tags them elsewhere. Bills
/// holds only what the listed bills take, so food and fare come out of Personal
/// spending.
const Set<String> kNeedsCategories = {'utilities', 'rent', 'amortization'};

const String kNeedsName = 'Recurring bills';
const String kWantsName = 'Personal spending';

/// A part's name as shown. Earlier builds saved other words for the two default
/// parts; a name the user typed themselves is kept.
String partDisplayName(String name, String kind) => switch ((kind, name)) {
  (kNeeds, 'Needs' || 'Bills') => kNeedsName,
  (kWants, 'Wants' || 'Extras') => kWantsName,
  _ => name,
};

/// What each kind of part is for, in a few words.
String partPurpose(String kind) => switch (kind) {
  kNeeds => 'Set from your bills',
  kSavings => 'Set aside',
  kWants => 'Free to spend',
  _ => 'Your own part',
};

int _centavos(double pesos) => (pesos * 100).round();

/// Percents are kept in millionths of a percent (6 decimals), so the part for
/// bills can match the bills to the centavo. Typed parts keep to 2 decimals.
const int _micro = 1000000;
const int _wholeMicros = 100 * _micro;
int _micros(double percent) => (percent * _micro).round();

/// [percent] of [income], rounded down to the centavo.
double shareOf(double income, double percent) =>
    (_centavos(income) * _micros(percent) ~/ _wholeMicros) / 100;

/// The pay cut into its parts, the way the server does it: each is rounded
/// down, and the centavos left over go to Savings so the parts add up to the
/// pay exactly. While the percents are not yet 100 nothing is handed out.
///
/// When [plannedPay] is given and [income] is a different amount, bills come
/// first: the bills part keeps the peso amount the planned pay gives it (up to
/// the pay), and what is left is shared by the other parts in proportion to
/// their percents (all to Savings when none has a percent).
List<double> splitPay(
  double income,
  List<({String kind, double percent})> parts, {
  double? plannedPay,
}) {
  final needs = parts.indexWhere((p) => p.kind == kNeeds);
  if (plannedPay != null &&
      needs >= 0 &&
      _centavos(plannedPay) != _centavos(income)) {
    return _billsFirst(income, parts, plannedPay, needs);
  }
  final amounts = [for (final p in parts) shareOf(income, p.percent)];
  final savings = parts.indexWhere((p) => p.kind == kSavings);
  if (savings >= 0 && isWholeSplit(totalPercent(parts.map((p) => p.percent)))) {
    final spare =
        _centavos(income) -
        amounts.fold<int>(0, (sum, a) => sum + _centavos(a));
    amounts[savings] = (_centavos(amounts[savings]) + spare) / 100;
  }
  return amounts;
}

List<double> _billsFirst(
  double income,
  List<({String kind, double percent})> parts,
  double plannedPay,
  int needs,
) {
  final pay = _centavos(income);
  final planned = _centavos(shareOf(plannedPay, parts[needs].percent));
  final bills = pay < planned ? pay : planned;
  final rest = pay - bills;
  var weight = 0;
  for (final (i, p) in parts.indexed) {
    if (i != needs) weight += _micros(p.percent);
  }
  final centavos = [
    for (final (i, p) in parts.indexed)
      i == needs
          ? bills
          : weight > 0
          ? rest * _micros(p.percent) ~/ weight
          : 0,
  ];
  final savings = parts.indexWhere((p) => p.kind == kSavings);
  final spare = pay - centavos.fold<int>(0, (sum, c) => sum + c);
  centavos[savings >= 0 ? savings : 0] += spare;
  return [for (final c in centavos) c / 100];
}

/// What percent of [income] covers [bills], rounded up to 6 decimals so the
/// part is never too small for them and, up to a ₱1,000,000 pay, never even a
/// centavo too big: 12,345.67 of 50,000 is exactly 24.69134%.
double percentNeeded(double income, double bills) {
  final pay = _centavos(income);
  if (pay <= 0) return 0;
  final owed = BigInt.from(_centavos(bills));
  final micros =
      (owed * BigInt.from(_wholeMicros) + BigInt.from(pay) - BigInt.one) ~/
      BigInt.from(pay);
  return micros.toInt() / _micro;
}

/// The sum of [percents] without floating-point drift.
double totalPercent(Iterable<double> percents) =>
    percents.fold<int>(0, (sum, p) => sum + _micros(p)) / _micro;

/// Whether [total] places the whole pay: 100%, or up to 0.01% short of it.
/// The part for bills is not a round figure, so the others, typed to 2
/// decimals, cannot always add up to exactly 100; what is left under 0.01% goes
/// to Savings, as rounding always has. Never over 100.
bool isWholeSplit(double total) {
  final micros = _micros(total);
  return micros <= _wholeMicros && micros > _wholeMicros - 10000;
}

/// How much is still to place, rounded down to 0.01% so adding it never goes
/// over 100.
double percentToPlace(double total) {
  final left = _wholeMicros - _micros(total);
  return left <= 0 ? 0 : (left ~/ 10000) / 100;
}

/// How much is over 100, rounded up to 0.01% so taking it off is enough.
double percentOver(double total) {
  final over = _micros(total) - _wholeMicros;
  return over <= 0 ? 0 : ((over + 9999) ~/ 10000) / 100;
}

/// "65", "12.5", "33.33" or, for bills worked out to the centavo, "24.69134".
String percentText(double percent) {
  final text = percent.toStringAsFixed(6);
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// What is shown on screen: 2 decimals at most ("24.69"). The figure itself is
/// not rounded; its peso amount and the "?" explanation use all the decimals.
String percentShown(double percent) {
  final text = percent.toStringAsFixed(2);
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// The part a category's spending comes from when it has no tag: [tags] maps
/// part keys to category ids, [kinds] maps part keys to kinds.
String partForCategory({
  required Map<String, List<String>> tags,
  required Map<String, String> kinds,
  required String categoryId,
  required String categoryName,
}) {
  for (final entry in tags.entries) {
    if (entry.value.contains(categoryId)) return entry.key;
  }
  String keyOf(String kind) =>
      kinds.entries
          .where((e) => e.value == kind)
          .map((e) => e.key)
          .firstOrNull ??
      kinds.keys.first;
  if (kNeedsCategories.contains(categoryName.trim().toLowerCase())) {
    return keyOf(kNeeds);
  }
  return kinds.values.contains(kWants) ? keyOf(kWants) : keyOf(kNeeds);
}

/// The payday in a month; a day past month-end becomes its last day.
DateTime _paydayIn(int year, int month, int day) {
  final last = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, day > last ? last : day);
}

/// The latest [payday] up to and including [today].
DateTime lastPaydayOn(DateTime today, int payday) {
  final date = DateTime(today.year, today.month, today.day);
  final thisMonth = _paydayIn(date.year, date.month, payday);
  return thisMonth.isAfter(date)
      ? _paydayIn(date.year, date.month - 1, payday)
      : thisMonth;
}

/// The first [payday] after [today].
DateTime nextPaydayOn(DateTime today, int payday) {
  final date = DateTime(today.year, today.month, today.day);
  final thisMonth = _paydayIn(date.year, date.month, payday);
  return thisMonth.isAfter(date)
      ? thisMonth
      : _paydayIn(date.year, date.month + 1, payday);
}

/// The first date on or after [from] that falls on day [day] of a month.
DateTime nextDayOfMonth(DateTime from, int day) {
  final date = DateTime(from.year, from.month, from.day);
  final thisMonth = _paydayIn(date.year, date.month, day);
  return thisMonth.isBefore(date)
      ? _paydayIn(date.year, date.month + 1, day)
      : thisMonth;
}
