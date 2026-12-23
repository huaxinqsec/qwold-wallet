import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/security/app_lock_controller.dart';
import 'package:qwold/features/address_book/data/address_book_network.dart';
import 'package:qwold/features/address_book/data/address_book_store.dart';
import 'package:qwold/features/wallet/presentation/transfer_form_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/security/app_lock_controller_test.dart'
    show LockTestAuth, LockTestStorage;

class _Store extends AddressBookStore {
  List<AddressBookEntry> entries = [];
  bool fail = false;
  @override
  Future<List<AddressBookEntry>> read() async {
    if (fail) throw StateError('storage');
    return List.of(entries);
  }
}

class _Fees extends WalletServerBuildClient {
  _Fees() : super(baseUri: Uri.parse('https://example.invalid'));
  @override
  Future<Map<String, Object?>> estimateFee(
    Map<String, Object?> request,
  ) async => {'transactionFee': .0001};
}

class _Transport implements BlockchainSdkTransport {
  final validated = <String>[];
  @override
  Future<void> initialize() async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<Map<String, Object?>> call(
    String handler,
    Map<String, Object?>? request, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (handler == 'verifyCommonAddress') {
      validated.add(request!['address'] as String);
    }
    return {'data': true};
  }
}

class _Light extends AppThemeController {
  @override
  AppThemeChoice build() => AppThemeChoice.light;
}

AddressBookEntry _entry(String id, String chain, {String memo = ''}) =>
    AddressBookEntry(
      id: id,
      name: 'Recipient $id',
      address: '0x${id.padLeft(40, '0')}',
      chain: chain,
      memo: memo,
    );

