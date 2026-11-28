import 'package:flutter_test/flutter_test.dart';
import 'package:kasyaba/core/providers/api_providers.dart';
import 'package:kasyaba/core/utils/category_groups.dart';

const _food = Category(id: '1', name: 'Food', iconKey: 'restaurant');
const _pet = Category(id: '2', name: 'Pet food', iconKey: 'home@shopping');
const _coffee = Category(id: '3', name: 'coffee');

void main() {
  test('a saved group wins over the name', () {
    expect(groupOfCategory(_pet), CategoryGroup.shopping);
    expect(categoryIconName(_pet.iconKey), 'home');
  });

  test('categories without a saved group are grouped by name', () {
    expect(groupOfCategory(_food), CategoryGroup.food);
    expect(
      groupOfCategory(const Category(id: '4', name: 'Healthcare')),
      CategoryGroup.other,
    );
  });

  test('suggestions never duplicate a category the user already has', () {
    final food = groupCategories([_food, _coffee])[CategoryGroup.food]!;
    expect(food.where((c) => c.name.toLowerCase() == 'coffee'), hasLength(1));
    expect(food.map((c) => c.name), contains('Groceries'));
  });

  test('search keeps only matching groups', () {
    final grouped = groupCategories([_food, _pet], query: 'pet');
    expect(grouped.keys, [CategoryGroup.shopping]);
    expect(grouped.values.single.single.name, 'Pet food');
  });
}
