import 'package:qwold/app/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('launches and opens wallet recovery', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: QwoldApp()));
    await tester.pumpAndSettle();

    expect(find.text('Qwold'), findsOneWidget);

    await tester.tap(find.byKey(const Key('recoverWalletButton')));
    await tester.pumpAndSettle();

    expect(find.text('Recover wallet'), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
  });
}
