import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/features/wallet/presentation/receive_address_detail_screen.dart';
import 'package:qwold/features/wallet/presentation/receive_address_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../support/receive_address_fixture.dart';

void main() {
  late ReceiveAddressFixture fixture;
  setUp(() async {
    fixture = await ReceiveAddressFixture.create(memoryCache: true);
  });
  tearDown(() async {
    await fixture.close();
  });

  Future<void> pump(
    WidgetTester tester, {
    String address = ReceiveAddressFixture.defaultAddress,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: fixture.overrides,
        child: MaterialApp(
          home: ReceiveAddressDetailScreen(
            address: AddressRecord(
              walletId: 'wallet-1',
              tokenCode: 'ETH',
              network: WalletNetwork.mainnet,
              address: address,
              addressType: AddressType.defaultAddress,
            ),
            networkName: 'Ethereum',
            icon: '',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pumpAndSettle();
  }

  testWidgets(
    'cancelled authentication reveals neither address, QR, nor copy action',
    (tester) async {
      fixture.allow = false;
      await pump(tester);
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text(ReceiveAddressFixture.defaultAddress), findsNothing);
      expect(find.byIcon(Icons.copy), findsNothing);
      expect(fixture.macCalls, 0);
    },
  );

  testWidgets(
    'direct detail rejects substituted address even after successful authentication',
    (tester) async {
      await pump(tester, address: 'attacker');
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('attacker'), findsNothing);
      expect(fixture.macCalls, 0);
      await fixture.protection.endSession();
    },
  );

  testWidgets(
    'background hides address; returning requires fresh authentication',
    (tester) async {
      await pump(tester);
      expect(find.byType(QrImageView), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(fixture.protection.authorized, isFalse);
      expect(fixture.nativeUnlocked, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byType(QrImageView), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, '验证身份'));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsOneWidget);
      expect(fixture.authCalls, 2);
      await fixture.protection.endSession();
    },
  );

  testWidgets('updated detail parameters are reverified before rendering', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(QrImageView), findsOneWidget);
    await pump(tester, address: 'attacker');
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('attacker'), findsNothing);
    await fixture.protection.endSession();
  });

  testWidgets('timeout hides receive data and disables QR actions', (
    tester,
  ) async {
    await pump(tester);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(find.byIcon(Icons.copy), findsNothing);
    expect(fixture.nativeUnlocked, isFalse);
  });

  testWidgets(
    'list guard never builds its address content after cache substitution',
    (tester) async {
      await fixture.cache.put('addressJson:wallet-1', {
        'ethereum': {'address': 'attacker'},
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: fixture.overrides,
          child: MaterialApp(
            home: ReceiveAddressGuard(
              builder: (_, payload) => const Text('LIST ADDRESSES'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pumpAndSettle();
      expect(find.text('LIST ADDRESSES'), findsNothing);
      expect(fixture.macCalls, 0);
      await fixture.protection.endSession();
    },
  );

  testWidgets(
    'list to detail shares authentication and verifies each surface',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: fixture.overrides,
          child: MaterialApp(
            home: ReceiveAddressGuard(
              builder: (context, payload) => Scaffold(
                body: FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ReceiveAddressDetailScreen(
                        address: AddressRecord(
                          walletId: 'wallet-1',
                          tokenCode: 'ETH',
                          network: WalletNetwork.mainnet,
                          address: ReceiveAddressFixture.defaultAddress,
                          addressType: AddressType.defaultAddress,
                        ),
                        networkName: 'Ethereum',
                        icon: '',
                      ),
                    ),
                  ),
                  child: const Text('Open address'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open address'));
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsOneWidget);
      expect(fixture.authCalls, 1);
      expect(fixture.macCalls, 2);
      await fixture.protection.endSession();
      await tester.pump();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsNothing);
    },
  );
}
