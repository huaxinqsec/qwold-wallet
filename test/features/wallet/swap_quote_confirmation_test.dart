import 'package:qwold/features/wallet/presentation/swap_quote_confirmation.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'within all accepted limits proceeds without prompt: $platform',
      (tester) async {
        late BuildContext page;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: platform),
            home: Builder(
              builder: (context) {
                page = context;
                return const SizedBox();
              },
            ),
          ),
        );
        for (final minimum in ['99000000', '99100000']) {
          expect(
            await confirmSwapQuote(
              page,
              confirmedMinimum: '99000000',
              updatedMinimum: minimum,
              updatedBuyAmount: '99800000',
              decimals: 6,
              symbol: 'USDT',
              nativeSymbol: 'ETH',
              fees: const [
                SwapFeeChange(confirmed: '0.001', updated: '0.0009'),
              ],
            ),
            isTrue,
          );
          expect(find.byType(AlertDialog), findsNothing);
        }
      },
    );

    for (final accept in [false, true]) {
      testWidgets(
        'price and both fees share one decision ($accept): $platform',
        (tester) async {
          bool? accepted;
          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: ThemeData(platform: platform),
              home: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    accepted = await confirmSwapQuote(
                      context,
                      confirmedMinimum: '99000000',
                      updatedMinimum: '98999999',
                      updatedBuyAmount: '99800000',
                      decimals: 6,
                      symbol: 'USDT',
                      nativeSymbol: 'ETH',
                      fees: const [
                        SwapFeeChange(
                          approval: true,
                          confirmed: '0.001',
                          updated: '0.002',
                        ),
                        SwapFeeChange(confirmed: '0.003', updated: '0.004'),
                      ],
                    );
                  },
                  child: const Text('Swap'),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Swap'));
          await tester.pumpAndSettle();
          expect(accepted, isNull);
          expect(find.byType(AlertDialog), findsOneWidget);
          expect(find.text('Confirm swap changes'), findsOneWidget);
          expect(find.textContaining('98.999999 USDT'), findsOneWidget);
          expect(
            find.textContaining(
              'Approval maximum network fee: 0.001 → 0.002 ETH',
            ),
            findsOneWidget,
          );
          expect(
            find.textContaining('Swap maximum network fee: 0.003 → 0.004 ETH'),
            findsOneWidget,
          );
          await tester.tap(find.text(accept ? 'Confirm' : 'Cancel'));
          await tester.pumpAndSettle();
          expect(accepted, accept);
          expect(find.byType(AlertDialog), findsNothing);
        },
      );
    }
  }
}
