import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/features/wallet/presentation/receive_address_detail_screen.dart';
import 'package:qwold/shared/widgets/wallet_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  const walletAddress = '0x02D7C7d8B9b75c760b20d96d102c5B51562d9E24';
  const address = AddressRecord(
    walletId: 'wallet-1',
    tokenCode: 'ETH',
    network: WalletNetwork.mainnet,
    address: walletAddress,
    addressType: AddressType.defaultAddress,
    name: 'Ethereum',
    symbol: 'ETH',
  );

  testWidgets('copies the address and shows a top tip', (tester) async {
    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText =
              (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: fixture.overrides,
        child: const MaterialApp(
          home: ReceiveAddressDetailScreen(
            address: address,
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
    final qrCode = tester.widget<QrImageView>(find.byType(QrImageView));
    expect(qrCode.eyeStyle.eyeShape, QrEyeShape.circle);
    expect(qrCode.dataModuleStyle.dataModuleShape, QrDataModuleShape.circle);
    expect(qrCode.errorCorrectionLevel, QrErrorCorrectLevel.Q);
    final qrContainer = tester.widget<Container>(
      find.byKey(const Key('receiveQrCodeContainer')),
    );
    expect(qrContainer.padding, const EdgeInsets.all(14));
    expect((qrContainer.decoration! as BoxDecoration).color, Colors.white);
    expect(qrCode.eyeStyle.color, Colors.black);
    expect(qrCode.dataModuleStyle.color, Colors.black);

    await tester.tap(find.byKey(const Key('receiveQrCodeSaveAction')));
    await tester.pumpAndSettle();
    expect(find.text('保存收款二维码'), findsOneWidget);
    expect(find.text('将二维码保存到手机相册'), findsOneWidget);
    expect(find.text('保存到相册'), findsOneWidget);
    expect(find.byKey(const Key('saveReceiveQrCode')), findsOneWidget);
    final sheetSize = tester.getSize(find.byType(WalletBottomSheetFrame));
    expect(sheetSize.height, greaterThan(280));
    await tester.tap(find.byKey(const Key('walletSheetCloseButton')));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.copy));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(copiedText, walletAddress);
    expect(find.byKey(const Key('wallet_top_tip')), findsOneWidget);
    expect(find.text('已复制 Ethereum 地址。'), findsOneWidget);

    await fixture.protection.endSession();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
  });
}
