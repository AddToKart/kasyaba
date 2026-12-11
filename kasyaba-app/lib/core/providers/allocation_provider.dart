import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../auth/auth_provider.dart';
import '../database/cache_service.dart';
import '../utils/calendar_day.dart';
import '../utils/split_math.dart';
import 'api_providers.dart';

double _num(Object? value) => double.tryParse(value?.toString() ?? '') ?? 0;

/// One part of the monthly pay: its share, and what is left in it.
class SplitPart {
  const SplitPart({
    required this.key,
    required this.name,
    required this.kind,
    required this.percent,
    this.categoryIds = const [],
    this.note = '',
    this.amount = 0,
    this.balance = 0,
    this.reserved = 0,
    this.left = 0,
    this.spent = 0,
  });

  final String key;
  final String name;
  final String kind;
  final double percent;
  final List<String> categoryIds;

  /// The user's own note, such as the bank their savings sit in.
  final String note;

  /// This part of one month's pay.
  final double amount;

  /// What the part holds, including what earlier months did not spend.
  final double balance;

  /// Kept for bills that are not paid yet.
  final double reserved;

  /// [balance] less [reserved]: what can still be spent from it.
  final double left;

  /// Spent from it this pay period.
  final double spent;

  bool get isSavings => kind == kSavings;
  bool get isNeeds => kind == kNeeds;

  factory SplitPart.fromJson(Map<String, dynamic> json) => SplitPart(
    key: json['key'].toString(),
    name: partDisplayName(
      json['name']?.toString() ?? '',
      json['kind']?.toString() ?? kCustom,
    ),
    kind: json['kind']?.toString() ?? kCustom,
    percent: _num(json['percent']),
    categoryIds: [
      for (final id in json['categoryIds'] as List? ?? const []) id.toString(),
    ],
    note: json['note']?.toString() ?? '',
    amount: _num(json['amount']),
    balance: _num(json['balance']),
    reserved: _num(json['reserved']),
    left: _num(json['left']),
    spent: _num(json['spent']),
  );

  /// What the server takes when the split is saved.
  Map<String, dynamic> toPlanJson() => {
    'key': key,
    'name': name,
    'kind': kind,
    'percent': percent,
    'categoryIds': categoryIds,
    if (note.isNotEmpty) 'note': note,
  };

  /// With [amount] moved in, or out when negative. Not spending.
  SplitPart moved(double amount) => SplitPart(
    key: key,
    name: name,
    kind: kind,
    percent: percent,
    categoryIds: categoryIds,
    note: note,
    amount: this.amount,
    balance: balance + amount,
    reserved: reserved,
    left: left + amount,
    spent: spent,
  );

  SplitPart minus(double spentNow) => SplitPart(
    key: key,
    name: name,
    kind: kind,
    percent: percent,
    categoryIds: categoryIds,
    note: note,
    amount: amount,
    balance: balance - spentNow,
    reserved: reserved,
    left: left - spentNow,
    spent: spent + spentNow,
  );
}

/// What each of [parts] gets from [income].
List<double> splitAmounts(double income, List<SplitPart> parts) => splitPay(
  income,
  [for (final p in parts) (kind: p.kind, percent: p.percent)],
);

class SplitPlan {
  const SplitPlan({
    required this.monthlyIncome,
    required this.payday,
    required this.parts,
    required this.effectiveFrom,
  });

  final double monthlyIncome;

  /// Day of the month the pay arrives, 1 to 31.
  final int payday;
  final List<SplitPart> parts;
  final DateTime effectiveFrom;

  factory SplitPlan.fromJson(Map<String, dynamic> json) {
    final income = _num(json['monthlyIncome']);
    final raws = [
      for (final raw in json['buckets'] as List? ?? const [])
        (raw as Map).cast<String, dynamic>(),
    ];
    final amounts = splitPay(income, [
      for (final raw in raws)
        (
          kind: raw['kind']?.toString() ?? kCustom,
          percent: _num(raw['percent']),
        ),
    ]);
    return SplitPlan(
      monthlyIncome: income,
      payday: (json['payday'] as num?)?.toInt() ?? 30,
      effectiveFrom: calendarDay(json['effectiveFrom']) ?? DateTime.now(),
      parts: [
        for (var i = 0; i < raws.length; i++)
          SplitPart.fromJson({...raws[i], 'amount': amounts[i]}),
      ],
    );
  }
}

