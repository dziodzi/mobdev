import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'calculator.dart';

void main() => runApp(const CalculatorApp());

class CalculatorApp extends StatelessWidget {
  const CalculatorApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Продвинутый калькулятор',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4858C8)),
    ),
    home: const CalculatorPage(),
  );
}

class CalculatorPage extends StatefulWidget {
  const CalculatorPage({super.key});
  @override
  State<CalculatorPage> createState() => _CalculatorPageState();
}

class _CalculatorPageState extends State<CalculatorPage> {
  static const _stateKey = 'calculator_state_v1';
  final input = TextEditingController();
  final List<({String expression, String result})> history = [];
  SharedPreferences? prefs;
  double memory = 0;
  String lastResult = '';
  String error = '';

  @override
  void initState() {
    super.initState();
    restore();
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> restore() async {
    final loaded = await SharedPreferences.getInstance();
    if (!mounted) return;
    prefs = loaded;
    try {
      final raw = loaded.getString(_stateKey);
      if (raw == null) return;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      setState(() {
        input.text = data['expression'] as String? ?? '';
        memory = (data['memory'] as num?)?.toDouble() ?? 0;
        lastResult = data['lastResult'] as String? ?? '';
        error = data['error'] as String? ?? '';
        history
          ..clear()
          ..addAll(
            (data['history'] as List<dynamic>? ?? []).take(10).map((value) {
              final item = value as Map<String, dynamic>;
              return (
                expression: item['expression'] as String,
                result: item['result'] as String,
              );
            }),
          );
      });
    } catch (_) {
      // Damaged local state should not crash the app.
    }
  }

  Future<void> save() async {
    if (prefs == null) return;
    await prefs!.setString(
      _stateKey,
      jsonEncode({
        'expression': input.text,
        'memory': memory,
        'lastResult': lastResult,
        'error': error,
        'history': history
            .map(
              (item) => {'expression': item.expression, 'result': item.result},
            )
            .toList(),
      }),
    );
  }

  void insert(String text) {
    final selection = input.selection;
    final start = selection.isValid ? selection.start : input.text.length;
    final end = selection.isValid ? selection.end : input.text.length;
    setState(() {
      input.value = TextEditingValue(
        text: input.text.replaceRange(start, end, text),
        selection: TextSelection.collapsed(offset: start + text.length),
      );
      error = '';
    });
    save();
  }

  void backspace() {
    final selection = input.selection;
    final start = selection.isValid ? selection.start : input.text.length;
    final end = selection.isValid ? selection.end : input.text.length;
    if (start == 0 && end == 0) return;
    final from = start == end ? start - 1 : start;
    setState(() {
      input.value = TextEditingValue(
        text: input.text.replaceRange(from, end, ''),
        selection: TextSelection.collapsed(offset: from),
      );
      error = '';
    });
    save();
  }

  void clear() {
    setState(() {
      input.clear();
      error = '';
      lastResult = '';
    });
    save();
  }

  void changeSign() {
    final cursor = input.selection.isValid
        ? input.selection.start
        : input.text.length;
    final before = input.text.substring(0, cursor);
    final match = RegExp(r'(?:\(-\d+(?:\.\d+)?\)|\d+(?:\.\d+)?)$')
        .firstMatch(before);
    if (match == null) {
      insert('-');
      return;
    }
    final number = match.group(0)!;
    final replacement = number.startsWith('(-')
        ? number.substring(2, number.length - 1)
        : '(-$number)';
    setState(() {
      input.value = TextEditingValue(
        text: input.text.replaceRange(match.start, cursor, replacement),
        selection: TextSelection.collapsed(
          offset: match.start + replacement.length,
        ),
      );
      error = '';
    });
    save();
  }

  void calculate() {
    final expression = input.text.trim();
    try {
      final result = Calculator.format(Calculator.evaluate(expression));
      setState(() {
        lastResult = result;
        error = '';
        history.insert(0, (expression: expression, result: result));
        if (history.length > 10) history.removeLast();
      });
    } on CalculationException catch (exception) {
      setState(() => error = exception.message);
    } catch (_) {
      setState(() => error = 'Некорректное выражение');
    }
    save();
  }

  void memoryAction(String action) {
    if (action == 'MR') {
      insert(Calculator.format(memory));
      return;
    }
    setState(() {
      if (action == 'MC') {
        memory = 0;
        error = '';
      } else {
        try {
          final value = Calculator.evaluate(input.text);
          final updated = memory + (action == 'M+' ? value : -value);
          if (!updated.isFinite) {
            error = 'Значение памяти слишком велико';
          } else {
            memory = updated;
            error = '';
          }
        } on CalculationException catch (exception) {
          error = exception.message;
        }
      }
    });
    save();
  }

  void showHistory() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.65,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'История вычислений',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
              Expanded(
                child: history.isEmpty
                    ? const Center(child: Text('История пока пуста'))
                    : ListView.builder(
                        itemCount: history.length,
                        itemBuilder: (context, index) {
                          final item = history[index];
                          return ListTile(
                            title: Text(item.expression),
                            subtitle: Text('= ${item.result}'),
                            onTap: () {
                              setState(() {
                                input.text = item.expression;
                                input.selection = TextSelection.collapsed(
                                  offset: input.text.length,
                                );
                                error = '';
                              });
                              save();
                              Navigator.pop(context);
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Калькулятор'),
        actions: [
          IconButton(
            tooltip: 'История',
            onPressed: showHistory,
            icon: const Icon(Icons.history),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          'Память: ${Calculator.format(memory)}',
                          style: TextStyle(color: color.primary),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: input,
                          keyboardType: TextInputType.text,
                          textAlign: TextAlign.end,
                          maxLines: 2,
                          minLines: 1,
                          style: const TextStyle(fontSize: 30),
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            hintText: 'Введите выражение',
                          ),
                          onChanged: (_) {
                            setState(() => error = '');
                            save();
                          },
                        ),
                        const SizedBox(height: 12),
                        Text(
                          error.isNotEmpty
                              ? error
                              : (lastResult.isEmpty ? ' ' : '= $lastResult'),
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            fontSize: error.isNotEmpty ? 17 : 32,
                            color: error.isNotEmpty
                                ? color.error
                                : color.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  child: Column(
                    children: [
                      row(['MC', 'MR', 'M+', 'M−'], memoryRow: true),
                      row(['C', '⌫', '%', '÷']),
                      row(['7', '8', '9', '×']),
                      row(['4', '5', '6', '−']),
                      row(['1', '2', '3', '+']),
                      row(['(', '0', ')', '.']),
                      row(['±', '='], equalRow: true),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget row(
    List<String> labels, {
    bool memoryRow = false,
    bool equalRow = false,
  }) => Row(
    children: labels.map((label) {
      final color = Theme.of(context).colorScheme;
      final isEqual = label == '=';
      return Expanded(
        flex: equalRow && isEqual ? 3 : 1,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: SizedBox(
            height: memoryRow ? 48 : 56,
            child: FilledButton(
              style: FilledButton.styleFrom(
                padding: EdgeInsets.zero,
                backgroundColor: isEqual
                    ? color.primary
                    : memoryRow
                    ? color.secondaryContainer
                    : color.surfaceContainerHighest,
                foregroundColor: isEqual ? color.onPrimary : color.onSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () {
                if (memoryRow) {
                  memoryAction(label == 'M−' ? 'M-' : label);
                } else {
                  switch (label) {
                    case 'C':
                      clear();
                    case '⌫':
                      backspace();
                    case '±':
                      changeSign();
                    case '=':
                      calculate();
                    default:
                      insert(label);
                  }
                }
              },
              child: Text(
                label,
                style: TextStyle(fontSize: memoryRow ? 17 : 23),
              ),
            ),
          ),
        ),
      );
    }).toList(),
  );
}
