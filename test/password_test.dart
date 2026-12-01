import 'package:flutter_test/flutter_test.dart';
import 'package:kusinai/logic/auth.dart';

void main() {
  test('new passwords need 8 characters with letters and numbers', () {
    expect(passwordProblem('abc123'), 'Use at least 8 characters.');
    expect(passwordProblem('abcdefgh'), 'Mix letters and numbers.');
    expect(passwordProblem('12345678'), 'Mix letters and numbers.');
    expect(passwordProblem('adobo2024'), isNull);
  });

  test('strength grows with length and variety', () {
    expect(passwordStrength(''), 0);
    expect(passwordStrength('abc'), 1);
    expect(passwordStrength('adobo2024'), 2);
    expect(passwordStrength('Sinigang-na-Baboy-2024'), 3);
  });
}
