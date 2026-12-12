import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'expression_evaluator.dart';

typedef _HistoryEntry = ({String expression, String result});

class CalculatorPage extends StatefulWidget {
  const CalculatorPage({super.key});

  @override
  State<CalculatorPage> createState() => _CalculatorPageState();
}

class _CalculatorPageState extends State<CalculatorPage> with RestorationMixin {
  static const _historyLimit = 10;
  static const _binaryKeys = {'+', '−', '×', '÷'};
  static final _numberAtEnd = RegExp(
    r'(?:[0-9]+(?:[.,][0-9]*)?|[.,][0-9]+)(?:[eE][+−-]?[0-9]+)?$',
  );
  static final _spacesAtEnd = RegExp(r'\s+$');

  final _expression = RestorableTextEditingController();
  final _history = RestorableString('[]');
  final _memory = RestorableDouble(0);
  final _lastResult = RestorableStringN(null);
  final _error = RestorableStringN(null);
  final _evaluated = RestorableBool(false);
  final _expressionFocus = FocusNode();

  TextEditingController get _editor => _expression.value;
  List<_HistoryEntry> get _entries => [
    for (final entry in jsonDecode(_history.value) as List<dynamic>)
      (expression: entry[0] as String, result: entry[1] as String),
  ];

  @override
  String get restorationId => 'calculator';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_expression, 'expression');
    registerForRestoration(_history, 'history');
    registerForRestoration(_memory, 'memory');
    registerForRestoration(_lastResult, 'last-result');
    registerForRestoration(_error, 'error');
    registerForRestoration(_evaluated, 'evaluated');
  }

  @override
  void dispose() {
    _expression.dispose();
    _history.dispose();
    _memory.dispose();
    _lastResult.dispose();
    _error.dispose();
    _evaluated.dispose();
    _expressionFocus.dispose();
    super.dispose();
  }

  TextSelection get _selection => _editor.selection.isValid
      ? _editor.selection
      : TextSelection.collapsed(offset: _editor.text.length);

  void _edit(String text, int cursor) {
    _editor.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: cursor),
    );
    _error.value = null;
    _evaluated.value = false;
  }

  void _replace(int start, int end, String value, {int? cursor}) {
    final text = _editor.text.replaceRange(start, end, value);
    _edit(text, cursor ?? start + value.length);
  }

  void _insert(String symbol) {
    setState(() {
      var range = _selection;
      if (_evaluated.value) {
        final continuesResult = _binaryKeys.contains(symbol) || symbol == '%';
        final initial = continuesResult ? _lastResult.value! : '';
        _edit(initial, initial.length);
        range = _selection;
      }
      var start = range.start;
      if (range.isCollapsed &&
          (_binaryKeys.contains(symbol) || symbol == ')') &&
          _editor.text.startsWith(')', start) &&
          _wrappedNumberBefore(start)) {
        start++;
        range = TextSelection.collapsed(offset: start);
        if (symbol == ')') {
          _editor.selection = range;
          return;
        }
      }
      _replace(start, range.end, symbol);
    });
  }

  void _backspace() {
    setState(() {
      final range = _selection;
      if (!range.isCollapsed) {
        _replace(range.start, range.end, '');
      } else if (range.start > 0) {
        final before = _editor.text.substring(0, range.start);
        _replace(range.start - before.characters.last.length, range.end, '');
      }
    });
  }

  void _clear() {
    setState(() {
      _edit('', 0);
      _lastResult.value = null;
    });
  }

  int? _operandStart(String text, int end) {
    final before = text.substring(0, end).replaceFirst(_spacesAtEnd, '');
    if (before.isEmpty) return null;
    final operand = before.endsWith('%')
        ? before.substring(0, before.length - 1).replaceFirst(_spacesAtEnd, '')
        : before;
    if (!operand.endsWith(')')) return _numberAtEnd.firstMatch(operand)?.start;
    var depth = 1;
    for (var index = operand.length - 2; index >= 0; index--) {
      if (operand[index] == ')') {
        depth++;
      } else if (operand[index] == '(') {
        depth--;
        if (depth == 0) return index;
      }
    }
    return null;
  }

  bool _wrappedNumberBefore(int cursor) {
    final before = _editor.text.substring(0, cursor);
    final number = _numberAtEnd.firstMatch(
      before.endsWith('%') ? before.substring(0, before.length - 1) : before,
    );
    return number != null && before.substring(0, number.start).endsWith('(−');
  }

  bool _allowsUnary(String prefix) {
    final trimmed = prefix.trimRight();
    return trimmed.isEmpty || trimmed.endsWith('(');
  }

  void _toggleSign() {
    setState(() {
      var range = _selection;
      if (_evaluated.value) {
        final result = _lastResult.value!;
        _edit(result, result.length);
        range = _selection;
      }
      final text = _editor.text;
      if (!range.isCollapsed) {
        _replace(range.start, range.end, '(−(${range.textInside(text)}))');
        return;
      }
      final end = range.end;
      final before = text.substring(0, end);
      final start = _operandStart(text, end);
      if (text.startsWith(')', end) &&
          (before.endsWith('(−') || _wrappedNumberBefore(end))) {
        final open = start == null ? end - 2 : start - 2;
        final unsigned = text.substring(open + 2, end);
        _replace(open, end + 1, unsigned);
        return;
      }
      if (start == null) {
        if (before.endsWith('−') &&
            _allowsUnary(before.substring(0, end - 1))) {
          _replace(end - 1, end, '');
        } else if (_allowsUnary(before)) {
          _replace(end, end, '−');
        } else {
          _replace(end, end, '(−)', cursor: end + 2);
        }
        return;
      }
      final prefix = text.substring(0, start);
      final operand = text.substring(start, end);
      final unsigned = operand.startsWith('(−') && operand.endsWith(')')
          ? operand.substring(2, operand.length - 1)
          : null;
      if (prefix.isNotEmpty &&
          '−-'.contains(prefix[prefix.length - 1]) &&
          _allowsUnary(prefix.substring(0, prefix.length - 1))) {
        _replace(start - 1, start, '', cursor: end - 1);
      } else if (unsigned != null &&
          _operandStart(unsigned, unsigned.length) == 0) {
        _replace(start, end, unsigned);
      } else if (_allowsUnary(prefix)) {
        _replace(start, end, '−$operand');
      } else {
        final cursor = _numberAtEnd.stringMatch(operand) == operand
            ? end + 2
            : null;
        _replace(start, end, '(−$operand)', cursor: cursor);
      }
    });
  }

  void _evaluate() {
    _expressionFocus.unfocus();
    setState(() {
      try {
        final expression = _editor.text.trim();
        final result = ExpressionEvaluator.format(
          ExpressionEvaluator.evaluate(expression),
        );
        _lastResult.value = result;
        _history.value = jsonEncode([
          [expression, result],
          for (final entry in _entries.take(_historyLimit - 1))
            [entry.expression, entry.result],
        ]);
        _error.value = null;
        _evaluated.value = true;
      } on FormatException catch (error) {
        _error.value = error.message;
        _evaluated.value = false;
      }
    });
  }

  void _adjustMemory(int direction) {
    setState(() {
      try {
        final value = ExpressionEvaluator.evaluate(_editor.text);
        final updatedMemory = _memory.value + direction * value;
        if (!updatedMemory.isFinite) {
          throw const FormatException(
            'Значение памяти выходит за допустимый диапазон.',
          );
        }
        _memory.value = updatedMemory;
        _error.value = null;
      } on FormatException catch (error) {
        _error.value = error.message;
      }
    });
  }

  void _recallMemory() {
    setState(() {
      final value = ExpressionEvaluator.format(_memory.value);
      final range = _selection;
      if (_evaluated.value) {
        _edit(value, value.length);
        return;
      }
      final start = range.isCollapsed
          ? _operandStart(_editor.text, range.end) ?? range.start
          : range.start;
      final prefix = _editor.text.substring(0, start);
      if (prefix.endsWith('−') &&
          _allowsUnary(prefix.substring(0, prefix.length - 1))) {
        _replace(start - 1, range.end, value);
        return;
      }
      _replace(
        start,
        range.end,
        value.startsWith('−') && !_allowsUnary(prefix) ? '($value)' : value,
      );
    });
  }

  Future<void> _showHistory() async {
    _expressionFocus.unfocus();
    final entries = _entries;
    final entry = await showModalBottomSheet<_HistoryEntry>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: SizedBox(
          height: math.min(MediaQuery.sizeOf(context).height * .68, 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Text(
                  'История вычислений',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (entries.isEmpty)
                const Expanded(
                  child: Center(child: Text('Вычислений пока нет.')),
                )
              else
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, indent: 12, endIndent: 12),
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      return ListTile(
                        title: Text(
                          entry.expression,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text('= ${entry.result}'),
                        trailing: const Icon(
                          Icons.north_west_rounded,
                          size: 18,
                        ),
                        onTap: () => Navigator.pop(context, entry),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || entry == null) return;
    setState(() => _edit(entry.expression, entry.expression.length));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 620;
          return SingleChildScrollView(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 940 : 480),
                child: SizedBox(
                  height: math.max(constraints.maxHeight, wide ? 360 : 560),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, wide ? 8 : 16),
                    child: Column(
                      children: [
                        _toolbar(),
                        const SizedBox(height: 6),
                        Expanded(
                          child: wide
                              ? Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(child: _display()),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      flex: 2,
                                      child: _keypad(compact: true),
                                    ),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(flex: 2, child: _display()),
                                    const SizedBox(height: 12),
                                    Expanded(
                                      flex: 5,
                                      child: _keypad(compact: false),
                                    ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _toolbar() => Row(
    children: [
      Expanded(
        child: Text(
          'Калькулятор',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      TextButton.icon(
        onPressed: _showHistory,
        icon: const Icon(Icons.history_rounded, size: 20),
        label: const Text('История'),
      ),
    ],
  );

  Widget _display() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final error = _error.value;
    final numberStyle = theme.textTheme.headlineSmall?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('expression'),
              controller: _editor,
              focusNode: _expressionFocus,
              autocorrect: false,
              enableSuggestions: false,
              textAlign: TextAlign.end,
              textInputAction: TextInputAction.done,
              style: numberStyle,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(vertical: 4),
                labelText: 'Выражение',
                hintText: '0',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                border: InputBorder.none,
              ),
              onChanged: (_) => setState(() {
                _error.value = null;
                _evaluated.value = false;
              }),
              onTap: () => _evaluated.value = false,
              onSubmitted: (_) => _evaluate(),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: error != null
                    ? Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          textAlign: TextAlign.end,
                          style: TextStyle(color: colors.error),
                        ),
                      )
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _lastResult.value ?? '—',
                          semanticsLabel: _lastResult.value == null
                              ? 'Результата пока нет'
                              : 'Результат ${_lastResult.value}',
                          style: theme.textTheme.displaySmall?.copyWith(
                            color: _lastResult.value == null
                                ? colors.onSurfaceVariant
                                : colors.primary,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
              ),
            ),
            if (_memory.value != 0)
              Text(
                'Память: ${ExpressionEvaluator.format(_memory.value)}',
                key: const ValueKey('memory'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _keypad({required bool compact}) {
    final gap = compact ? 4.0 : 7.0;
    final rows = <List<Widget>>[
      [
        _key(
          'MC',
          'Очистить память',
          () => setState(() => _memory.value = 0),
          kind: _KeyKind.memory,
        ),
        _key('MR', 'Вставить из памяти', _recallMemory, kind: _KeyKind.memory),
        _key(
          'M+',
          'Прибавить к памяти',
          () => _adjustMemory(1),
          kind: _KeyKind.memory,
        ),
        _key(
          'M−',
          'Вычесть из памяти',
          () => _adjustMemory(-1),
          kind: _KeyKind.memory,
        ),
      ],
      [
        _key('C', 'Очистить выражение', _clear, kind: _KeyKind.control),
        _inputKey('(', 'Открывающая скобка', kind: _KeyKind.control),
        _inputKey(')', 'Закрывающая скобка', kind: _KeyKind.control),
        _key(
          '⌫',
          'Удалить последний символ',
          _backspace,
          kind: _KeyKind.control,
          icon: Icons.backspace_outlined,
        ),
      ],
      [
        _inputKey('7', '7'),
        _inputKey('8', '8'),
        _inputKey('9', '9'),
        _inputKey('÷', 'Деление', kind: _KeyKind.control),
      ],
      [
        _inputKey('4', '4'),
        _inputKey('5', '5'),
        _inputKey('6', '6'),
        _inputKey('×', 'Умножение', kind: _KeyKind.control),
      ],
      [
        _inputKey('1', '1'),
        _inputKey('2', '2'),
        _inputKey('3', '3'),
        _inputKey('−', 'Вычитание', kind: _KeyKind.control),
      ],
      [
        _key('±', 'Сменить знак', _toggleSign, kind: _KeyKind.control),
        _inputKey('0', '0'),
        _inputKey('.', 'Десятичная точка'),
        _inputKey('+', 'Сложение', kind: _KeyKind.control),
      ],
      [
        _inputKey('%', 'Процент', kind: _KeyKind.control),
        _key('=', 'Вычислить', _evaluate, kind: _KeyKind.result),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < rows.length; index++) ...[
          if (index > 0) SizedBox(height: gap),
          Expanded(
            flex: index == 0 ? 4 : 5,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var column = 0; column < rows[index].length; column++) ...[
                  if (column > 0) SizedBox(width: gap),
                  Expanded(
                    flex: index == rows.length - 1 && column == 1 ? 3 : 1,
                    child: rows[index][column],
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _inputKey(
    String symbol,
    String label, {
    _KeyKind kind = _KeyKind.digit,
  }) => _key(symbol, label, () => _insert(symbol), kind: kind);

  Widget _key(
    String symbol,
    String label,
    VoidCallback action, {
    _KeyKind kind = _KeyKind.digit,
    IconData? icon,
  }) {
    final colors = Theme.of(context).colorScheme;
    final (background, foreground, size) = switch (kind) {
      _KeyKind.memory => (colors.surface, colors.primary, 14.0),
      _KeyKind.digit => (colors.surfaceContainer, colors.onSurface, 22.0),
      _KeyKind.control => (colors.surfaceContainerHigh, colors.primary, 21.0),
      _KeyKind.result => (colors.primary, colors.onPrimary, 25.0),
    };
    return Semantics(
      label: label,
      button: true,
      onTap: action,
      excludeSemantics: true,
      child: FilledButton(
        key: ValueKey(symbol),
        onPressed: action,
        style: FilledButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          minimumSize: Size.zero,
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          side: kind == _KeyKind.memory
              ? BorderSide(color: colors.outlineVariant)
              : null,
          textStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: size),
        ),
        child: icon == null ? Text(symbol) : Icon(icon, size: 19),
      ),
    );
  }
}

enum _KeyKind { memory, digit, control, result }
