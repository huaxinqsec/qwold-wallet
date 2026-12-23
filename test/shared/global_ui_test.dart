import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/shared/widgets/wallet_bottom_sheet.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_form_fields.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('global theme matches Android Compose tokens', () {
    final theme = AppTheme.light;

    expect(theme.colorScheme.primary, const Color(0xFF2549F5));
    expect(theme.colorScheme.secondary, const Color(0xFFBEC6FB));
    expect(theme.colorScheme.surface, Colors.white);
    expect(theme.textTheme.bodySmall?.fontSize, 13);
    expect(theme.textTheme.bodyMedium?.fontSize, 14);
    expect(theme.textTheme.bodyLarge?.fontSize, 16);
    expect(theme.textTheme.titleLarge?.fontSize, 17);
    expect(theme.textTheme.titleLarge?.fontWeight, FontWeight.bold);
  });

  testWidgets('global top bar preserves Android dimensions', (tester) async {
    await tester.pumpWidget(
      _app(WalletTopBar(title: 'Restore wallet', onBack: () {})),
    );

    expect(tester.getSize(find.byType(WalletTopBar)).height, 64);
    expect(
      tester.getSize(find.byKey(const Key('walletBackButton'))),
      const Size(48, 48),
    );
    final icon = tester.widget<Icon>(find.byIcon(Icons.arrow_back));
    expect(icon.size, 24);
    expect(icon.color, const Color(0xFF4F46E5));

    final decoration =
        tester
                .widget<Container>(
                  find.descendant(
                    of: find.byKey(const Key('walletBackButton')),
                    matching: find.byType(Container),
                  ),
                )
                .decoration!
            as BoxDecoration;
    expect(decoration.boxShadow, const [
      BoxShadow(color: Color(0x1A4F46E5), blurRadius: 3),
    ]);
  });

  testWidgets('compact top bar uses the shared secondary-page style', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(WalletTopBar.compact(title: 'FAQ', onBack: () {})),
    );

    expect(tester.getSize(find.byType(WalletTopBar)).height, 64);
    final icon = tester.widget<Icon>(find.byIcon(Icons.arrow_back));
    expect(icon.size, 24);
    expect(icon.color, const Color(0xFF4F46E5));
    final title = tester.widget<Text>(find.text('FAQ'));
    expect(title.style?.fontSize, 18);
  });

  testWidgets('global fields and actions preserve fixed heights', (
    tester,
  ) async {
    final searchController = TextEditingController();
    addTearDown(searchController.dispose);
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            WalletSearchField(controller: searchController),
            WalletPrimaryAction(label: 'Continue', onPressed: () {}),
            WalletButton(label: 'Legacy', onPressed: () {}),
          ],
        ),
      ),
    );

    expect(tester.getSize(find.byType(WalletSearchField)).height, 48);
    expect(tester.getSize(find.byType(WalletPrimaryAction)).height, 52);
    expect(tester.getSize(find.byType(WalletButton)).height, 48);
  });

  testWidgets('password sheet enables only after six characters', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showWalletPasswordSheet(
              context: context,
              title: 'Password',
              placeholder: 'Enter password',
              continueLabel: 'Continue',
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byType(WalletBottomSheetFrame), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('walletSheetCloseButton'))),
      const Size(24, 24),
    );
    var action = tester.widget<WalletBottomAction>(
      find.byKey(const Key('walletPasswordSheetContinue')),
    );
    expect(
      tester
          .getSize(find.byKey(const Key('walletPasswordSheetContinue')))
          .height,
      52,
    );
    expect(action.onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'abc123');
    await tester.pump();
    action = tester.widget<WalletBottomAction>(
      find.byKey(const Key('walletPasswordSheetContinue')),
    );
    expect(action.onPressed, isNotNull);
  });

  testWidgets('token fallback matches Android initial styling', (tester) async {
    await tester.pumpWidget(
      _app(const WalletTokenIcon(primarySymbol: '-btc', size: 32)),
    );

    final initial = tester.widget<Text>(find.text('B'));
    expect(initial.style?.color, Colors.white);
    expect(initial.style?.fontSize, 32 * .58);
    expect(initial.style?.fontWeight, FontWeight.w600);
    expect(tester.getSize(find.byType(WalletTokenIcon)), const Size(32, 32));
  });

  testWidgets('native token symbols prefer bundled icons', (tester) async {
    await tester.pumpWidget(
      _app(
        const WalletTokenIcon(
          primaryUrl: 'https://example.com/usdt.png',
          primarySymbol: 'USDT',
        ),
      ),
    );

    final image = tester.widget<Image>(find.byType(Image));
    expect(
      image.image,
      isA<AssetImage>().having(
        (provider) => provider.assetName,
        'assetName',
        'assets/native_wallet/usdt_icon.png',
      ),
    );
    expect(find.text('U'), findsNothing);
  });

  testWidgets('network badge scales with the token icon', (tester) async {
    await tester.pumpWidget(
      _app(
        const WalletTokenIcon(
          primarySymbol: 'USDT',
          secondarySymbol: 'TRX',
          size: 40,
        ),
      ),
    );

    expect(
      tester.getSize(find.byKey(const Key('wallet-token-network-badge'))),
      const Size.square(16.8),
    );
  });
}

Widget _app(Widget child) {
  return MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(body: Center(child: child)),
  );
}
