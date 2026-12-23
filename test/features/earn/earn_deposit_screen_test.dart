import 'dart:convert';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/data/aave_earn_repository.dart';
import 'package:qwold/features/earn/domain/earn_yield_estimate.dart';
import 'package:qwold/features/earn/presentation/earn_deposit_screen.dart';
import 'package:qwold/features/earn/presentation/earn_screen.dart';
import 'package:qwold/shared/formatters/crypto_value_formatter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'earn_catalog_test.dart' show fixture;

WalletAssetBalanceRecord balance({
  String chain = '1',
  String contract = '0xtoken1',
  String amount = '10.000001',
  String network = 'mainnet',
  int decimals = 6,
}) => WalletAssetBalanceRecord(
  chainCode: 'ETH',
  network: network,
  address: '0xowner',
  assetType: 'token',
  symbol: 'USDC',
  balance: amount,
  status: 'success',
  chainId: chain,
  contractAddress: contract,
  decimals: decimals,
);

class _Theme extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.dark;
  void choose(AppThemeChoice value) => state = value;
}

void main() {
  test('balance display and Max share safe decimal truncation', () {
    const amount = '7.371438632433954957000000000000';
    expect(formatEarnBalance(amount), '7.371438');
    expect(truncateEarnAmount(amount), '7.371438');
    expect(compareEarnAmounts(truncateEarnAmount(amount), amount), lessThan(0));
    expect(truncateEarnAmount('9.999999999999'), '9.999999');
    expect(truncateEarnAmount('10.000000000'), '10');
    expect(truncateEarnAmount('0.000000000001'), '0');
    expect(normalizeEarnAmount(amount), '7.371438632433954957');
    expect(compareEarnAmounts(normalizeEarnAmount(amount), amount), 0);
    expect(formatEarnBalance('10.000000000'), '10');
    expect(formatEarnBalance('0.000000000001'), '<0.000001');
    expect(formatEarnBalance('0.000000'), '0');
    expect(
      formatEarnBalance('9007199254740993.123456789'),
      '9007199254740993.123456',
    );
  });
  test('balance identity requires chain, environment and contract; ambiguity is not summed', () {
    final asset = fixture(DateTime.now()).assets.first;
    expect(
      matchEarnDepositBalance(asset, WalletNetwork.mainnet, [
        balance(chain: '56'),
        balance(contract: '0xother'),
        balance(network: 'testnet'),
      ]),
      isNull,
    );
    expect(
      matchEarnDepositBalance(asset, WalletNetwork.mainnet, [
        balance(),
        balance(),
      ]),
      isNull,
    );
    expect(
      matchEarnDepositBalance(asset, WalletNetwork.mainnet, [
        balance(contract: '0xTOKEN1'),
      ])?.balance,
      '10.000001',
    );
    expect(
      compareEarnAmounts('9007199254740993.000001', '9007199254740993'),
      1,
    );
    expect(compareEarnAmounts('10.000001', '10.0000010'), 0);
    expect(isEarnDepositAmount('0.000001'), isTrue);
    expect(isEarnDepositAmount('1e5'), isFalse);
    expect(isEarnDepositAmount('0'), isFalse);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('confirmed zero balance is shown as zero on $platform', (
      tester,
    ) async {
      final asset = fixture(DateTime.now()).assets.first;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            earnDepositBalanceProvider.overrideWith(
              (ref, asset) async => balance(amount: '0'),
            ),
          ],
          child: MaterialApp(
            theme: ThemeData(platform: platform),
            home: EarnDepositScreen(asset: asset, networkName: 'Ethereum'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(const Key('earn-deposit-balance'))).data,
        contains('0 USDC'),
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('earn-deposit-max')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('earn-deposit-review')))
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'background balance notifications preserve displayed balance and Max on $platform',
      (tester) async {
        var queries = 0;
        final asset = fixture(DateTime.now()).assets.first;
        final container = ProviderContainer(
          overrides: [
            earnDepositBalanceProvider.overrideWith((ref, asset) async {
              ref.watch(walletBalanceVersionProvider);
              queries++;
              await Future<void>.delayed(const Duration(milliseconds: 100));
              return balance(amount: '0.000001');
            }),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              home: EarnDepositScreen(asset: asset, networkName: 'Ethereum'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (var update = 0; update < 3; update++) {
          container.read(walletBalanceVersionProvider.notifier).notifyChanged();
          await tester.pump();
          expect(
            tester
                .widget<Text>(find.byKey(const Key('earn-deposit-balance')))
                .data,
            contains('0.000001 USDC'),
            reason: 'A background reload must not replace the balance with loading text',
          );
          expect(
            tester
                .widget<FilledButton>(find.byKey(const Key('earn-deposit-max')))
                .onPressed,
            isNotNull,
          );
          // Filling an input is safe during refresh; transaction review stays gated.
          await tester.tap(find.byKey(const Key('earn-deposit-max')));
          await tester.pump();
          expect(
            tester
                .widget<TextField>(find.byKey(const Key('earn-deposit-amount')))
                .controller!
                .text,
            '0.000001',
          );
          expect(
            tester
                .widget<FilledButton>(
                  find.byKey(const Key('earn-deposit-review')),
                )
                .onPressed,
            isNull,
          );
          await tester.pumpAndSettle();
        }
        expect(queries, 4);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'tiny balance stays stable and Max cannot fill zero on $platform',
      (tester) async {
        var queries = 0;
        final asset = fixture(DateTime.now()).assets.first;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              earnDepositBalanceProvider.overrideWith((ref, asset) async {
                queries++;
                await Future<void>.delayed(const Duration(milliseconds: 10));
                return balance(amount: '0.000000000001', decimals: 18);
              }),
            ],
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              home: EarnDepositScreen(asset: asset, networkName: 'Ethereum'),
            ),
          ),
        );
        for (var frame = 0; frame < 30; frame++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        await tester.enterText(
          find.byKey(const Key('earn-deposit-amount')),
          '1',
        );
        for (var frame = 0; frame < 30; frame++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(
          queries,
          1,
          reason: 'Rendering a response must not start another query',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('earn-deposit-balance')))
              .data,
          contains('<0.000001 USDC'),
        );
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('earn-deposit-max')))
              .onPressed,
          isNull,
          reason: 'A six-decimal Max would truncate this balance to zero',
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'balance query failures block review and retry recovers on $platform',
      (tester) async {
        var attempts = 0;
        final asset = fixture(DateTime.now()).assets.first;
        await tester.pumpWidget(
          ProviderScope(
            retry: (retryCount, error) => null,
            overrides: [
              earnDepositBalanceProvider.overrideWith((ref, asset) async {
                attempts++;
                if (attempts == 1) throw Exception('offline');
                return balance();
              }),
            ],
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              home: EarnDepositScreen(asset: asset, networkName: 'Ethereum'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('earn-deposit-amount')),
          '5',
        );
        await tester.pump();
        final review = find.byKey(const Key('earn-deposit-review'));
        expect(tester.widget<FilledButton>(review).onPressed, isNull);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('earn-deposit-balance')))
              .data,
          contains('无法查询钱包余额'),
        );
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('earn-deposit-max')))
              .onPressed,
          isNull,
        );
        await tester.tap(find.byKey(const Key('earn-deposit-retry')));
        await tester.pumpAndSettle();
        expect(attempts, 2);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('earn-deposit-balance')))
              .data,
          contains('10.000001'),
        );
        expect(tester.widget<FilledButton>(review).onPressed, isNotNull);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'Max fills the same six-decimal amount as balance display on $platform',
      (tester) async {
        final asset = fixture(DateTime.now()).assets.first;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              earnDepositBalanceProvider.overrideWith(
                (ref, asset) async => balance(
                  amount: '7.371438632433954957000000000000',
                  decimals: 18,
                ),
              ),
            ],
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              home: EarnDepositScreen(asset: asset, networkName: 'Ethereum'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final label = tester
            .widget<Text>(find.byKey(const Key('earn-deposit-balance')))
            .data!;
        expect(label, contains('7.371438 USDC'));
        expect(label, isNot(contains('632433')));
        expect(find.byKey(const Key('earn-deposit-refresh')), findsNothing);
        await tester.tap(find.byKey(const Key('earn-deposit-max')));
        await tester.pump();
        final controller = tester
            .widget<TextField>(find.byKey(const Key('earn-deposit-amount')))
            .controller!;
        expect(controller.text, '7.371438');
        expect(
          tester
              .widget<Text>(find.byKey(const Key('earn-deposit-daily-yield')))
              .data,
          '≈ ${compactCryptoValue(estimateEarnDailyYield(controller.text, asset.apy)!)}',
        );
        expect(controller.selection.baseOffset, controller.text.length);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('earn-deposit-review')),
              )
              .onPressed,
          isNotNull,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('market selection preserves complete reserve on $platform', (
      tester,
    ) async {
      final catalog = fixture(DateTime.now());
      final repository = AaveEarnRepository(
        readCache: () async => jsonEncode(catalog.toJson()),
        writeCache: (_) async {},
        catalogLoader: () async => catalog.toJson(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            aaveEarnRepositoryProvider.overrideWithValue(repository),
            earnDepositBalanceProvider.overrideWith((ref, asset) async => null),
          ],
          child: MaterialApp(
            theme: ThemeData(platform: platform),
            home: const EarnScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('earn-group-USDC')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('earn-group-USDC')));
      await tester.pumpAndSettle();
      final selected = catalog.assets.firstWhere(
        (a) => a.networkId == 56 && a.symbol == 'USDC',
      );
      await tester.scrollUntilVisible(
        find.byKey(ValueKey(selected.id)),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(selected.id)));
      await tester.pumpAndSettle();
      final screen = tester.widget<EarnDepositScreen>(
        find.byType(EarnDepositScreen),
      );
      expect(screen.asset.networkId, 56);
      expect(screen.asset.marketAddress, selected.marketAddress);
      expect(screen.asset.address, selected.address);
      expect(screen.networkName, 'BSC');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'amount validation and review survive themes and large text on $platform',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final asset = fixture(DateTime.now()).assets.first;
        final container = ProviderContainer(
          overrides: [
            appThemeProvider.overrideWith(_Theme.new),
            earnDepositBalanceProvider.overrideWith(
              (ref, asset) async => balance(),
            ),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.6)),
                child: child!,
              ),
              home: EarnDepositScreen(asset: asset, networkName: 'Ethereum'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final input = find.byKey(const Key('earn-deposit-amount'));
        final review = find.byKey(const Key('earn-deposit-review'));
        expect(tester.widget<FilledButton>(review).onPressed, isNull);
        final yieldValue = find.byKey(const Key('earn-deposit-daily-yield'));
        expect(tester.widget<Text>(yieldValue).data, '—');
        await tester.enterText(input, '10.000002');
        await tester.pump();
        expect(
          tester.widget<Text>(yieldValue).data,
          '≈ ${compactCryptoValue(estimateEarnDailyYield('10.000002', asset.apy)!)}',
        );
        expect(find.byKey(const Key('earn-deposit-error')), findsOneWidget);
        expect(tester.widget<FilledButton>(review).onPressed, isNull);
        await tester.enterText(input, '1000');
        await tester.pump();
        expect(
          tester.widget<Text>(yieldValue).data,
          '≈ ${compactCryptoValue(estimateEarnDailyYield('1000', asset.apy)!)}',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('earn-deposit-error'))).data,
          '金额超过已同步余额',
        );
        expect(tester.widget<FilledButton>(review).onPressed, isNull);
        await tester.enterText(input, '0.0000001');
        await tester.pump();
        expect(tester.widget<FilledButton>(review).onPressed, isNull);
        await tester.enterText(input, '1.25');
        await tester.pump();
        expect(
          tester.widget<Text>(yieldValue).data,
          '≈ ${compactCryptoValue(estimateEarnDailyYield('1.25', asset.apy)!)}',
        );
        for (final theme in AppThemeChoice.values) {
          (container.read(appThemeProvider.notifier) as _Theme).choose(theme);
          await tester.pumpAndSettle();
          expect(tester.widget<TextField>(input).controller!.text, '1.25');
          expect(tester.takeException(), isNull);
        }
        await tester.tap(review);
        await tester.pumpAndSettle();
        expect(find.text(asset.marketAddress), findsOneWidget);
        expect(find.text(asset.address), findsOneWidget);
        final next = find.byKey(const Key('earn-deposit-continue'));
        expect(next, findsOneWidget);
        expect(tester.widget<FilledButton>(next).onPressed, isNotNull);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
