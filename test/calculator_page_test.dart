import 'package:advanced_calculator/main.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('вычисление и возврат выражения из истории', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CalculatorApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '12 + 5 × 3');
    await tester.tap(find.text('='));
    await tester.pumpAndSettle();
    expect(find.text('= 27'), findsOneWidget);

    await tester.tap(find.byTooltip('История'));
    await tester.pumpAndSettle();
    expect(find.text('12 + 5 × 3'), findsWidgets);
    await tester.tap(find.text('12 + 5 × 3').last);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('12 + 5 × 3'), findsOneWidget);
  });

  testWidgets('состояние восстанавливается после пересоздания экрана', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const CalculatorApp());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '5');
    await tester.tap(find.text('M+'));
    await tester.tap(find.text('='));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const CalculatorApp());
    await tester.pumpAndSettle();
    expect(find.text('Память: 5'), findsOneWidget);
    expect(find.text('= 5'), findsOneWidget);
    expect(find.text('5'), findsWidgets);
  });
}
