import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/data/recipe_meta.dart';

void main() {
  test('amounts scale with the servings', () {
    expect(scaleAmount('½ cup', 2), '1 cup');
    expect(scaleAmount('1 piece', 2), '2 pieces');
    expect(scaleAmount('2 pieces', 0.5), '1 piece');
    expect(scaleAmount('500g', 1.5), '750g');
    expect(scaleAmount('1.5 kg', 2), '3 kg');
    expect(scaleAmount('1½ cups', 2), '3 cups');
    expect(scaleAmount('3 to 5 pieces', 2), '6 to 10 pieces');
    expect(scaleAmount('1 can (390g)', 2), '2 cans (390g)');
    expect(scaleAmount('3 tbsp', 0.5), '1½ tbsp');
    expect(scaleAmount('for frying', 3), 'for frying');
    expect(scaleAmount('1 bunch', 2), '2 bunches');
    expect(scaleAmount('1 tsp', 1), '1 tsp');
  });
}
