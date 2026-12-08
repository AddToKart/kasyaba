import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../app/theme/app_motion.dart';
import '../../app/theme/kasyaba_color_scheme.dart';
import '../../core/utils/validated_input.dart';
import '../../features/transactions/widgets/category_picker_sheet.dart';

/// The popup used to add a bill, a budget or a goal: a panel over the dimmed
/// screen with a handle, a title, a close button and a scrolling form. Show it
/// on a see-through route.
class KasyabaPopupForm extends StatelessWidget {
  final String title;
  final VoidCallback onClose;
  final List<Widget> children;
  final GlobalKey<FormState>? formKey;

  const KasyabaPopupForm({
    super.key,
    required this.title,
    required this.onClose,
    required this.children,
    this.formKey,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: colors.icon.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: GoogleFonts.bricolageGrotesque(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                ),
              ),
            ),
            IconButton.outlined(
              tooltip: 'Close',
              onPressed: () {
                AppHaptics.selectionClick();
                onClose();
              },
              icon: Icon(Icons.close_rounded, color: colors.textPrimary),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...children,
      ],
    );

    return Theme(
      data: Theme.of(context).copyWith(
        inputDecorationTheme: const InputDecorationTheme(
          filled: false,
          fillColor: Colors.transparent,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              children: [
                // The dimmed area above the popup closes it.
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Dismiss',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onClose,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: constraints.maxHeight > 24
                        ? constraints.maxHeight - 24
                        : constraints.maxHeight,
                  ),
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(32),
                      ),
                      border: Border(
                        top: BorderSide(color: colors.cardBorderStrong),
                      ),
                    ),
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        12,
                        20,
                        16 + MediaQuery.paddingOf(context).bottom,
                      ),
                      child: formKey == null
                          ? column
                          : Form(key: formKey, child: column),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The large amount at the top of a popup form, with an optional line below it
/// such as the item's name.
class PopupAmountCard extends StatelessWidget {
  final Key fieldKey;
  final TextEditingController controller;
  final List<TextInputFormatter> inputFormatters;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;
  final Widget below;

  const PopupAmountCard({
    super.key,
    required this.fieldKey,
    required this.controller,
    required this.inputFormatters,
    required this.below,
    this.onChanged,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final style = GoogleFonts.bricolageGrotesque(
      fontSize: 44,
      fontWeight: FontWeight.bold,
      color: colors.textPrimary,
      height: 1.1,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 21, vertical: 16),
      decoration: BoxDecoration(
        color: colors.cardHero,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: colors.cardBorderStrong),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '₱',
                style: GoogleFonts.bricolageGrotesque(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: IntrinsicWidth(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 96),
                    child: TextFormField(
                      key: fieldKey,
                      controller: controller,
                      inputFormatters: inputFormatters,
                      keyboardType: kAmountKeyboard,
                      onChanged: onChanged,
                      validator: validator,
                      style: style,
                      cursorColor: colors.textPrimary,
                      decoration: InputDecoration(
                        hintText: '0',
                        hintStyle: style.copyWith(
                          color: colors.textPrimary.withValues(alpha: 0.35),
                        ),
                        // A validation message wraps instead of being cut off.
                        errorMaxLines: 3,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          below,
        ],
      ),
    );
  }
}

/// The name typed under the amount.
class PopupNameField extends StatelessWidget {
  final Key fieldKey;
  final TextEditingController controller;
  final String hint;
  final int maxLength;
  final ValueChanged<String>? onChanged;

  const PopupNameField({
    super.key,
    required this.fieldKey,
    required this.controller,
    required this.hint,
    required this.maxLength,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    return TextFormField(
      key: fieldKey,
      controller: controller,
      textAlign: TextAlign.center,
      textCapitalization: TextCapitalization.sentences,
      maxLength: maxLength,
      onChanged: onChanged,
      buildCounter:
          (context, {required currentLength, required isFocused, maxLength}) =>
              null,
      style: GoogleFonts.dmSans(
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: colors.textPrimary,
      ),
      cursorColor: colors.textPrimary,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.dmSans(
          fontSize: 15,
          color: colors.textSecondary,
        ),
      ),
    );
  }
}

/// A rounded row with a label on the left, as used for dates and categories.
class PopupRowCard extends StatelessWidget {
  final String label;
  final Widget child;

  const PopupRowCard({super.key, required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    return Container(
      constraints: const BoxConstraints(minHeight: 58),
      padding: const EdgeInsets.symmetric(horizontal: 21, vertical: 8),
      decoration: BoxDecoration(
        color: colors.inputFill,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: colors.cardBorder, width: 1),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: GoogleFonts.dmSans(
                fontSize: 14,
                color: colors.textSecondary,
              ),
            ),
          ),
          // So that a long label never runs into its value.
          const SizedBox(width: 10),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// The small uppercase heading above a group of choices in a popup form.
class PopupSectionLabel extends StatelessWidget {
  final String text;

  const PopupSectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      style: GoogleFonts.dmSans(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 1,
        color: context.kColors.textSecondary,
      ),
    ),
  );
}

/// A few common names to tap, then "Others" at the end. Tapping "Others" shows
/// a box to type the name. [controller] always holds the name that will be
/// saved.
class PopupQuickPicks extends StatelessWidget {
  final String label;
  final List<String> options;
  final TextEditingController controller;

  /// True once "Others" is chosen, or the saved name is not one of [options].
  final bool othersOpen;
  final ValueChanged<String> onPick;
  final VoidCallback onOthers;
  final ValueChanged<String>? onTyped;
  final Key? nameFieldKey;
  final String nameLabel;
  final String nameHint;
  final int maxLength;

  const PopupQuickPicks({
    super.key,
    required this.label,
    required this.options,
    required this.controller,
    required this.othersOpen,
    required this.onPick,
    required this.onOthers,
    required this.nameLabel,
    required this.nameHint,
    required this.maxLength,
    this.onTyped,
    this.nameFieldKey,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final valueStyle = GoogleFonts.dmSans(
      fontSize: 16,
      fontWeight: FontWeight.bold,
      color: colors.textPrimary,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PopupSectionLabel(label),
        Wrap(
          spacing: 8,
          runSpacing: 10,
          children: [
            for (final name in options)
              CategoryChoicePill(
                label: name,
                isSelected: !othersOpen && controller.text.trim() == name,
                onTap: () => onPick(name),
              ),
            CategoryChoicePill(
              key: const ValueKey('quick-pick-others'),
              label: 'Others',
              isSelected: othersOpen,
              onTap: onOthers,
            ),
          ],
        ),
        if (othersOpen) ...[
          const SizedBox(height: 14),
          PopupRowCard(
            label: nameLabel,
            child: TextField(
              key: nameFieldKey,
              controller: controller,
              textCapitalization: TextCapitalization.sentences,
              maxLength: maxLength,
              onChanged: onTyped,
              buildCounter:
                  (
                    context, {
                    required currentLength,
                    required isFocused,
                    maxLength,
                  }) => null,
              style: valueStyle,
              cursorColor: colors.textPrimary,
              decoration: InputDecoration(
                isDense: true,
                hintText: nameHint,
                hintStyle: GoogleFonts.dmSans(
                  fontSize: 16,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