class CategorySpend {
  const CategorySpend(this.categoryId, this.name, this.total);

  final String categoryId;
  final String name;
  final double total;
}

/// Where the money stands today. Worked out by the server from the user's
/// records; see `lib/allocation.ts` there.
class SplitSummary {
  const SplitSummary({
    this.plan,
    this.pending,
    required this.today,
    required this.periodStart,
    required this.periodEnd,
    this.daysLeft = 1,
    this.parts = const [],
    this.spendable = 0,
    this.spentToday = 0,
    this.perDay = 0,
    this.spentThisPeriod = 0,
    this.pace = 0,
    this.runsOutOn,
    this.byCategory = const [],
    this.payId,
    this.payAmount,
    this.leftover = 0,
    this.owedToSavings = 0,
    this.owedByPart = const {},
    this.payBackOn = false,
    this.payBackAmount = 0,
  });

  /// Null until the user has finished setup.
  final SplitPlan? plan;

  /// A change waiting for the next payday.
  final SplitPlan? pending;
  final DateTime today;
  final DateTime periodStart;

  /// The next payday.
  final DateTime periodEnd;
  final int daysLeft;
  final List<SplitPart> parts;

  /// Left in Personal spending: what can be spent until payday.
  final double spendable;
  final double spentToday;
  final double perDay;
  final double spentThisPeriod;

  /// Average spent a day this period.
  final double pace;

  /// When the money runs out at this pace, if before the next payday.
  final DateTime? runsOutOn;
  final List<CategorySpend> byCategory;

  /// This period's pay, once confirmed.
  final String? payId;
  final double? payAmount;

  /// Not spent last period, offered to Savings when the pay is confirmed.
  final double leftover;

  /// Taken from Savings and not yet given back.
  final double owedToSavings;

  /// How much of it each part would give back.
  final Map<String, double> owedByPart;
  final bool payBackOn;
  final double payBackAmount;

  bool get isConfigured => plan != null;
  bool get isPaid => payId != null;

  SplitPart? part(String? key) {
    for (final p in parts) {
      if (p.key == key) return p;
    }
    return null;
  }

  SplitPart? partOfKind(String kind) {
    for (final p in parts) {
      if (p.kind == kind) return p;
    }
    return null;
  }

  SplitPart? get savings => partOfKind(kSavings);

  /// What each coming pay puts into the part [key]: by the change waiting for
  /// payday when there is one.
  double comingShare(String key) {
    final waiting = pending;
    if (waiting == null) return part(key)?.amount ?? 0;
    return waiting.parts
        .where((p) => p.key == key)
        .fold<double>(0, (sum, p) => sum + p.amount);
  }

  /// The Personal spending part.
  SplitPart? get spending => partOfKind(kWants);

  /// Whether [part] counts toward [spendable]. A split saved without Personal
  /// spending counts everything but Savings.
  static bool _isSpending(List<SplitPart> parts, SplitPart part) =>
      parts.any((p) => p.kind == kWants) ? part.kind == kWants : !part.isSavings;

  static double _spendableIn(List<SplitPart> parts) {
    final left = parts
        .where((p) => _isSpending(parts, p))
        .fold<double>(0, (sum, p) => sum + p.left);
    return left < 0 ? 0 : left;
  }

  /// "from Wants" or "to Savings", for a line in Activity.
  String? noteFor(TransactionEntry entry) {
    if (entry.isGoalDeposit) {
      return savings == null ? null : 'from ${savings!.name}';
    }
    if (entry.isTransfer || entry.isPartMove) return null;
    final name = part(entry.coveredFrom ?? entry.bucketKey)?.name;
    if (name == null) return null;
    return entry.isExpense ? 'from $name' : 'to $name';
  }

