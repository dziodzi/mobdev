import 'package:material_ui/material_ui.dart';

import 'calculator_page.dart';

void main() => runApp(const CalculatorApp());

class CalculatorApp extends StatelessWidget {
  const CalculatorApp({super.key});

  @override
  Widget build(BuildContext context) {
    const colors = ColorScheme.dark(
      surface: Color(0xFF131A20),
      surfaceContainer: Color(0xFF1E2931),
      surfaceContainerHigh: Color(0xFF283740),
      onSurface: Color(0xFFF0F5F5),
      onSurfaceVariant: Color(0xFFA9BEC5),
      primary: Color(0xFF9FE9D3),
      onPrimary: Color(0xFF0A3129),
      error: Color(0xFFFFAA9B),
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Калькулятор',
      restorationScopeId: 'calculator-app',
      theme: ThemeData(
        colorScheme: colors,
        scaffoldBackgroundColor: colors.surface,
      ),
      home: const CalculatorPage(),
    );
  }
}
