import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'router/router.dart';
import 'theme/kasyaba_color_scheme.dart';
import 'theme/kasyaba_tokens.dart';
import '../core/connectivity/connectivity_service.dart';
import '../core/database/offline_sync_service.dart';
import '../core/notifications/bill_reminder_sync.dart';
import '../core/notifications/notification_sync.dart';
import '../core/providers/api_providers.dart';
import '../core/providers/session_refresh_provider.dart';
import '../core/providers/theme_provider.dart';
import 'theme/app_theme.dart';

class KasyabaApp extends ConsumerStatefulWidget {
  const KasyabaApp({super.key});

  @override
  ConsumerState<KasyabaApp> createState() => _KasyabaAppState();
}

class _KasyabaAppState extends ConsumerState<KasyabaApp>
    with WidgetsBindingObserver {
  /// The offline notice was closed. It comes back the next time the phone goes
  /// offline.
  bool _offlineNoticeClosed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      invalidateOnResume(ref);
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final isOnline = ref.watch(isOnlineProvider);
    ref.listen<bool>(isOnlineProvider, (_, online) {
      if (online && _offlineNoticeClosed) {
        setState(() => _offlineNoticeClosed = false);
      }
    });
    final themeMode = ref.watch(themeModeProvider);
    ref.watch(offlineSyncProvider);
    ref.watch(billReminderSyncProvider);
    ref.watch(paydayReminderSyncProvider);
    ref.watch(alertNotificationSyncProvider);
    ref.watch(goalMilestoneSyncProvider);
    ref.watch(weeklySummarySyncProvider);
    ref.watch(habitReminderSyncProvider);
    ref.watch(accountBootstrapProvider);
    ref.watch(sessionDataResetProvider);

    return MaterialApp.router(
      title: 'KasyaBa?',
      debugShowCheckedModeBanner: false,
      theme: AppTheme().light,
      darkTheme: AppTheme().dark,
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) {
        final colors = context.kColors;
        return Stack(
          children: [
            child ?? const SizedBox.shrink(),
            if (!isOnline && !_offlineNoticeClosed)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Material(
                  elevation: 4,
                  color: Colors.transparent,
                  child: Container(
                    padding: EdgeInsets.only(
                      top: MediaQuery.paddingOf(context).top + 4,
                      bottom: 8,
                      left: 16,
                      right: 16,
                    ),
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(
                        KasyabaTokens.radiusDialog,
                      ),
                      border: Border.all(color: colors.danger),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.wifi_off_rounded,
                          color: colors.danger,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Offline — showing saved data. Changes you record '
                            'will sync when you reconnect.',
                            style: GoogleFonts.dmSans(
                              color: colors.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        // It sits over the top of the screen, so it can be
                        // closed to reach what is behind it.
                        Semantics(
                          button: true,
                          label: 'Close offline notice',
                          child: InkResponse(
                            key: const ValueKey('offline-notice-close'),
                            radius: 22,
                            onTap: () =>
                                setState(() => _offlineNoticeClosed = true),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Icon(
                                Icons.close_rounded,
                                color: colors.textSecondary,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
