import 'package:channels/api.dart';
import 'package:channels/demo.dart';
import 'package:channels/main.dart';
import 'package:channels/state.dart';
import 'package:channels/vault.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Restore two drafts in a new process', (t) async {
    final demo = Demo();
    final m = ChatState(Api(demo.client), Vault('restart-test'));
    await m.restore();
    expect(m.authorized, isTrue);
    await t.pumpWidget(Channels(m, demo: demo));
    for (final entry in {'Дизайн': 'Эскиз', 'Разработка': 'Код'}.entries) {
      m.select(entry.key);
      await t.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
    }
    m.logout();
    await m.save();
    await t.pumpAndSettle();
  }, skip: !const bool.fromEnvironment('CHECK_RESTART'));
}
