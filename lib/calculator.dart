class CalculationException implements Exception {
  const CalculationException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Arithmetic parser with precedence, parentheses, unary sign and percent.
class Calculator {
  static double evaluate(String expression) {
    if (expression.trim().isEmpty) {
      throw const CalculationException('Введите выражение');
    }
    if (RegExp(r'[+\-−*/×÷]\s*[+\-−*/×÷]').hasMatch(expression)) {
      throw const CalculationException('Два оператора подряд');
    }
    final parser = _Parser(expression);
    final result = parser.expression();
    parser.spaces();
    if (!parser.finished) {
      throw CalculationException('Недопустимый символ: ${parser.current}');
    }
    if (!result.isFinite) {
      throw const CalculationException('Результат слишком велик');
    }
    return result;
  }

  static String format(double value) {
    if (value == 0) return '0';
    final text = value.toStringAsPrecision(12);
    if (text.contains('e')) return text;
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }
}

class _Parser {
  _Parser(this.source);
  final String source;
  int index = 0;
  bool get finished => index >= source.length;
  String get current => finished ? '' : source[index];

  void spaces() {
    while (!finished && source[index].trim().isEmpty) {
      index++;
    }
  }

  bool take(String token) {
    spaces();
    if (source.startsWith(token, index)) {
      index += token.length;
      return true;
    }
    return false;
  }

  double expression() {
    var value = term();
    while (true) {
      if (take('+')) {
        value += term();
      } else if (take('-') || take('−')) {
        value -= term();
      } else {
        return value;
      }
    }
  }

  double term() {
    var value = unary();
    while (true) {
      if (take('*') || take('×')) {
        value *= unary();
      } else if (take('/') || take('÷')) {
        final divisor = unary();
        if (divisor == 0) {
          throw const CalculationException('Деление на ноль');
        }
        value /= divisor;
      } else {
        return value;
      }
    }
  }

  double unary() {
    if (take('-') || take('−')) return -unary();
    if (take('+')) return unary();
    return postfix();
  }

  double postfix() {
    var value = primary();
    while (take('%')) {
      value /= 100;
    }
    return value;
  }

  double primary() {
    if (take('(')) {
      final value = expression();
      if (!take(')')) {
        throw const CalculationException('Проверьте скобки');
      }
      return value;
    }
    spaces();
    final start = index;
    var dots = 0;
    var digits = 0;
    while (!finished) {
      final char = current;
      if (char == '.') {
        dots++;
        if (dots > 1) {
          throw const CalculationException('Несколько точек в числе');
        }
      } else if (RegExp(r'[0-9]').hasMatch(char)) {
        digits++;
      } else {
        break;
      }
      index++;
    }
    if (digits == 0) {
      if (current == ')' || finished) {
        throw const CalculationException(
          'Неполное выражение или ошибка скобок',
        );
      }
      throw const CalculationException('Ожидалось число');
    }
    return double.parse(source.substring(start, index));
  }
}
