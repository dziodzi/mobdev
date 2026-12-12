import 'package:advanced_calculator/expression_evaluator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const validExpressions = {
    '12 + 5 × 3': 27.0,
    '(12 + 5) × 3': 51.0,
    '20 ÷ 4 + 7': 12.0,
    '15.5 × 2': 31.0,
    '24 / 3 / 2': 4.0,
    '9 − 3 − 2': 4.0,
    '−(2 + (3 − 1))': -4.0,
    '5 × (−2)': -10.0,
    '(25 + 25)% × 10': 5.0,
    '200 + 10%': 200.1,
    '1,5 + .5': 2.0,
    '2e-4 × 3e+4': 6.0,
  };
  for (final entry in validExpressions.entries) {
    test('evaluates ${entry.key}', () {
      expect(
        ExpressionEvaluator.evaluate(entry.key),
        closeTo(entry.value, 1e-10),
      );
    });
  }

  const invalidExpressions = {
    '': 'Введите выражение.',
    '1 ÷ (2 − 2)': 'Деление на ноль.',
    '1 + (2 × 3': 'Проверьте расстановку скобок.',
    ')(1 + 2)': 'Проверьте расстановку скобок.',
    '()': 'Проверьте расстановку скобок.',
    '4 + × 2': 'Два знака операции подряд.',
    '4×−2': 'Два знака операции подряд.',
    '3.2.1 + 4': 'В числе может быть только одна десятичная точка.',
    '2 +': 'После операции нужно число или скобки.',
    '1 2': 'Проверьте числа и знаки операций.',
    '1e308 × 100': 'Число выходит за допустимый диапазон.',
  };
  for (final entry in invalidExpressions.entries) {
    test(
      'reports an error for ${entry.key.isEmpty ? "empty input" : entry.key}',
      () {
        expect(
          () => ExpressionEvaluator.evaluate(entry.key),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              entry.value,
            ),
          ),
        );
      },
    );
  }

  test('limits nesting and expression size without crashing', () {
    expect(
      () => ExpressionEvaluator.evaluate('${'(' * 129}1${')' * 129}'),
      throwsFormatException,
    );
    expect(
      () => ExpressionEvaluator.evaluate('1' * 4097),
      throwsFormatException,
    );
  });
}
