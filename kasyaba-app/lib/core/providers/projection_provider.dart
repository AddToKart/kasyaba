import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../auth/auth_provider.dart';

/// What to project. The defaults describe the user's money as it is; the other
/// fields add a purchase being considered. Records compare by value, so each
/// different question is fetched once.
typedef ProjectionQuery = ({
  /// Wallets left out of safe-to-spend, joined by commas.
  String excluded,
  double? installmentMonthly,
  int? installmentCount,
  String? installmentStart,
  double? purchaseAmount,
  String? purchaseDate,
});

ProjectionQuery projectionQuery({
  Set<String> excludedAccountIds = const {},
  double? installmentMonthly,
  int? installmentCount,
  DateTime? installmentStart,
  double? purchaseAmount,
  DateTime? purchaseDate,
}) {
  String? day(DateTime? date) => date == null
      ? null
      : '${date.year.toString().padLeft(4, '0')}-'
            '${date.month.toString().padLeft(2, '0')}-'
            '${date.day.toString().padLeft(2, '0')}';
  return (
    excluded: (excludedAccountIds.toList()..sort()).join(','),
    installmentMonthly: installmentMonthly,
    installmentCount: installmentCount,
    installmentStart: day(installmentStart),
    purchaseAmount: purchaseAmount,
    purchaseDate: day(purchaseDate),
  );
}

double _money(Object? value) => double.tryParse('$value') ?? 0;
DateTime? _date(Object? value) => DateTime.tryParse('${value ?? ''}');
Map<String, dynamic> _map(Object? value) =>
    (value as Map?)?.cast<String, dynamic>() ?? const {};
List<Map<String, dynamic>> _maps(Object? value) => [
  for (final item in value as List? ?? const []) _map(item),
];

class ProjectionMonth {
  /// The first day of the month.
  final DateTime month;
  final bool isRestOfMonth;
  final double openingBalance;
  final double income;
  final List<DateTime> paydays;
  final double everydaySpending;
  final double bills;
  final double loans;
  final double goalSavings;
  final double plannedExpenses;
  final double installment;
  final double purchase;
  final double leftOver;
  final double closingBalance;
  final double lowestBalance;
  final DateTime? lowestOn;

  ProjectionMonth.fromJson(Map<String, dynamic> json)
    : month = DateTime.parse('${json['month']}-01'),
      isRestOfMonth = json['isRestOfMonth'] == true,
      openingBalance = _money(json['openingBalance']),
      income = _money(json['income']),
      paydays = [
        for (final day in json['paydays'] as List? ?? const []) ?_date(day),
      ],
      everydaySpending = _money(json['everydaySpending']),
      bills = _money(json['bills']),
      loans = _money(json['loans']),
      goalSavings = _money(json['goalSavings']),
      plannedExpenses = _money(json['plannedExpenses']),
      installment = _money(json['installment']),
      purchase = _money(json['purchase']),
      leftOver = _money(json['leftOver']),
      closingBalance = _money(json['closingBalance']),
      lowestBalance = _money(json['lowestBalance']),
      lowestOn = _date(json['lowestOn']);
}

class InstallmentPayment {
  final int number;
  final DateTime date;
  final double amount;
  final DateTime? paydayBefore;
  final double balanceAfter;
  final bool isCovered;

  InstallmentPayment.fromJson(Map<String, dynamic> json)
    : number = (json['number'] as num?)?.toInt() ?? 0,
      date = DateTime.parse('${json['date']}'),
      amount = _money(json['amount']),
      paydayBefore = _date(json['paydayBefore']),
      balanceAfter = _money(json['balanceAfter']),
      isCovered = json['isCovered'] == true;
}

/// This calendar month: what has happened plus what is still expected.
class MonthMoney {
  final DateTime month;
  final double income;
  final double everyday;
  final double plannedExpenses;
  final double expenses;
  final double bills;
  final double loans;
  final double goalSavings;
  final double obligations;
  final double moneyLeft;

