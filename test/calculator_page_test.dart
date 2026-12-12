import 'package:advanced_calculator/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _expression = find.byKey(const ValueKey('expression'));

String _input(WidgetTester tester) =>
    tester.widget<TextField>(_expression).controller!.text;

Future<void> _press(WidgetTester tester, List<String> keys) async {
  for (final key in keys) {
    final button = find.byKey(ValueKey(key));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
  }
}

void main() {
  testWidgets(
    'keypad supports signs, percent, backspace and continuing a result',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const CalculatorApp());

      await _press(tester, [
        '2',
        '×',
        '±',
        '1',
        '0',
        '⌫',
        '5',
        '%',
        '+',
        '3',
        '=',
      ]);
      expect(_input(tester), '2×(−15%)+3');
      expect(find.text('2.7'), findsOneWidget);
      await _press(tester, ['×', '1', '0', '=']);
      expect(_input(tester), '2.7×10');
      expect(find.text('27'), findsOneWidget);
      await _press(tester, ['±', '±', '=']);
      expect(find.bySemanticsLabel('Результат 27'), findsOneWidget);
    },
  );

  testWidgets(
    'keeps only ten history entries and restores an editable expression',
    (tester) async {
      await tester.pumpWidget(const CalculatorApp());
      for (var value = 0; value < 11; value++) {
        await tester.enterText(_expression, '$value+100');
        await _press(tester, ['=']);
      }
      await tester.tap(find.text('История'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('10+100'),
        ),
        findsOneWidget,
      );
      expect(find.text('= 110'), findsOneWidget);
      final list = find.byType(ListView);
      await tester.scrollUntilVisible(
        find.text('1+100'),
        160,
        scrollable: find.descendant(
          of: list,
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('0+100'), findsNothing);
      await tester.tap(find.text('1+100'));
      await tester.pumpAndSettle();
      expect(_input(tester), '1+100');
      await _press(tester, ['+', '5', '=']);
      expect(find.text('106'), findsOneWidget);
    },
  );

  testWidgets(
    'restores expression, memory, history, result and error through rotation and recreation',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const CalculatorApp());
      await _press(tester, [
        '1',
        '2',
        'M+',
        'C',
        '3',
        'M−',
        'C',
        'MR',
        '+',
        '4',
        '=',
      ]);
      expect(_input(tester), '9+4');
      expect(find.text('13'), findsOneWidget);
      await _press(tester, ['1', '÷', '0', '=']);
      expect(find.text('Деление на ноль.'), findsOneWidget);

      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();
      await tester.restartAndRestore();
      expect(_input(tester), '1÷0');
      expect(find.text('Память: 9'), findsOneWidget);
      expect(find.text('Деление на ноль.'), findsOneWidget);
      await _press(tester, ['⌫']);
      expect(find.text('13'), findsOneWidget);
      await tester.tap(find.text('История'));
      await tester.pumpAndSettle();
      expect(find.text('9+4'), findsOneWidget);
      expect(find.text('= 13'), findsOneWidget);
      await tester.tap(find.text('9+4'));
      await tester.pumpAndSettle();
      await _press(tester, ['MC']);
      expect(find.byKey(const ValueKey('memory')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
