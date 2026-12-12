/// Evaluates explicit arithmetic. Percent is postfix division by 100.
final class ExpressionEvaluator {
  static const maxLength = 4096;

  static double evaluate(String expression) {
    if (expression.length > maxLength) {
      throw const FormatException('Выражение слишком длинное.');
    }
    final input = expression
        .replaceAll('−', '-')
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAll(',', '.');
    return _Parser(input).parse();
  }

  static String format(double value) {
    if (value == 0) return '0';
    final rounded = double.parse(value.toStringAsPrecision(15));
    return (rounded.isFinite ? rounded : value)
        .toString()
        .replaceFirst(RegExp(r'\.0(?=e|$)'), '')
        .replaceAll('-', '−');
  }
}

final class _Parser {
  _Parser(this.input);

  static final _number = RegExp(
    r'(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?',
  );
  static final _whitespace = RegExp(r'\s+');
  static const _operators = {'+', '-', '*', '/'};
  static const _parenthesisError = FormatException(
    'Проверьте расстановку скобок.',
  );
  static const _decimalError = FormatException(
    'В числе может быть только одна десятичная точка.',
  );

  final String input;
  int _position = 0;
  int _depth = 0;

  String? get _next {
    _position = _whitespace.matchAsPrefix(input, _position)?.end ?? _position;
    return _position < input.length ? input[_position] : null;
  }

  double parse() {
    if (_next == null) throw const FormatException('Введите выражение.');
    final value = _sum();
    final rest = _next;
    if (rest == '(' || rest == ')') throw _parenthesisError;
    if (rest != null) {
      throw const FormatException('Проверьте числа и знаки операций.');
    }
    return value;
  }

  double _sum() {
    var value = _product();
    while (true) {
      final operator = _next;
      if (operator != '+' && operator != '-') return value;
      _consumeBinary();
      final right = _product();
      value = _finite(operator == '+' ? value + right : value - right);
    }
  }

  double _product() {
    var value = _signedValue();
    while (true) {
      final operator = _next;
      if (operator != '*' && operator != '/') return value;
      _consumeBinary();
      final right = _signedValue();
      if (operator == '/' && right == 0) {
        throw const FormatException('Деление на ноль.');
      }
      value = _finite(operator == '*' ? value * right : value / right);
    }
  }

  void _consumeBinary() {
    _position++;
    final next = _next;
    if (next == null) {
      throw const FormatException('После операции нужно число или скобки.');
    }
    if (_operators.contains(next) || next == '%') {
      throw const FormatException('Два знака операции подряд.');
    }
    if (next == ')') throw _parenthesisError;
  }

  double _signedValue() {
    final negative = _next == '-';
    if (negative) {
      _position++;
      if (_operators.contains(_next) || _next == '%') {
        throw const FormatException('Два знака операции подряд.');
      }
    }
    var value = _primary();
    if (_next == '%') {
      _position++;
      value /= 100;
      if (_next == '%') {
        throw const FormatException('Повторный знак процента.');
      }
    }
    return negative ? -value : value;
  }

  double _primary() {
    final next = _next;
    if (next == '(') {
      _position++;
      if (++_depth > 128) {
        throw const FormatException('Слишком много вложенных скобок.');
      }
      if (_next == ')' || _next == null) throw _parenthesisError;
      final value = _sum();
      if (_next != ')') throw _parenthesisError;
      _position++;
      _depth--;
      return value;
    }
    if (next == ')') throw _parenthesisError;

    final match = _number.matchAsPrefix(input, _position);
    if (match == null) {
      if (input.startsWith('..', _position)) throw _decimalError;
      throw const FormatException('Ожидалось число или открывающая скобка.');
    }
    _position = match.end;
    if (_position < input.length && input[_position] == '.') {
      throw _decimalError;
    }
    return _finite(double.parse(match[0]!));
  }

  double _finite(double value) {
    if (!value.isFinite) {
      throw const FormatException('Число выходит за допустимый диапазон.');
    }
    return value;
  }
}
