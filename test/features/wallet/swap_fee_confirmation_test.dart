import 'package:qwold/features/wallet/presentation/swap_fee_confirmation.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final choice in ['Cancel', 'Confirm']) {
      testWidgets('fee rise requires explicit $choice on $platform', (
        tester,
      ) async {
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
                  accepted = await confirmSwapNetworkFee(
                    context,
                    confirmedFee: '0.000033339976429050',
                    updatedFee: '0.000033339976429051',
                    nativeSymbol: 'ETH',
                  );
                },
                child: const Text('Sign'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Sign'));
        await tester.pumpAndSettle();
        expect(accepted, isNull);
        expect(find.textContaining('0.000033339976429051 ETH'), findsOneWidget);
        await tester.tap(find.text(choice));
        await tester.pumpAndSettle();
        expect(accepted, choice == 'Confirm');
      });
    }
    testWidgets(
      'equal or lower fees proceed without another prompt on $platform',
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
        for (final fee in ['0.001', '0.0009']) {
          expect(
            await confirmSwapNetworkFee(
              page,
              confirmedFee: '0.0010',
              updatedFee: fee,
              nativeSymbol: 'ETH',
            ),
            isTrue,
          );
          expect(find.byType(AlertDialog), findsNothing);
        }
        await expectLater(
          confirmSwapNetworkFee(
            page,
            confirmedFee: '0.001',
            updatedFee: 'NaN',
            nativeSymbol: 'ETH',
          ),
          throwsFormatException,
        );
      },
    );
  }
}