void main() {
  late _Store store;
  late _Transport sdk;
  late LockTestAuth auth;
  late AppLockController lock;
  setUp(() {
    store = _Store()
      ..entries = [
        _entry('1', 'EVM:1'),
        _entry('2', 'EVM:8453'),
        _entry('3', 'EVM:56'),
        _entry('4', 'EVM:1'),
      ];
    sdk = _Transport();
    auth = LockTestAuth();
    lock = AppLockController(
      storage: LockTestStorage(),
      authenticator: auth,
      setProtection: (_) async {},
    );
  });
  tearDown(() => lock.dispose());
  Future<void> pump(
    WidgetTester tester, {
    String chain = 'ETH',
    String? chainId,
    String network = 'mainnet',
    bool enabled = false,
    bool light = false,
    double scale = 1,
    TargetPlatform platform = TargetPlatform.android,
  }) async {
    await lock.initialize();
    if (enabled) await lock.setEnabled(true, 'test');
    auth.calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLockProvider.overrideWithValue(lock),
          addressBookStoreProvider.overrideWithValue(store),
          walletServerBuildClientProvider.overrideWithValue(_Fees()),
          blockchainSdkApiProvider.overrideWithValue(BlockchainSdkApi(sdk)),
          if (light) appThemeProvider.overrideWith(_Light.new),
        ],
        child: MaterialApp(
          theme: AppTheme.light.copyWith(platform: platform),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: TransferFormScreen(
            asset: TransferFormAsset(
              symbol: 'ETH',
              chainCode: chain,
              chainId: chainId,
              network: network,
              networkName: chain,
              networkSymbol: 'ETH',
              senderAddress: 'owner',
              balance: 2,
              decimals: 18,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byTooltip('從地址簿選擇').evaluate().isNotEmpty
          ? find.byTooltip('從地址簿選擇')
          : find.byTooltip('从地址簿选择'),
    );
    await tester.pumpAndSettle();
  }

  test('network matching joins mainnet and testnet without merging different chains', () {
    expect(addressBookNetworkIdentity('BNB'), 'EVM:56');
    expect(addressBookNetworkIdentity('BSC'), 'EVM:56');
    expect(addressBookNetworkIdentity('TRX'), 'TRON');
    expect(addressBookNetworkIdentity('bitcoin'), 'BTC');
    expect(addressBookNetworkIdentity('EVM', chainId: '8453'), 'EVM:8453');
    expect(addressBookNetworkIdentity('EVM'), '');
    expect(
      addressBookNetworkIdentity('EVM:11155111'),
      addressBookNetworkIdentity('ETH'),
    );
  });
  testWidgets(
    'entry sits left of paste; selection fills one address and validates it',
    (tester) async {
      await pump(tester);
      expect(
        tester.getCenter(find.byTooltip('从地址簿选择')).dx,
        lessThan(tester.getCenter(find.byTooltip('粘贴地址')).dx),
      );
      expect(find.text('Recipient 1'), findsOneWidget);
      expect(find.text('Recipient 4'), findsOneWidget);
      expect(find.text('Recipient 2'), findsNothing);
      expect(find.text('Recipient 3'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('pickRecipient-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('addressBookPickerList')), findsNothing);
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('transfer-recipient-field')),
            )
            .controller!
            .text,
        _entry('1', 'EVM:1').address,
      );
      expect(sdk.validated, contains(_entry('1', 'EVM:1').address));
    },
  );
  testWidgets('selection revalidates storage and blocks a tampered file', (
    tester,
  ) async {
    await pump(tester);
    store.fail = true;
    await tester.tap(find.byKey(const ValueKey('pickRecipient-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('addressBookPickerList')), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('transfer-recipient-field')))
          .controller!
          .text,
      isEmpty,
    );
  });

  testWidgets('selection rejects an entry changed since the list was loaded', (
    tester,
  ) async {
    await pump(tester);
    store.entries = [
      for (final e in store.entries)
        if (e.id == '1')
          AddressBookEntry(
            id: e.id,
            name: e.name,
            address: 'different-address',
            chain: e.chain,
          )
        else
          e,
    ];
    await tester.tap(find.byKey(const ValueKey('pickRecipient-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('addressBookPickerList')), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('transfer-recipient-field')))
          .controller!
          .text,
      isEmpty,
    );
  });

  testWidgets(
    'EVM chainId controls filtering for contract-token networks too',
    (tester) async {
      await pump(tester, chain: 'EVM', chainId: '8453');
      expect(find.text('Recipient 2'), findsOneWidget);
      expect(find.text('Recipient 1'), findsNothing);
      expect(find.text('Recipient 3'), findsNothing);
    },
  );
  testWidgets('search filters recipients and close leaves input unchanged', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(
      find.byKey(const Key('addressBookPickerSearch')),
      'Recipient 4',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pickRecipient-4')), findsOneWidget);
    expect(find.byKey(const ValueKey('pickRecipient-1')), findsNothing);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('transfer-recipient-field')))
          .controller!
          .text,
      isEmpty,
    );
  });
  testWidgets(
    'testnet offers the same chain recipients and validates after selection',
    (tester) async {
      await pump(tester, chain: 'EVM', chainId: '11155111', network: 'testnet');
      expect(find.text('Recipient 1'), findsOneWidget);
      expect(find.text('Recipient 2'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('pickRecipient-1')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('transfer-recipient-field')),
            )
            .controller!
            .text,
        _entry('1', 'EVM:1').address,
      );
      expect(sdk.validated, contains(_entry('1', 'EVM:1').address));
    },
  );
  testWidgets('protected picker reuses unlock and closes when device locks', (
    tester,
  ) async {
    await pump(tester, enabled: true);

    expect(auth.calls, 0);
    lock.deviceLocked();
    await tester.pumpAndSettle();
    expect(find.text('Recipient 1'), findsNothing);
    expect(find.byKey(const Key('addressBookPickerList')), findsNothing);
  });
  testWidgets('Memo records cannot silently lose their destination tag', (
    tester,
  ) async {
    store.entries = [_entry('8', 'XRP', memo: '123')];
    await pump(tester, chain: 'XRP');
    final tile = tester.widget<ListTile>(
      find.byKey(const ValueKey('pickRecipient-8')),
    );
    expect(tile.onTap, isNull);
    expect(find.textContaining('当前转账表单暂不支持'), findsOneWidget);
  });
  testWidgets(
    'storage failure displays retry without offering any recipients',
    (tester) async {
      store.fail = true;
      await pump(tester);
      expect(find.text('无法读取地址簿'), findsOneWidget);
      expect(find.byKey(const Key('addressBookPickerList')), findsNothing);
    },
  );
  for (final light in [false, true]) {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      testWidgets(
        'picker fits narrow screen and keyboard: light=$light platform=$platform',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(360, 780));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await pump(tester, light: light, scale: 1.5, platform: platform);
          expect(tester.takeException(), isNull);
          tester.view.viewInsets = FakeViewPadding(bottom: 300);
          addTearDown(tester.view.resetViewInsets);
          await tester.tap(find.byKey(const Key('addressBookPickerSearch')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
