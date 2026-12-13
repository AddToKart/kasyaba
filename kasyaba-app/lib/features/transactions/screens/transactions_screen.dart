import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_motion.dart';
import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../core/api/api_client.dart';
import '../../../core/auth/auth_provider.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/database/cache_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/allocation_provider.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../../../core/utils/category_icon_helper.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/app_state_widgets.dart';
import '../../../shared/widgets/formula_examples.dart';
import '../../../shared/widgets/kasyaba_date_picker.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../dashboard/widgets/dashboard_tokens.dart';
import '../../../shared/widgets/kasyaba_background.dart';
import '../../../shared/widgets/month_picker_sheet.dart';
import '../widgets/transaction_detail_sheet.dart';
import '../widgets/planned_due_card.dart';

Future<void> _showTransactionActions(
  BuildContext context,
  WidgetRef ref,
  TransactionEntry transaction,
) async {
  final colors = context.kColors;
  if (transaction.isSyncFailed) {
    final action = await showKasyabaSheet<String>(
      context: context,
      builder: (sheetContext) => AppSheet(
        color: colors.card,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: colors.dangerTint,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.sync_problem_rounded,
                      color: colors.danger,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Could not send',
                      style: GoogleFonts.bricolageGrotesque(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                transaction.notes ??
                    'This offline transaction could not be synced.',
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.refresh_rounded, color: colors.success),
                title: Text(
                  'Retry Sync',
                  style: GoogleFonts.dmSans(
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
                subtitle: Text(
                  'Re-queue this transaction for the next sync',
                  style: GoogleFonts.dmSans(color: colors.textSecondary),
                ),
                onTap: () => Navigator.of(sheetContext).pop('retry'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: colors.danger,
                ),
                title: Text(
                  'Delete Queued Entry',
                  style: GoogleFonts.dmSans(
                    fontWeight: FontWeight.bold,
                    color: colors.danger,
                  ),
                ),
                subtitle: Text(
                  'Discard this transaction from local storage',
                  style: GoogleFonts.dmSans(color: colors.textSecondary),
                ),
                onTap: () => Navigator.of(sheetContext).pop('delete'),
              ),
            ],
          ),
        ),
      ),
    );

    if (action == 'retry') {
      final cacheService = ref.read(cacheServiceProvider);
      await cacheService.retryFailedTransaction(transaction.id);
      final userId = ref.read(authProvider).userId;
      if (userId != null) {
        final dio = ref.read(dioProvider);
        unawaited(
          cacheService
              .syncPendingTransactions(dio, userId)
              .catchError((_) => 0),
        );
      }
      ref.invalidate(paginatedTransactionsProvider);
      ref.invalidate(dashboardProvider);
      ref.invalidate(accountBalancesProvider);
      if (context.mounted) {
        KasyabaToast.showInfo(
          context,
          'Transaction re-queued for sync',
          icon: Icons.sync_rounded,
        );
      }
    } else if (action == 'delete') {
      final cacheService = ref.read(cacheServiceProvider);
      await cacheService.deleteOfflineTransaction(transaction.id);
      ref.invalidate(paginatedTransactionsProvider);
      ref.invalidate(dashboardProvider);
      ref.invalidate(accountBalancesProvider);
      if (context.mounted) {
        KasyabaToast.showInfo(
          context,
          'Offline transaction discarded',
          icon: Icons.delete_outline_rounded,
        );
      }
    }
    return;
  }

  if (transaction.isPendingSync) {
    KasyabaToast.showInfo(
      context,
      'Stored locally',
      subtitle: 'Will automatically sync once connected.',
      icon: Icons.cloud_queue_rounded,
    );
    return;
  }

  // A goal deposit is looked at here and managed on its goal.
  if (transaction.isGoalDeposit) {
    await showTransactionDetailSheet(
      context,
      transaction: transaction,
      partNote: ref.read(allocationProvider).valueOrNull?.noteFor(transaction),
    );
    return;
  }

  if (!ref.read(isOnlineProvider)) {
    await showKasyabaSheet<void>(
      context: context,
      builder: (sheetContext) => AppSheet(
        color: colors.card,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                transaction.isTransfer
                    ? 'Transfer options'
                    : 'Transaction options',
                style: GoogleFonts.bricolageGrotesque(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              const NeedsInternetNotice(
                message:
                    'Editing or deleting transactions needs an internet connection.',
              ),
              const SizedBox(height: 8),
              if (!transaction.isTransfer)
                ListTile(
                  enabled: false,
                  leading: Icon(
                    Icons.edit_rounded,
                    color: colors.textSecondary,
                  ),
                  title: Text(
                    'Edit transaction',
                    style: GoogleFonts.dmSans(
                      fontWeight: FontWeight.bold,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ListTile(
                enabled: false,
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: colors.textSecondary,
                ),
                title: Text(
                  transaction.isTransfer
                      ? 'Delete transfer'
                      : 'Delete transaction',
                  style: GoogleFonts.dmSans(
                    fontWeight: FontWeight.bold,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return;
  }

  final action = await showTransactionDetailSheet(
    context,
    transaction: transaction,
    partNote: ref.read(allocationProvider).valueOrNull?.noteFor(transaction),
  );

  if (!context.mounted || action == null) return;
  if (action == 'edit') {
    context.push('/transactions/edit', extra: transaction);
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: colors.card,
      title: Text(
        transaction.isTransfer ? 'Delete transfer?' : 'Delete transaction?',
        style: GoogleFonts.bricolageGrotesque(
          color: colors.textPrimary,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: Text(
        transaction.isTransfer
            ? 'This will restore the money to the source account and remove it from the destination account.'
            : 'This will remove it from your balances and reports.',
        style: GoogleFonts.dmSans(color: colors.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(
            'Cancel',
            style: GoogleFonts.dmSans(color: colors.textSecondary),
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: FilledButton.styleFrom(backgroundColor: colors.danger),
          child: Text(
            'Delete',
            style: GoogleFonts.dmSans(
              color: colors.onPrimaryButton,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    ),
  );
  if (!context.mounted || confirmed != true) return;

  try {
    await ref.read(transactionMutatorProvider).deleteTransaction(transaction);
    if (!context.mounted) return;
    KasyabaToast.showSuccess(context, 'Transaction deleted.');
  } catch (e) {
    if (!context.mounted) return;
    KasyabaToast.showError(
      context,
      friendlyErrorMessage(e, fallback: 'Could not delete the transaction.'),
    );
  }
}

/// ─────────────────────────────────────────────────────────────
///  Activity: month summary, filters, day groups and search
/// ─────────────────────────────────────────────────────────────

/// Recent searches, newest first. Saved on this device for each account.
final recentSearchesProvider = StateProvider<List<String>>((ref) => const []);

String _recentSearchesKey(String userId) => 'recent_searches_$userId';

const List<String> _filters = ['All', 'Expenses', 'Income', 'Moved'];

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  String _activeFilter = _filters.first;
  bool _isSearchOpen = false;
  final TextEditingController _searchController = TextEditingController();
  late DateTime _currentMonth;
  Timer? _searchDebounce;

  String? _searchCategory;
  String? _searchPart;
  DateTime? _searchDay;

  @override
  void initState() {
    super.initState();
    final from = ref.read(transactionFilterProvider).fromDate;
    final now = DateTime.now();
    _currentMonth = DateTime(from?.year ?? now.year, from?.month ?? now.month);
    _searchController.addListener(_onSearchChanged);
    // Show only the month in the header. Providers cannot change mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isSearchOpen) _showMonth(_currentMonth);
    });
  }

  /// Filters what is loaded at once, then asks the server for older matches
  /// when typing pauses.
  void _onSearchChanged() {
    if (!mounted) return;
    setState(() {});
    _searchDebounce?.cancel();
    if (!_isSearchOpen) return;
    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted || !_isSearchOpen) return;
      // Offline, only what is saved on the device can be searched.
      final term = ref.read(isOnlineProvider)
          ? _searchController.text.trim()
          : '';
      final filter = ref.read(transactionFilterProvider);
      if ((filter.search ?? '') == term) return;
      ref.read(transactionFilterProvider.notifier).state = filter.copyWith(
        page: 1,
        search: term.length > 100 ? term.substring(0, 100) : term,
      );
    });
  }

  Future<void> _loadRecentSearches() async {
    final userId = ref.read(authProvider).userId;
    if (userId == null || ref.read(recentSearchesProvider).isNotEmpty) return;
    try {
      final raw = await ref
          .read(secureStorageProvider)
          .readRaw(_recentSearchesKey(userId));
      if (!mounted || raw == null || raw.isEmpty) return;
      ref.read(recentSearchesProvider.notifier).state =
          (jsonDecode(raw) as List<dynamic>).cast<String>();
    } catch (_) {
      // Recent searches are only a convenience.
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _showMonth(DateTime month) {
    setState(() => _currentMonth = DateTime(month.year, month.month));
    final filter = ref.read(transactionFilterProvider);
    ref.read(transactionFilterProvider.notifier).state = filter.copyWith(
      page: 1,
      everything: true,
      fromDate: DateTime(month.year, month.month),
      toDate: DateTime(month.year, month.month + 1, 0, 23, 59, 59),
    );
  }

  void _showPage(int page) {
    final filter = ref.read(transactionFilterProvider);
    ref.read(transactionFilterProvider.notifier).state = filter.copyWith(
      page: page,
    );
  }

  void _openSearch() {
    AppHaptics.selectionClick();
    unawaited(_loadRecentSearches());
    setState(() => _isSearchOpen = true);
    // Search looks across months, newest first.
    final filter = ref.read(transactionFilterProvider);
    ref.read(transactionFilterProvider.notifier).state = filter.copyWith(
      page: 1,
      everything: true,
      clearDates: true,
    );
  }

  void _closeSearch() {
    _rememberSearch();
    _searchDebounce?.cancel();
    final filter = ref.read(transactionFilterProvider);
    ref.read(transactionFilterProvider.notifier).state = filter.copyWith(
      search: '',
    );
    _isSearchOpen = false;
    _searchController.clear();
    setState(() {
      _isSearchOpen = false;
      _searchCategory = null;
      _searchPart = null;
      _searchDay = null;
    });
    _showMonth(_currentMonth);
  }

  void _rememberSearch() {
    final term = _searchController.text.trim();
    if (term.isEmpty) return;
    final notifier = ref.read(recentSearchesProvider.notifier);
    notifier.state = [
      term,
      for (final other in notifier.state)
        if (other.toLowerCase() != term.toLowerCase()) other,
    ].take(6).toList();
    final userId = ref.read(authProvider).userId;
    if (userId != null) {
      unawaited(
        ref
            .read(secureStorageProvider)
            .writeRaw(_recentSearchesKey(userId), jsonEncode(notifier.state))
            .catchError((_) {}),
      );
    }
  }

  Future<void> _pickMonth() async {
    AppHaptics.selectionClick();
    final picked = await showMonthPickerSheet(context, selected: _currentMonth);
    if (picked != null && mounted) _showMonth(picked);
  }

  bool _matchesType(TransactionEntry t) => switch (_activeFilter) {
    'Expenses' => t.isExpense,
    'Income' => !t.isExpense && !t.isMovement,
    'Moved' => t.isMovement,
    _ => true,
  };

  bool _matchesSearch(TransactionEntry t) {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isNotEmpty &&
        !t.title.toLowerCase().contains(query) &&
        !t.categoryName.toLowerCase().contains(query) &&
        !(t.notes ?? '').toLowerCase().contains(query)) {
      return false;
    }
    if (_searchCategory != null && t.categoryName != _searchCategory) {
      return false;
    }
    if (_searchPart != null &&
        (t.isPartMove
            ? t.coveredFrom != _searchPart && t.bucketKey != _searchPart
            : (t.coveredFrom ?? t.bucketKey) != _searchPart)) {
      return false;
    }
    final day = _searchDay;
    return day == null || DateUtils.isSameDay(day, t.date);
  }

  /// Income adds, spending subtracts, and transfers move nothing in or out.
  static double _signed(TransactionEntry t) =>
      t.isMovement ? 0 : (t.isExpense ? -t.amount : t.amount);

  static String _signedMoney(double value) {
    return CurrencyFormatter.withSign(value > 0 ? '+' : '−', value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final paginatedAsync = ref.watch(paginatedTransactionsProvider);
    final isOnline = ref.watch(isOnlineProvider);
    final filter = ref.watch(transactionFilterProvider);
    final split = ref.watch(allocationProvider).valueOrNull;

    final page = paginatedAsync.valueOrNull;
    final transactions = page?.items ?? const <TransactionEntry>[];
    final visible = transactions
        .where(_isSearchOpen ? _matchesSearch : _matchesType)
        .toList();

    return Scaffold(
      backgroundColor: colors.canvas,
      body: KasyabaBackground(
        child: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: colors.textPrimary,
            backgroundColor: colors.card,
            onRefresh: () async =>
                ref.invalidate(paginatedTransactionsProvider),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                20,
                16,
                20,
                DashboardTokens.dockClearance,
              ),
              children: [
                if (_isSearchOpen)
                  ..._searchHeader(transactions, split?.parts ?? const [])
                else ...[
                  ..._monthHeader(transactions),
                  const PlannedDueCard(),
                ],
                if (!isOnline) ...[
                  OfflineStatusBadge(
                    snapshotKey: CacheService.transactionsKey(
                      page: filter.page,
                      from: filter.fromDate,
                      to: filter.toDate,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (paginatedAsync.hasError && transactions.isEmpty)
                  if (!isOnline)
                    const NeedsInternetNotice(
                      message:
                          "This month isn't saved on this device — reconnect to load it.",
                    )
                  else
                    KasyabaErrorCard(
                      message: friendlyErrorMessage(
                        paginatedAsync.error,
                        fallback: 'Could not load transactions.',
                      ),
                      onRetry: () =>
                          ref.invalidate(paginatedTransactionsProvider),
                    )
                else if (paginatedAsync.isLoading && transactions.isEmpty)
                  const KasyabaLoadingSkeleton(lines: 4)
                else if (_isSearchOpen)
                  ..._searchResults(visible, split)
                else if (visible.isEmpty)
                  _emptyState()
                else
                  ..._dayGroups(visible, split),
                if (page != null && page.totalPages > 1)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Newer',
                        onPressed: page.hasPrevPage
                            ? () => _showPage(page.page - 1)
                            : null,
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      Text(
                        'Page ${page.page} of ${page.totalPages}',
                        style: _muted(13),
                      ),
                      IconButton(
                        tooltip: 'Older',
                        onPressed: page.hasNextPage
                            ? () => _showPage(page.page + 1)
                            : null,
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  TextStyle _muted(double size) =>
      GoogleFonts.dmSans(fontSize: size, color: context.kColors.textSecondary);

  TextStyle _strong(double size, [Color? color]) => GoogleFonts.dmSans(
    fontSize: size,
    fontWeight: FontWeight.w700,
    color: color ?? context.kColors.textPrimary,
    fontFeatures: CurrencyFormatter.tabularFigures,
  );

  Widget _roundButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool filled = false,
  }) {
    final colors = context.kColors;
    return Semantics(
      button: true,
      label: label,
      child: SpringTouch(
        scaleDown: 0.9,
        onTap: onTap,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: filled ? colors.primaryButton : colors.card,
            border: filled ? null : Border.all(color: colors.cardBorder),
          ),
          child: Icon(
            icon,
            size: 22,
            color: filled ? colors.onPrimaryButton : colors.textPrimary,
          ),
        ),
      ),
    );
  }

  // ── Month view ─────────────────────────────────────────────────────

  List<Widget> _monthHeader(List<TransactionEntry> transactions) {
    final colors = context.kColors;
    // Totals cover the loaded page and skip planned or future entries,
    // matching the server's posted-only rule.
    final today = DateUtils.dateOnly(DateTime.now());
    var income = 0.0;
    var spent = 0.0;
    var incomeCount = 0;
    var spentCount = 0;
    var moved = 0.0;
    for (final t in transactions) {
      if (!DateUtils.isSameMonth(t.date, _currentMonth)) continue;
      if (t.status == 'planned' || DateUtils.dateOnly(t.date).isAfter(today)) {
        continue;
      }
      if (t.isGoalDeposit || t.isPartMove) {
        continue;
      } else if (t.isTransfer) {
        moved += t.amount;
      } else if (t.isExpense) {
        spent += t.amount;
        spentCount++;
      } else {
        income += t.amount;
        incomeCount++;
      }
    }

    return [
      Row(
        children: [
          Expanded(
            child: Text(
              'Activity',
              style: GoogleFonts.bricolageGrotesque(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          _roundButton(
            icon: Icons.search_rounded,
            label: 'Search transactions',
            onTap: _openSearch,
          ),
          const SizedBox(width: 10),
          _roundButton(
            icon: Icons.add_rounded,
            label: 'Add transaction',
            filled: true,
            onTap: () => context.push('/transactions/add'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          IconButton(
            tooltip: 'Previous month',
            visualDensity: VisualDensity.compact,
            onPressed: () => _showMonth(
              DateTime(_currentMonth.year, _currentMonth.month - 1),
            ),
            icon: Icon(Icons.chevron_left_rounded, color: colors.textPrimary),
          ),
          Flexible(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _pickMonth,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    Text(
                      DateFormat('MMMM yyyy').format(_currentMonth),
                      style: _strong(16),
                    ),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: colors.textPrimary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next month',
            visualDensity: VisualDensity.compact,
            onPressed: () => _showMonth(
              DateTime(_currentMonth.year, _currentMonth.month + 1),
            ),
            icon: Icon(Icons.chevron_right_rounded, color: colors.textPrimary),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    Text('Net ', style: _muted(13)),
                    Text(_signedMoney(income - spent), style: _strong(13)),
                    FormulaExamples.netThisMonth(income, spent),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: _totalCard(
              'Income',
              income,
              colors.success,
              FormulaExamples.incomeThisMonth(income, incomeCount),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _totalCard(
              'Spent',
              spent,
              colors.danger,
              FormulaExamples.spentThisMonthTotal(spent, spentCount),
            ),
          ),
        ],
      ),
      // Says where transfers went, since they are in neither total.
      if (moved > 0) ...[
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.swap_horiz_rounded,
                size: 16,
                color: colors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${CurrencyFormatter.format(moved)} was moved to goals or '
                  'between your own money. Moving money is not counted as '
                  'spent.',
                  style: _muted(12.5),
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      SlidingSegmentedPill(
        height: 48,
        pillRadius: 22,
        borderRadius: 28,
        items: _filters,
        selectedIndex: _filters.indexOf(_activeFilter),
        onChanged: (index) => setState(() => _activeFilter = _filters[index]),
      ),
      const SizedBox(height: 16),
    ];
  }

  Widget _totalCard(String label, double amount, Color color, Widget help) {
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(child: Text(label, style: _muted(12.5))),
              help,
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              CurrencyFormatter.format(amount),
              style: _strong(17, color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState() {
    final month = DateFormat('MMMM').format(_currentMonth);
    final kind = switch (_activeFilter) {
      'Expenses' => 'expenses',
      'Income' => 'income',
      'Moved' => 'moves',
      _ => 'transactions',
    };
    return KasyabaEmptyState(
      icon: Icons.receipt_long_outlined,
      title: 'No $kind in $month',
      message:
          'Add an expense or income and it will show up here, grouped by day.',
    );
  }

  List<Widget> _dayGroups(List<TransactionEntry> entries, SplitSummary? split) {
    final groups = <DateTime, List<TransactionEntry>>{};
    for (final t in entries) {
      groups.putIfAbsent(DateUtils.dateOnly(t.date), () => []).add(t);
    }
    final days = groups.keys.toList()..sort((a, b) => b.compareTo(a));
    final colors = context.kColors;

    return [
      for (final day in days) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  DateUtils.isSameDay(day, DateTime.now())
                      ? 'TODAY · ${DateFormat('MMM d').format(day).toUpperCase()}'
                      : DateFormat('MMM d').format(day).toUpperCase(),
                  style: _muted(
                    12,
                  ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1),
                ),
              ),
              Text(
                'Net ${_signedMoney(groups[day]!.fold(0.0, (sum, t) => sum + _signed(t)))}',
                style: _strong(
                  13,
                  groups[day]!.fold(0.0, (sum, t) => sum + _signed(t)) > 0
                      ? colors.success
                      : colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _rowCard(groups[day]!, split, showDate: false),
        const SizedBox(height: 14),
      ],
    ];
  }

  Widget _rowCard(
    List<TransactionEntry> entries,
    SplitSummary? split, {
    required bool showDate,
  }) {
    final colors = context.kColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Column(
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.divider),
            if (entries[i].isPartMove)
              _moveRow(entries[i], split, showDate)
            else
              _row(entries[i], split?.noteFor(entries[i]), showDate),
          ],
        ],
      ),
    );
  }

  /// Money moved between parts: a record only, so nothing happens on a tap.
  Widget _moveRow(TransactionEntry t, SplitSummary? split, bool showDate) {
    final colors = context.kColors;
    String name(String? key) => split?.part(key)?.name ?? 'a removed part';
    final why = switch (t.title) {
      'cover' => 'To make up what was short',
      'payback' => 'Paid back on payday',
      'leftover' => 'Left over from last month',
      'goal' => 'Put in a goal',
      _ => 'Moved by you',
    };

    return Padding(
      key: ValueKey('move-${t.id}'),
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.cardBorderStrong),
            ),
            child: Icon(
              Icons.compare_arrows_rounded,
              size: 20,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${name(t.coveredFrom)} → ${name(t.bucketKey)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _strong(15.5),
                ),
                Text(
                  [
                    why,
                    if (showDate) DateFormat('MMM d').format(t.date),
                  ].join(' · '),
                  style: _muted(12.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(CurrencyFormatter.format(t.amount), style: _strong(15)),
        ],
      ),
    );
  }

  Widget _row(TransactionEntry t, String? partNote, bool showDate) {
    final colors = context.kColors;
    final sign = t.isMovement ? '' : (t.isExpense ? '−' : '+');
    final color = t.isMovement
        ? colors.textPrimary
        : (t.isExpense ? colors.danger : colors.success);
    final tag = t.isSyncFailed
        ? 'Could not send'
        : t.isPendingSync
        ? 'Pending'
        : t.isAwaitingConfirmation
        ? 'To confirm'
        : t.isScheduled
        ? 'Planned'
        : t.isBill
        ? 'Bill'
        : t.isGoalDone
        ? 'Goal done'
        : t.isGoalPurchase
        ? 'Goal achieved'
        : null;
    final tagColor = t.isSyncFailed
        ? colors.danger
        : tag == 'Bill' || tag == 'Goal done' || tag == 'Goal achieved'
        ? colors.textSecondary
        : colors.warning;
    final destination = t.destinationName;
    final subtitle = [
      ?t.categoryUnderTitle,
      if (showDate) DateFormat('MMM d').format(t.date),
      if (destination != null) 'to $destination',
    ].join(' · ');

    return SpringTouch(
      scaleDown: 0.98,
      onTap: () => _showTransactionActions(context, ref, t),
      onLongPress: () => _showTransactionActions(context, ref, t),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: colors.cardBorderStrong),
              ),
              child: Icon(
                t.isGoalDeposit
                    ? Icons.savings_outlined
                    : t.isTransfer
                    ? Icons.swap_horiz_rounded
                    : CategoryIconHelper.getIcon(t.categoryName),
                size: 20,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Wraps, so a long part name drops under the title.
                  Wrap(
                    spacing: 6,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        t.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _strong(15.5),
                      ),
                      if (tag != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: tagColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(tag, style: _strong(10.5, tagColor)),
                        ),
                      if (partNote != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color:
                                (t.coveredFrom != null && !t.isGoalDeposit
                                        ? colors.danger
                                        : colors.textSecondary)
                                    .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            partNote,
                            style: _strong(
                              10.5,
                              t.coveredFrom != null && !t.isGoalDeposit
                                  ? colors.danger
                                  : colors.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _muted(12.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              CurrencyFormatter.withSign(sign, t.amount),
              style: _strong(15, color),
            ),
          ],
        ),
      ),
    );
  }

  // ── Search view ────────────────────────────────────────────────────

  List<Widget> _searchHeader(
    List<TransactionEntry> transactions,
    List<SplitPart> parts,
  ) {
    final colors = context.kColors;
    final categories = {for (final t in transactions) t.categoryName}.toList()
      ..sort();
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(26),
      borderSide: BorderSide(color: color),
    );

    return [
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('activity-search'),
              controller: _searchController,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _rememberSearch(),
              style: _muted(15).copyWith(color: colors.textPrimary),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: colors.card,
                hintText: 'Search transactions',
                hintStyle: _muted(15),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: colors.textSecondary,
                ),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        onPressed: _searchController.clear,
                        icon: Icon(
                          Icons.close_rounded,
                          color: colors.textSecondary,
                        ),
                      ),
                enabledBorder: border(colors.cardBorder),
                focusedBorder: border(colors.cardBorderStrong),
              ),
            ),
          ),
          TextButton(
            onPressed: _closeSearch,
            child: Text('Cancel', style: _strong(14)),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          _searchFilter(
            _searchCategory ?? 'Category',
            _searchCategory != null,
            () => _pickSearchOption('Category', {
              for (final name in categories) name: name,
            }, (value) => _searchCategory = value),
          ),
          _searchFilter(
            parts.where((p) => p.key == _searchPart).firstOrNull?.name ??
                'Part',
            _searchPart != null,
            () => _pickSearchOption('Part', {
              for (final p in parts) p.key: p.name,
            }, (value) => _searchPart = value),
          ),
          _searchFilter(
            _searchDay == null
                ? 'Date'
                : DateFormat('MMM d').format(_searchDay!),
            _searchDay != null,
            _pickSearchDay,
          ),
        ],
      ),
      const SizedBox(height: 14),
    ];
  }

  Widget _searchFilter(String label, bool active, VoidCallback onTap) {
    final colors = context.kColors;
    return ActionChip(
      onPressed: onTap,
      backgroundColor: active ? colors.primaryButton : colors.card,
      side: BorderSide(color: colors.cardBorder),
      shape: const StadiumBorder(),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: _strong(
              13,
              active ? colors.onPrimaryButton : colors.textPrimary,
            ),
          ),
          Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 18,
            color: active ? colors.onPrimaryButton : colors.textPrimary,
          ),
        ],
      ),
    );
  }

  /// An empty string stands for "Any", which clears the filter.
  Future<void> _pickSearchOption(
    String title,
    Map<String, String> options,
    void Function(String?) apply,
  ) async {
    final picked = await showKasyabaSheet<String>(
      context: context,
      builder: (sheetContext) => AppSheet(
        color: sheetContext.kColors.card,
        child: Column(
          children: [
            for (final entry in {
              '': 'Any ${title.toLowerCase()}',
              ...options,
            }.entries)
              ListTile(
                title: Text(entry.value, style: _strong(15)),
                onTap: () => Navigator.of(sheetContext).pop(entry.key),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() => apply(picked.isEmpty ? null : picked));
    }
  }

  /// Picking the selected day again clears it.
  Future<void> _pickSearchDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _searchDay ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100, 12, 31),
      helpText: 'Show one day (pick it again to clear)',
      builder: (ctx, child) => Theme(
        data: kasyabaDatePickerTheme(ctx),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked == null || !mounted) return;
    setState(
      () =>
          _searchDay = DateUtils.isSameDay(picked, _searchDay) ? null : picked,
    );
  }

  List<Widget> _searchResults(
    List<TransactionEntry> results,
    SplitSummary? split,
  ) {
    final recent = ref.watch(recentSearchesProvider);
    final total = results.fold(0.0, (sum, t) => sum + _signed(t));
    final isSearching =
        _searchController.text.trim().isNotEmpty ||
        _searchCategory != null ||
        _searchPart != null ||
        _searchDay != null;
    final label = _muted(
      12,
    ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1);

    return [
      if (isSearching) ...[
        Row(
          children: [
            Expanded(
              child: Text(
                '${results.length} ${results.length == 1 ? 'RESULT' : 'RESULTS'}',
                style: label,
              ),
            ),
            if (results.isNotEmpty)
              Text(
                '${_signedMoney(total)} total',
                style: _strong(
                  13,
                  total < 0
                      ? context.kColors.danger
                      : context.kColors.textPrimary,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (results.isNotEmpty) _rowCard(results, split, showDate: true),
        const SizedBox(height: 18),
      ],
      if (recent.isNotEmpty) ...[
        Text('RECENT SEARCHES', style: label),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final term in recent)
              ActionChip(
                label: Text(term, style: _strong(13)),
                backgroundColor: context.kColors.card,
                side: BorderSide(color: context.kColors.cardBorder),
                shape: const StadiumBorder(),
                onPressed: () => _searchController.text = term,
              ),
          ],
        ),
      ],
    ];
  }
}