  /// The part a new expense in this category comes out of.
  SplitPart? partForCategoryId(String categoryId, String categoryName) {
    if (parts.isEmpty) return null;
    return part(
      partForCategory(
        tags: {for (final p in parts) p.key: p.categoryIds},
        kinds: {for (final p in parts) p.key: p.kind},
        categoryId: categoryId,
        categoryName: categoryName,
      ),
    );
  }

  factory SplitSummary.empty() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return SplitSummary(today: today, periodStart: today, periodEnd: today);
  }

  factory SplitSummary.fromJson(Map<String, dynamic> json) {
    if (json['configured'] != true) return SplitSummary.empty();
    final period = (json['period'] as Map).cast<String, dynamic>();
    final pay = (json['pay'] as Map?)?.cast<String, dynamic>();
    final pending = (json['pending'] as Map?)?.cast<String, dynamic>();
    final parts = [
      for (final raw in json['buckets'] as List? ?? const [])
        SplitPart.fromJson((raw as Map).cast<String, dynamic>()),
    ];
    return SplitSummary(
      plan: SplitPlan.fromJson((json['plan'] as Map).cast<String, dynamic>()),
      pending: pending == null ? null : SplitPlan.fromJson(pending),
      today: calendarDay(json['today']) ?? DateTime.now(),
      periodStart: calendarDay(period['start']) ?? DateTime.now(),
      periodEnd: calendarDay(period['end']) ?? DateTime.now(),
      daysLeft: (period['daysLeft'] as num?)?.toInt() ?? 1,
      parts: parts,
      // Worked out from the parts, so it is right even if the server is older.
      spendable: _spendableIn(parts),
      spentToday: _num(json['spentToday']),
      perDay: _num(json['perDay']),
      spentThisPeriod: _num(json['spentThisPeriod']),
      pace: _num(json['pace']),
      runsOutOn: calendarDay(json['runsOutOn']),
      byCategory: [
        for (final raw in json['spentByCategory'] as List? ?? const [])
          CategorySpend(
            raw['categoryId'].toString(),
            raw['name']?.toString() ?? 'Other',
            _num(raw['total']),
          ),
      ],
      payId: pay?['id']?.toString(),
      payAmount: pay == null ? null : _num(pay['amount']),
      leftover: _num(json['leftover']),
      owedToSavings: _num(json['owedToSavings']),
      owedByPart: {
        for (final entry in (json['owedByPart'] as Map? ?? const {}).entries)
          entry.key.toString(): _num(entry.value),
      },
      payBackOn: json['payBackOn'] == true,
      payBackAmount: _num(json['payBackAmount']),
    );
  }

  /// The part chosen to make up a waiting expense's shortfall gives it now, as
  /// it will once the expense is sent.
  static List<SplitPart> _covered(
    List<SplitPart> parts,
    String targetKey,
    TransactionEntry entry,
  ) {
    final from = entry.coveredFrom;
    final target = parts.firstWhere((p) => p.key == targetKey);
    if (from == null || from == targetKey || target.left >= 0) return parts;
    final short = -target.left < entry.amount ? -target.left : entry.amount;
    return [
      for (final p in parts)
        p.key == targetKey
            ? p.moved(short)
            : p.key == from
            ? p.moved(-short)
            : p,
    ];
  }

  /// Takes expenses still waiting to be sent out of their parts, so a number
  /// seen offline does not ignore them.
  SplitSummary withPending(Iterable<TransactionEntry> waiting) {
    if (!isConfigured) return this;
    var parts = this.parts;
    var spentNow = 0.0;
    var personalNow = 0.0;
    for (final entry in waiting) {
      if (!entry.isExpense || entry.date.isAfter(today)) continue;
      final target =
          part(entry.bucketKey) ??
          partForCategoryId(entry.categoryId ?? '', entry.categoryName);
      if (target == null) continue;
      parts = [
        for (final p in parts) p.key == target.key ? p.minus(entry.amount) : p,
      ];
      parts = _covered(parts, target.key, entry);
      if (!target.isSavings) spentNow += entry.amount;
      if (_isSpending(parts, target)) personalNow += entry.amount;
    }
    if (identical(parts, this.parts)) return this;
    return SplitSummary(
      plan: plan,
      pending: pending,
      today: today,
      periodStart: periodStart,
      periodEnd: periodEnd,
      daysLeft: daysLeft,
      parts: parts,
      spendable: _spendableIn(parts),
      spentToday: spentToday + personalNow,
      perDay: perDay,
      spentThisPeriod: spentThisPeriod + spentNow,
      pace: pace,
      runsOutOn: runsOutOn,
      byCategory: byCategory,
      payId: payId,
      payAmount: payAmount,
      leftover: leftover,
      owedToSavings: owedToSavings,
      owedByPart: owedByPart,
      payBackOn: payBackOn,
      payBackAmount: payBackAmount,
    );
  }
}