  MonthMoney.fromJson(Map<String, dynamic> json)
    : month = DateTime.parse('${json['month']}-01'),
      income = _money(json['income']),
      everyday = _money(_map(json['expenses'])['everyday']),
      plannedExpenses = _money(_map(json['expenses'])['planned']),
      expenses = _money(_map(json['expenses'])['total']),
      bills = _money(_map(json['obligations'])['bills']),
      loans = _money(_map(json['obligations'])['loans']),
      goalSavings = _money(_map(json['obligations'])['goalSavings']),
      obligations = _money(_map(json['obligations'])['total']),
      moneyLeft = _money(json['moneyLeft']);
}

/// The rest of this month and the next 12, worked out by the server.
class Projection {
  final double startingBalance;
  final DateTime? nextPayday;
  final double nextPaydayAmount;
  final List<ProjectionMonth> months;
  final double lowestBalance;
  final DateTime? lowestOn;
  final DateTime? firstShortfallOn;
  final MonthMoney thisMonth;
  final List<InstallmentPayment> installmentPayments;
  final bool hasPay;

  /// Average daily everyday spending: the last N days' spending ÷ N, with N
  /// between 14 and 30.
  final double everydayDaily;

  /// The daily average × the days in this month.
  final double everydayMonthly;

  /// `history`, `recent` (under 14 days of records) or `none`.
  final String everydayBasis;

  /// N, the days the average is taken over.
  final int everydayDays;

  /// Days that actually have records behind them.
  final int everydayRecordedDays;

  Projection.fromJson(Map<String, dynamic> json)
    : startingBalance = _money(json['startingBalance']),
      nextPayday = _date(_map(json['nextPayday'])['date']),
      nextPaydayAmount = _money(_map(json['nextPayday'])['amount']),
      months = [
        for (final month in _maps(json['months']))
          ProjectionMonth.fromJson(month),
      ],
      lowestBalance = _money(_map(json['lowest'])['balance']),
      lowestOn = _date(_map(json['lowest'])['date']),
      firstShortfallOn = _date(json['firstShortfallOn']),
      thisMonth = MonthMoney.fromJson(_map(json['thisMonth'])),
      installmentPayments = [
        for (final payment in _maps(json['installmentPayments']))
          InstallmentPayment.fromJson(payment),
      ],
      hasPay = _map(json['assumptions'])['hasPay'] == true,
      everydayDaily = _money(
        _map(json['assumptions'])['everydaySpendingDaily'],
      ),
      everydayRecordedDays =
          (_map(json['assumptions'])['everydayRecordedDays'] as num?)
              ?.toInt() ??
          0,
      everydayMonthly = _money(
        _map(json['assumptions'])['everydaySpendingMonthly'],
      ),
      everydayBasis = '${_map(json['assumptions'])['everydayBasis'] ?? 'none'}',
      everydayDays =
          (_map(json['assumptions'])['everydayHistoryDays'] as num?)?.toInt() ??
          0;
}

/// Thrown when the server is older than the app and cannot project yet.
class ProjectionUnavailable implements Exception {
  const ProjectionUnavailable();
}

final projectionProvider = FutureProvider.autoDispose
    .family<Projection, ProjectionQuery>((ref, query) async {
      ref.watch(authProvider.select((s) => s.userId));
      try {
        final response = await ref
            .watch(dioProvider)
            .get(
              '/forecasting/projection',
              queryParameters: {
                'months': 12,
                if (query.excluded.isNotEmpty)
                  'excludeAccountIds': query.excluded,
                if (query.installmentMonthly != null)
                  'installmentMonthly': query.installmentMonthly!
                      .toStringAsFixed(2),
                if (query.installmentCount != null)
                  'installmentCount': query.installmentCount,
                if (query.installmentStart != null)
                  'installmentStart': query.installmentStart,
                if (query.purchaseAmount != null)
                  'purchaseAmount': query.purchaseAmount!.toStringAsFixed(2),
                if (query.purchaseDate != null)
                  'purchaseDate': query.purchaseDate,
              },
            );
        return Projection.fromJson(_map(response.data['data']));
      } on DioException catch (error) {
        if (error.response?.statusCode == 404) {
          throw const ProjectionUnavailable();
        }
        rethrow;
      }
    });
