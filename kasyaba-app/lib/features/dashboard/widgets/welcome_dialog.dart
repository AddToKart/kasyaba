import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../shared/widgets/pill_button.dart';

const List<(IconData, String, String)> _tips = [
  (Icons.add_rounded, 'Log money in and out', 'Expense and Income on Home'),
  (
    Icons.info_outline_rounded,
    'Know your money after bills',
    'One total until your next pay, and how it is calculated',
  ),
  (Icons.trending_up_rounded, 'Check before you buy', 'KasyaBa? says if it fits'),
  (Icons.track_changes_rounded, 'Plan ahead', 'Budgets, goals, and bills'),
];

/// Shown once, on Home, right after onboarding is finished.
Future<void> showWelcomeDialog(BuildContext context, {required String name}) {
  final firstName = name.trim().split(' ').first;

  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final colors = dialogContext.kColors;
      TextStyle muted(double size) => GoogleFonts.dmSans(
        fontSize: size,
        color: colors.textSecondary,
      );

      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Dialog(
          backgroundColor: colors.card,
          insetPadding: const EdgeInsets.all(20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(32),
            side: BorderSide(color: colors.cardBorderStrong),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: CircleAvatar(
                    radius: 32,
                    backgroundColor: colors.dockSelected,
                    child: Icon(
                      Icons.check_rounded,
                      color: colors.onDockSelected,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  firstName.isEmpty
                      ? 'You are all set!'
                      : 'You are all set, $firstName!',
                  style: GoogleFonts.bricolageGrotesque(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                Text('Here is what you can do now:', style: muted(14)),
                const SizedBox(height: 10),
                for (final (icon, title, subtitle) in _tips)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: colors.cardBorderStrong),
                          ),
                          child: Icon(icon, color: colors.textPrimary),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: GoogleFonts.dmSans(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: colors.textPrimary,
                                ),
                              ),
                              Text(subtitle, style: muted(13)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                PillButton(
                  label: 'Start using KasyaBa?',
                  onPressed: () => Navigator.of(dialogContext).pop(),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