const String _snapshotKey = 'allocation';

final allocationProvider = FutureProvider<SplitSummary>((ref) async {
  final userId = ref.watch(authProvider.select((s) => s.userId));
  if (userId == null) return SplitSummary.empty();
  final dio = ref.watch(dioProvider);
  final cache = ref.watch(cacheServiceProvider);
  final waiting = ref.watch(pendingSyncTransactionsProvider).valueOrNull;

  Map<String, dynamic> body;
  try {
    final response = await dio.get('/allocation');
    body = (response.data['data'] as Map).cast<String, dynamic>();
    try {
      await cache.putSnapshot(
        userId: userId,
        key: _snapshotKey,
        json: jsonEncode(body),
      );
    } catch (_) {
      // Only the offline copy is lost.
    }
  } on DioException {
    String? saved;
    try {
      saved = (await cache.getSnapshot(userId, _snapshotKey))?.json;
    } catch (_) {}
    if (saved == null) rethrow;
    body = (jsonDecode(saved) as Map).cast<String, dynamic>();
  }
  final summary = SplitSummary.fromJson(body);
  return waiting == null
      ? summary
      : summary.withPending(
          waiting.map(offlineTransactionToEntry).where((e) => !e.isSyncFailed),
        );
});

/// Saves changes to the split. Each call reloads every number that depends on
/// it.
class SplitActions {
  SplitActions(this._ref);

  final Ref _ref;

  Dio get _dio => _ref.read(dioProvider);

  void _changed() => _ref.read(transactionMutatorProvider).refreshMoney();

  Future<void> savePlan({
    required double monthlyIncome,
    required int payday,
    required List<SplitPart> parts,
    bool startNow = true,
  }) async {
    await _dio.put(
      '/allocation',
      data: {
        'monthlyIncome': monthlyIncome.toStringAsFixed(2),
        'payday': payday,
        'buckets': [for (final p in parts) p.toPlanJson()],
        'startNow': startNow,
      },
    );
    _changed();
    _ref.invalidate(userProfileProvider);
  }

  /// "Did you get paid?" Sending it again changes the amount.
  Future<void> confirmPay({
    required double amount,
    // Null leaves each amount to its own "pay it back" switch.
    bool? payBack,
    String? leftoverTo,
  }) async {
    await _dio.post(
      '/allocation/pay',
      data: {
        'amount': amount.toStringAsFixed(2),
        'payBack': ?payBack,
        'leftoverTo': ?leftoverTo,
      },
    );
    _changed();
  }

  Future<void> move({
    required String fromKey,
    required String toKey,
    required double amount,
  }) async {
    await _dio.post(
      '/allocation/moves',
      data: {
        'fromKey': fromKey,
        'toKey': toKey,
        'amount': amount.toStringAsFixed(2),
      },
    );
    _changed();
  }

  /// "I bought it": the goal's money is released and the price is spent from
  /// Savings.
  Future<void> buyGoal({required String goalId, required double amount}) async {
    await _dio.post(
      '/allocation/goals/$goalId/bought',
      data: {'amount': amount.toStringAsFixed(2)},
    );
    _changed();
    _ref.invalidate(goalDetailProvider(goalId));
  }

  Future<void> setPayBack(bool enabled) async {
    await _dio.put('/allocation/payback', data: {'enabled': enabled});
    _changed();
  }
}

final splitActionsProvider = Provider<SplitActions>(SplitActions.new);
