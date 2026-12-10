import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_provider.dart';
import '../storage/secure_storage_service.dart';
import '../utils/kasya_verdict.dart';

/// One purchase the user checked with KasyaBa?.
class KasyaHistoryEntry {
  final String id;
  final String item;
  final double amount;
  final KasyaVerdict verdict;

  /// The day the purchase was checked for.
  final DateTime date;
  final DateTime checkedAt;
  final bool isInstallment;

  /// What the check was made with, so it can be tried again. Checks saved by
  /// earlier builds do not have these.
  final String? partKey;
  final int? months;
  final double? interest;

  const KasyaHistoryEntry({
    required this.id,
    required this.item,
    required this.amount,
    required this.verdict,
    required this.date,
    required this.checkedAt,
    this.isInstallment = false,
    this.partKey,
    this.months,
    this.interest,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'item': item,
    'amount': amount,
    'verdict': verdict.index,
    'date': date.toIso8601String(),
    'checkedAt': checkedAt.toIso8601String(),
    'installment': isInstallment,
    'part': ?partKey,
    'months': ?months,
    'interest': ?interest,
  };

  static KasyaHistoryEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final verdict = raw['verdict'];
    final date = DateTime.tryParse('${raw['date']}');
    final checkedAt = DateTime.tryParse('${raw['checkedAt']}');
    final amount = raw['amount'];
    if (verdict is! int ||
        verdict < 0 ||
        verdict >= KasyaVerdict.values.length ||
        date == null ||
        checkedAt == null ||
        amount is! num) {
      return null;
    }
    return KasyaHistoryEntry(
      id: '${raw['id']}',
      item: '${raw['item']}',
      amount: amount.toDouble(),
      verdict: KasyaVerdict.values[verdict],
      date: date,
      checkedAt: checkedAt,
      isInstallment: raw['installment'] == true,
      partKey: raw['part'] is String ? raw['part'] as String : null,
      months: raw['months'] is int ? raw['months'] as int : null,
      interest: raw['interest'] is num
          ? (raw['interest'] as num).toDouble()
          : null,
    );
  }
}

/// The checks the user has made, newest first. Kept on this phone, one list
/// for each account that signs in.
class KasyaHistoryNotifier extends StateNotifier<List<KasyaHistoryEntry>> {
  KasyaHistoryNotifier(this._storage, this._userId) : super(const []) {
    unawaited(_load());
  }

  final SecureStorageService _storage;
  final String? _userId;
  bool _changed = false;

  static const int maxEntries = 500;

  String get _key => 'kasya_history_$_userId';

  Future<void> _load() async {
    if (_userId == null) return;
    try {
      final raw = await _storage.readRaw(_key);
      // Something was added while this was reading: keep it.
      if (_changed || raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      state = [
        for (final item in decoded)
          ?KasyaHistoryEntry.fromJson(item),
      ];
    } catch (_) {
      return;
    }
  }

  Future<void> add(KasyaHistoryEntry entry) async {
    if (_userId == null) return;
    _changed = true;
    final next = [entry, ...state];
    state = next.length > maxEntries ? next.sublist(0, maxEntries) : next;
    try {
      await _storage.writeRaw(
        _key,
        jsonEncode([for (final e in state) e.toJson()]),
      );
    } catch (_) {
      // The list still works for this session.
    }
  }
}

final kasyaHistoryProvider =
    StateNotifierProvider<KasyaHistoryNotifier, List<KasyaHistoryEntry>>((ref) {
      final userId = ref.watch(authProvider.select((s) => s.userId));
      return KasyaHistoryNotifier(ref.watch(secureStorageProvider), userId);
    });
