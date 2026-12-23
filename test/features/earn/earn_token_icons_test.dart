import 'dart:convert';
import 'dart:ui' as ui;

import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/data/aave_earn_repository.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:qwold/features/earn/domain/earn_token_icons.dart';
import 'package:qwold/features/earn/presentation/earn_deposit_screen.dart';
import 'package:qwold/features/earn/presentation/earn_screen.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'earn_catalog_test.dart' show fixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'all mapped artwork is bundled, decodes and matches its source manifest',
    () async {
      final manifest = jsonDecode(
        await rootBundle.loadString('assets/earn_tokens/manifest.json'),
      ) as Map;
      expect(manifest['visibleMissing'], isEmpty);
      for (final entry in (manifest['tokens'] as Map).entries) {
        final key = entry.key.toString().split(':');
        expect(
          earnTokenIconAsset(int.parse(key[0]), key[1]),
          entry.value['asset'],
        );
        if (entry.value['symbol'].toString().toUpperCase() == 'USDC') {
          expect(entry.value['asset'], 'assets/native_wallet/usdc_icon.png');
        }
      }
      expect(
        (await rootBundle.load('assets/native_wallet/usdc_icon.png'))
            .lengthInBytes,
        greaterThan(0),
      );
      for (final entry in (manifest['sources'] as Map).entries) {
        final data = await rootBundle.load('assets/earn_tokens/${entry.key}');
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        expect(sha256.convert(bytes).toString(), entry.value['assetSha256']);
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        expect(frame.image.width, 128);
        expect(frame.image.height, 128);
        frame.image.dispose();
        codec.dispose();
      }
    },
  );

  test('exact chain and contract distinguish ETH from WETH and reject unknown contracts', () {
    expect(
      earnTokenIconAsset(56, '0x2170ed0880ac9a755fd29b2688956bd959f933f8'),
      'assets/earn_tokens/eth.png',
    );
    expect(
      earnTokenIconAsset(1, ' 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2 '),
      'assets/earn_tokens/weth.png',
    );
    expect(
      earnTokenIconAsset(56, '0xc02aaa39b223fe8d0a0e5c4f27ead9083c756cc2'),
      isNull,
    );
    expect(earnTokenIconAsset(1, '0xunknown'), isNull);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'USDC uses the wallet icon in both lists and supply form on $platform',
      (tester) async {
        final base = fixture(DateTime.now());
        final asset = EarnAsset.fromJson({
          ...base.assets.first.toJson(),
          'networkId': 56,
          'address': '0x8ac76a51cc950d9822d68b83fe1ad97b32cd580d',
          'imageUrl': 'https://unreachable.invalid/wrong-usdc.png',
        });
        final catalog = EarnCatalog(
          networks: base.networks,
          assets: [asset],
          updatedAt: base.updatedAt,
        );
        final repository = AaveEarnRepository(
          readCache: () async => jsonEncode(catalog.toJson()),
          writeCache: (_) async {},
          catalogLoader: () async => catalog.toJson(),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              aaveEarnRepositoryProvider.overrideWithValue(repository),
              earnDepositBalanceProvider.overrideWith(
                (ref, asset) async => null,
              ),
            ],
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              home: const EarnScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        void expectLocalIcon() {
          final icon = tester.widget<WalletTokenIcon>(
            find.byType(WalletTokenIcon).last,
          );
          expect(icon.primaryAsset, 'assets/native_wallet/usdc_icon.png');
          expect(icon.primaryUrl, isNull);
          expect(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Image &&
                  widget.image is AssetImage &&
                  (widget.image as AssetImage).assetName ==
                      'assets/native_wallet/usdc_icon.png',
            ),
            findsWidgets,
          );
        }

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('earn-group-USDC')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expectLocalIcon();
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('earn-group-USDC')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('earn-group-USDC')));
        await tester.pumpAndSettle();
        expectLocalIcon();
        await tester.scrollUntilVisible(
          find.byKey(ValueKey(asset.id)),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey(asset.id)));
        await tester.pumpAndSettle();
        expect(find.byType(EarnDepositScreen), findsOneWidget);
        expectLocalIcon();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
    testWidgets(
      'Earn uses bundled icons despite unreachable remote URLs on $platform',
      (tester) async {
        final base = fixture(DateTime.now());
        final catalog = EarnCatalog(
          networks: base.networks,
          updatedAt: base.updatedAt,
          assets: [
            EarnAsset.fromJson({
              ...base.assets.first.toJson(),
              'symbol': 'ETH',
              'networkId': 56,
              'address': '0x2170ed0880ac9a755fd29b2688956bd959f933f8',
              'imageUrl': 'https://unreachable.invalid/wrong-weth.png',
            }),
          ],
        );
        final repository = AaveEarnRepository(
          readCache: () async => jsonEncode(catalog.toJson()),
          writeCache: (_) async {},
          catalogLoader: () async =>
              throw StateError('Fresh cache must be reused'),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              aaveEarnRepositoryProvider.overrideWithValue(repository),
            ],
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              home: const EarnScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('earn-group-ETH')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final icon = tester.widget<WalletTokenIcon>(
          find.byWidgetPredicate(
            (w) =>
                w is WalletTokenIcon &&
                w.primaryAsset == 'assets/earn_tokens/eth.png',
          ),
        );
        expect(icon.primaryAsset, 'assets/earn_tokens/eth.png');
        expect(icon.primaryUrl, isNull);
        final image = tester.widget<Image>(
          find.byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName ==
                    'assets/earn_tokens/eth.png',
          ),
        );
        expect(
          (image.image as AssetImage).assetName,
          'assets/earn_tokens/eth.png',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
