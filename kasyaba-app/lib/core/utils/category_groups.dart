import '../providers/api_providers.dart';

/// Category groups for the picker.
///
/// The server stores only a name and a free-text `iconKey`, so a custom
/// category keeps its chosen group there as `<icon>@<group>`. Categories
/// without that suffix are grouped by name. This needs no database change and
/// older app versions, which never read `iconKey`, are unaffected.
enum CategoryGroup {
  food('food', 'Food & Drinks'),
  bills('bills', 'Bills & Utilities'),
  shopping('shopping', 'Shopping'),
  transport('transport', 'Transportation'),
  other('other', 'Other');

  const CategoryGroup(this.key, this.label);

  final String key;
  final String label;
}

/// Prefix of the placeholder id for a suggestion the user has not used yet.
/// The category is created on the server the first time it is saved.
const String kSuggestedCategoryPrefix = 'suggested:';

const Map<CategoryGroup, List<String>> _suggestions = {
  CategoryGroup.food: ['Groceries', 'Eating out', 'Coffee'],
  CategoryGroup.bills: ['Water', 'Electricity', 'Internet', 'Phone'],
  CategoryGroup.shopping: ['Personal Items', 'Houseware', 'Makeup'],
  CategoryGroup.transport: ['Vehicle Maintenance', 'Fare'],
};

const Map<CategoryGroup, List<String>> _keywords = {
  CategoryGroup.food: ['food', 'dining', 'grocer', 'eating', 'coffee', 'snack'],
  CategoryGroup.bills: [
    'amorti',
    'loan',
    'utilit',
    'bill',
    'rent',
    'water',
    'electric',
    'internet',
    'phone',
    'subscription',
  ],
  CategoryGroup.shopping: ['shop', 'personal', 'houseware', 'makeup', 'cloth'],
  CategoryGroup.transport: ['transport', 'vehicle', 'fare', 'fuel', 'commute'],
};

String encodeCategoryIconKey(String icon, CategoryGroup group) =>
    '$icon@${group.key}';

/// The icon part of an `iconKey`, without any group suffix.
String categoryIconName(String iconKey) => iconKey.split('@').first;

CategoryGroup groupOfCategory(Category category) {
  final at = category.iconKey.indexOf('@');
  if (at >= 0) {
    final key = category.iconKey.substring(at + 1);
    for (final group in CategoryGroup.values) {
      if (group.key == key) return group;
    }
  }
  final name = category.name.toLowerCase();
  for (final entry in _keywords.entries) {
    if (entry.value.any(name.contains)) return entry.key;
  }
  return CategoryGroup.other;
}

/// Every group with the user's categories first, then unused suggestions.
/// [query] filters by name; groups left empty by it are dropped.
Map<CategoryGroup, List<Category>> groupCategories(
  List<Category> categories, {
  String query = '',
}) {
  final taken = {for (final c in categories) c.name.trim().toLowerCase()};
  final grouped = {
    for (final group in CategoryGroup.values) group: <Category>[],
  };
  for (final category in categories) {
    grouped[groupOfCategory(category)]!.add(category);
  }
  for (final entry in _suggestions.entries) {
    for (final name in entry.value) {
      if (taken.contains(name.toLowerCase())) continue;
      grouped[entry.key]!.add(
        Category(
          id: '$kSuggestedCategoryPrefix$name',
          name: name,
          iconKey: encodeCategoryIconKey('receipt', entry.key),
        ),
      );
    }
  }

  final needle = query.trim().toLowerCase();
  if (needle.isNotEmpty) {
    for (final list in grouped.values) {
      list.removeWhere((c) => !c.name.toLowerCase().contains(needle));
    }
    grouped.removeWhere((_, list) => list.isEmpty);
  }
  return grouped;
}
