import 'dart:async';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/realtime_web_socket.dart';
import 'package:qwold/features/wallet/presentation/receive_address_detail_screen.dart';
import 'package:qwold/features/wallet/presentation/wallet_assets_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../support/receive_address_fixture.dart';

void main() {
  late ReceiveAddressFixture fixture;
  setUp(() async {
    fixture = await ReceiveAddressFixture.create(
      walletId: 'test',
      memoryCache: true,
    );
  });
  tearDown(() async {
    await fixture.close();
  });
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'asset theme retains balance visibility and loading on $platform',
      (tester) async {
        final pending = Completer<WalletDatabase>();
        var databaseLoads = 0;
        final container = ProviderContainer(
          overrides: [
            appThemeProvider.overrideWith(_ThemeController.new),
            walletDatabaseProvider.overrideWith((ref) {
              databaseLoads++;
              return pending.future;
            }),
            realtimeWebSocketClientProvider.overrideWithValue(_Realtime()),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              home: const Scaffold(body: WalletAssetsScreen()),
            ),
          ),
        );
        final theme =
            container.read(appThemeProvider.notifier) as _ThemeController;
        expect(
          tester.widget<Text>(find.text('Qwold')).style!.color,
          Colors.black,
        );
        await tester.tap(find.byIcon(Icons.visibility_outlined));
        await tester.pump();
        expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
        theme.choose(AppThemeChoice.dark);
        await tester.pump();
        expect(
          tester.widget<Text>(find.text('Qwold')).style!.color,
          const Color(0xFFF5F5F5),
        );
        expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
        theme.choose(AppThemeChoice.light);
        await tester.pump();
        expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
        expect(databaseLoads, 1);
        expect(tester.takeException(), isNull);
        await fixture.protection.endSession();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'receive QR actions follow live theme and preserve QR on $platform',
      (tester) async {
        final container = ProviderContainer(
          overrides: [
            ...fixture.overrides,
            appThemeProvider.overrideWith(_ThemeController.new),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: ThemeData(platform: platform),
              home: const ReceiveAddressDetailScreen(
                address: AddressRecord(
                  walletId: 'test',
                  tokenCode: 'ETH',
                  symbol: 'ETH',
                  network: WalletNetwork.mainnet,
                  address: '0x02D7C7d8B9b75c760b20d96d102c5B51562d9E24',
                  addressType: AddressType.defaultAddress,
                ),
                networkName: 'Ethereum',
                icon: '',
              ),
            ),
          ),
        );
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        });
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('receiveQrCodeSaveAction')));
        await tester.pumpAndSettle();
        final button = find.byKey(const Key('saveReceiveQrCode'));
        expect(button, findsOneWidget);
        final controller =
            container.read(appThemeProvider.notifier) as _ThemeController;
        controller.choose(AppThemeChoice.dark);
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.text('将二维码保存到手机相册')).style!.color,
          const Color(0xFFF5F5F5),
        );
        controller.choose(AppThemeChoice.light);
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.text('将二维码保存到手机相册')).style!.color,
          Colors.black,
        );
        expect(
          tester
              .widget<FilledButton>(button)
              .style!
              .foregroundColor!
              .resolve({}),
          Colors.white,
        );
        await tester.tap(find.byKey(const Key('walletSheetCloseButton')));
        await tester.pumpAndSettle();
        final qr = tester.widget<QrImageView>(find.byType(QrImageView));
        expect(qr.eyeStyle.color, Colors.black);
        expect(qr.dataModuleStyle.color, Colors.black);
        expect(tester.takeException(), isNull);
        await fixture.protection.endSession();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}

class _ThemeController extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
  void choose(AppThemeChoice choice) => state = choice;
}

class _Realtime extends RealtimeWebSocketClient {
  _Realtime()
    : super(
        config: AppConfig.fromEnvironment(),
        walletContextProvider: () => null,
        onMarketQuotes: (_, _) {},
        onWalletBalances: (_, _, _, _, _) {},
      );
  @override
  void connect() {}
  @override
  void disconnect() {}
}
