import 'package:advanced_calculator/calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('приоритет и скобки', () {
    expect(Calculator.evaluate('12 + 5 × 3'), 27);
    expect(Calculator.evaluate('(12 + 5) × 3'), 51);
    expect(Calculator.evaluate('20 ÷ 4 + 7'), 12);
  });

  test('вещественные числа, знак и проценты', () {
    expect(Calculator.evaluate('15.5 × 2'), 31);
    expect(Calculator.evaluate('(-5) × 2'), -10);
    expect(Calculator.evaluate('200 × 10%'), 20);
    expect(Calculator.format(31.0), '31');
  });

  test('ошибочный ввод не вычисляется', () {
    for (final expression in [
      '',
      '1 ÷ 0',
      '(1 + 2',
      '1 + 2)',
      '1 ++ 2',
      '1..2',
      '1 +',
      '2 × ÷ 3',
    ]) {
      expect(
        () => Calculator.evaluate(expression),
        throwsA(isA<CalculationException>()),
        reason: expression,
      );
    }
  });
}
