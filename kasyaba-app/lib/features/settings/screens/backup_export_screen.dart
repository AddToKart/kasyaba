import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../app/theme/kasyaba_tokens.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../../../shared/widgets/kasyaba_card.dart';
import '../../../shared/widgets/motion_components.dart';
import '../../../shared/widgets/offline_status.dart';
import '../../../shared/widgets/pill_button.dart';
import '../widgets/data_backup_sheets.dart';

class BackupExportScreen extends ConsumerStatefulWidget {
  const BackupExportScreen({super.key});

  @override
  ConsumerState<BackupExportScreen> createState() => _BackupExportScreenState();
}

class _BackupExportScreenState extends ConsumerState<BackupExportScreen> {
  String _lastBackupLabel = 'Never';

  @override
  void initState() {
    super.initState();
    _loadLastBackup();
  }

  Future<void> _loadLastBackup() async {
    var label = 'Never';
    try {
      final raw = await ref
          .read(secureStorageProvider)
          .readRaw(lastBackupAtKey);
      final parsed = raw == null ? null : DateTime.tryParse(raw.trim());
      if (parsed != null) {
        label = DateFormat('MMM d, yyyy • h:mm a').format(parsed.toLocal());
      }
    } catch (_) {
      label = 'Never';
    }
    if (mounted) {
      setState(() => _lastBackupLabel = label);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOnline = ref.watch(isOnlineProvider);
    return Scaffold(
      backgroundColor: context.kColors.canvas,
      body: Container(
        decoration: BoxDecoration(gradient: context.kColors.backgroundGradient),
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, KasyabaTokens.dockClearance),
            children: [
              FadeSlideEntrance.staggered(
                index: 0,
                child: Row(
                  children: [
                    SpringTouch(
                      onTap: () => context.pop(),
                      child: Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          color: context.kColors.card,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: context.kColors.cardBorder,
                            width: 1,
                          ),
                        ),
                        child: Icon(
                          Icons.chevron_left_rounded,
                          color: context.kColors.textPrimary,
                          size: 26,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Text(
                      'Download data',
                      style: GoogleFonts.bricolageGrotesque(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: context.kColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (!isOnline) ...[
                const NeedsInternetNotice(
                  message:
                      'Downloading and restoring need a connection. Your saved data stays readable offline.',
                ),
                const SizedBox(height: 14),
              ],
              FadeSlideEntrance.staggered(
                index: 1,
                child: KasyabaCard(
                  variant: KasyabaCardVariant.hero,
                  padding: const EdgeInsets.all(19),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Last download',
                        style: GoogleFonts.dmSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                          color: context.kColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _lastBackupLabel,
                        style: GoogleFonts.bricolageGrotesque(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: context.kColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Keep a copy so you do not lose your records if you change phones.',
                        style: GoogleFonts.dmSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                          color: context.kColors.textSecondary,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FadeSlideEntrance.staggered(
                index: 2,
                child: _BackupActionCard(
                  icon: Icons.file_download_outlined,
                  title: 'All your data',
                  description:
                      'Accounts, transactions, goals and bills in one file (JSON) that you can restore.',
                  actionLabel: 'Download data',
                  primary: true,
                  onPressed: !isOnline
                      ? null
                      : () async {
                          await showExportBackupSheet(context, ref);
                          if (mounted) _loadLastBackup();
                        },
                ),
              ),
              const SizedBox(height: 14),
              FadeSlideEntrance.staggered(
                index: 3,
                child: _BackupActionCard(
                  icon: Icons.file_upload_outlined,
                  title: 'Restore',
                  description:
                      'Load a file you downloaded. We check it before changing anything.',
                  actionLabel: 'Choose file',
                  primary: false,
                  onPressed: isOnline ? () => showRestoreBackupSheet(context, ref) : null,
                ),
              ),
              const SizedBox(height: 14),
              FadeSlideEntrance.staggered(
                index: 4,
                child: _BackupActionCard(
                  icon: Icons.table_chart_outlined,
                  title: 'Transactions only',
                  description:
                      'A spreadsheet (CSV) for Excel or Google Sheets.',
                  actionLabel: 'Download transactions',
                  primary: false,
                  onPressed: isOnline ? () => showExportCsvSheet(context, ref) : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BackupActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final String actionLabel;
  final bool primary;
  final VoidCallback? onPressed;

  const _BackupActionCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.primary,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return KasyabaCard(
      padding: const EdgeInsets.all(19),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: context.kColors.cardBorderStrong, width: 1),
                ),
                child: Center(
                  child: Icon(
                    icon,
                    color: context.kColors.textPrimary,
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.dmSans(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: context.kColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: GoogleFonts.dmSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: context.kColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          PillButton(
            label: actionLabel,
            onPressed: onPressed,
            variant: primary
                ? PillButtonVariant.primary
                : PillButtonVariant.secondary,
          ),
        ],
      ),
    );
  }
}
