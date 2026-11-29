import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/theme/kasyaba_color_scheme.dart';
import '../../../core/api/api_client.dart';
import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/providers/api_providers.dart';
import '../../../core/utils/category_groups.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/kasyaba_toast.dart';
import '../../../shared/widgets/pill_button.dart';

const Map<String, IconData> kCategoryIconChoices = {
  'restaurant': Icons.restaurant_rounded,
  'shopping_cart': Icons.shopping_bag_outlined,
  'directions_car': Icons.directions_car_outlined,
  'home': Icons.home_outlined,
  'favorite': Icons.favorite_border_rounded,
  'movie': Icons.movie_outlined,
  'school': Icons.school_outlined,
  'bolt': Icons.bolt_outlined,
};

/// Grouped, searchable category picker. Returns null when dismissed.
Future<Category?> showCategoryPickerSheet(
  BuildContext context, {
  required String? selectedName,
}) {
  return showKasyabaSheet<Category>(
    context: context,
    builder: (_) => _CategoryPickerSheet(selectedName: selectedName),
  );
}

class _CategoryPickerSheet extends ConsumerStatefulWidget {
  final String? selectedName;

  const _CategoryPickerSheet({required this.selectedName});

  @override
  ConsumerState<_CategoryPickerSheet> createState() =>
      _CategoryPickerSheetState();
}

class _CategoryPickerSheetState extends ConsumerState<_CategoryPickerSheet> {
  String _query = '';

  Future<void> _addNew(CategoryGroup group, List<Category> existing) async {
    final created = await showKasyabaSheet<Category>(
      context: context,
      builder: (_) =>
          _NewCategorySheet(initialGroup: group, existing: existing),
    );
    if (created != null && mounted) Navigator.of(context).pop(created);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final fetched = ref.watch(categoriesProvider).valueOrNull;
    final categories = (fetched == null || fetched.isEmpty)
        ? defaultCategoriesList
        : fetched;
    final isOnline = ref.watch(isOnlineProvider);
    final grouped = groupCategories(categories, query: _query);

    return AppSheet(
      color: colors.card,
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Select category', style: _title(context)),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('category-search'),
            onChanged: (value) => setState(() => _query = value),
            style: GoogleFonts.dmSans(color: colors.textPrimary),
            decoration: _fieldDecoration(
              context,
              hint: 'Search category',
              icon: Icons.search_rounded,
            ),
          ),
          if (grouped.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'No category matches "$_query".',
                style: GoogleFonts.dmSans(color: colors.textSecondary),
              ),
            ),
          for (final entry in grouped.entries) ...[
            const SizedBox(height: 16),
            Text(
              entry.key.label,
              style: GoogleFonts.dmSans(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 10,
              children: [
                for (final category in entry.value)
                  CategoryChoicePill(
                    label: category.name,
                    isSelected: category.name == widget.selectedName,
                    icon: _customIcon(category),
                    onTap: () => Navigator.of(context).pop(category),
                  ),
                if (_query.isEmpty)
                  CategoryChoicePill(
                    label: 'Add more',
                    isSelected: false,
                    icon: Icons.add_rounded,
                    onTap: isOnline
                        ? () => _addNew(entry.key, categories)
                        : null,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// The icon the user chose for a custom category.
  IconData? _customIcon(Category category) => category.iconKey.contains('@')
      ? kCategoryIconChoices[categoryIconName(category.iconKey)]
      : null;
}

class _NewCategorySheet extends ConsumerStatefulWidget {
  final CategoryGroup initialGroup;
  final List<Category> existing;

  const _NewCategorySheet({required this.initialGroup, required this.existing});

  @override
  ConsumerState<_NewCategorySheet> createState() => _NewCategorySheetState();
}

class _NewCategorySheetState extends ConsumerState<_NewCategorySheet> {
  final _name = TextEditingController();
  late CategoryGroup _group = widget.initialGroup;
  String _icon = kCategoryIconChoices.keys.first;
  bool _isSaving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a category name.');
      return;
    }
    // Names are unique per user, so reuse an existing category.
    for (final category in widget.existing) {
      if (category.name.trim().toLowerCase() == name.toLowerCase()) {
        Navigator.of(context).pop(category);
        return;
      }
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final iconKey = encodeCategoryIconKey(_icon, _group);
      final response = await ref
          .read(dioProvider)
          .post(
            '/expense-categories',
            data: {'name': name, 'iconKey': iconKey},
          );
      final id = response.data['data']?['id']?.toString();
      if (id == null || id.isEmpty) {
        throw StateError('The server did not return the new category.');
      }
      ref.invalidate(categoriesProvider);
      if (mounted) {
        KasyabaToast.showSuccess(context, '$name added to ${_group.label}');
        Navigator.of(context).pop(
          Category(id: id, name: name, iconKey: iconKey),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = friendlyErrorMessage(
          e,
          fallback: 'Could not add the category. Please try again.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;

    return AppSheet(
      color: colors.card,
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('New category', style: _title(context))),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded, color: colors.textPrimary),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('category-name'),
            controller: _name,
            maxLength: 100,
            textCapitalization: TextCapitalization.sentences,
            style: GoogleFonts.dmSans(color: colors.textPrimary),
            decoration: _fieldDecoration(context, hint: 'Name'),
          ),
          _label(context, 'ICON'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in kCategoryIconChoices.entries)
                Semantics(
                  button: true,
                  selected: entry.key == _icon,
                  label: 'Icon ${entry.key}',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _icon = entry.key),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: entry.key == _icon ? colors.primaryButton : null,
                        border: Border.all(color: colors.cardBorderStrong),
                      ),
                      child: Icon(
                        entry.value,
                        size: 20,
                        color: entry.key == _icon
                            ? colors.onPrimaryButton
                            : colors.textPrimary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _label(context, 'GROUP'),
          Wrap(
            spacing: 8,
            runSpacing: 10,
            children: [
              for (final group in CategoryGroup.values)
                CategoryChoicePill(
                  label: group.label,
                  isSelected: group == _group,
                  onTap: () => setState(() => _group = group),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: GoogleFonts.dmSans(color: colors.danger)),
          ],
          const SizedBox(height: 18),
          PillButton(
            label: 'Add category',
            isLoading: _isSaving,
            onPressed: _isSaving ? null : _save,
          ),
        ],
      ),
    );
  }

  Widget _label(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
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

/// Pill used for categories, income sources and fee presets.
class CategoryChoicePill extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback? onTap;
  final IconData? icon;

  const CategoryChoicePill({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.kColors;
    final foreground = isSelected ? colors.onPrimaryButton : colors.textPrimary;

    return Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? colors.primaryButton : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isSelected
                  ? colors.primaryButton
                  : colors.cardBorderStrong,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: foreground),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

TextStyle _title(BuildContext context) => GoogleFonts.bricolageGrotesque(
  fontSize: 20,
  fontWeight: FontWeight.w700,
  color: context.kColors.textPrimary,
);

InputDecoration _fieldDecoration(
  BuildContext context, {
  required String hint,
  IconData? icon,
}) {
  final colors = context.kColors;
  OutlineInputBorder border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(24),
    borderSide: BorderSide(color: color),
  );
  return InputDecoration(
    isDense: true,
    filled: true,
    fillColor: colors.canvas,
    counterText: '',
    hintText: hint,
    hintStyle: GoogleFonts.dmSans(color: colors.textSecondary),
    prefixIcon: icon == null
        ? null
        : Icon(icon, color: colors.textSecondary),
    enabledBorder: border(colors.cardBorder),
    focusedBorder: border(colors.cardBorderStrong),
  );
}
