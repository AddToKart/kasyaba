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

/// [percent] of [income], rounded down to the centavo.
double shareOf(double income, double percent) =>
    (_centavos(income) * (percent * 100).round() ~/ 10000) / 100;

/// The pay cut into its parts, the way the server does it: each is rounded
/// down, and the centavos left over go to Savings so the parts add up to the
/// pay exactly. While the percents are not yet 100 nothing is handed out.
List<double> splitPay(
  double income,
  List<({String kind, double percent})> parts,
) {
  final amounts = [for (final p in parts) shareOf(income, p.percent)];
  final savings = parts.indexWhere((p) => p.kind == kSavings);
  if (savings >= 0 && totalPercent(parts.map((p) => p.percent)) == 100) {
    final spare =
        _centavos(income) -
        amounts.fold<int>(0, (sum, a) => sum + _centavos(a));
    amounts[savings] = (_centavos(amounts[savings]) + spare) / 100;
  }
  return amounts;
}

/// What percent of [income] covers [bills], rounded up to 2 decimals so the
/// part is never too small for them.
double percentNeeded(double income, double bills) {
  final pay = _centavos(income);
  if (pay <= 0) return 0;
  final owed = _centavos(bills);
  return ((owed * 10000 + pay - 1) ~/ pay) / 100;
}

/// The sum of [percents] without floating-point drift.
double totalPercent(Iterable<double> percents) =>
    percents.fold<int>(0, (sum, p) => sum + (p * 100).round()) / 100;

/// "65", "12.5" or "33.33".
String percentText(double percent) {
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
