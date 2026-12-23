import 'dart:async';

import 'package:qwold/core/nfc/platform/method_channel_wallet_nfc.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('opens the Android NFC settings through the platform channel', () async {
    const channel = MethodChannel('test.wallet.nfc.settings');
    MethodCall? received;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          received = call;
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    await MethodChannelWalletNfc(channel: channel).openNfcSettings();

    expect(received?.method, 'openNfcSettings');
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/nfc');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('sends timeout and selected app locale', () async {
    MethodCall? received;
    messenger.setMockMethodCallHandler(channel, (call) async {
      received = call;
      return <String, Object?>{
        'identifier': 'A1B2',
        'maxTransceiveLength': 261,
        'extendedLengthSupported': false,
      };
    });
    final platform = MethodChannelWalletNfc(channel: channel);
    platform.setLocale(const Locale('en'));

    final session = await platform.startSession(
      timeout: const Duration(seconds: 45),
    );

    expect(received?.method, 'startSession');
    expect(received?.arguments, {'timeoutMs': 45000, 'locale': 'en'});
    expect(session.identifier, 'A1B2');
    expect(platform.sessionState, NfcSessionState.connected);
  });

  test('tracks transceive and close states', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'transceive') {
        expect(call.arguments, Uint8List.fromList([0x80, 0x10]));
        return Uint8List.fromList([0x90, 0]);
      }
      return null;
    });
    final platform = MethodChannelWalletNfc(channel: channel);

    expect(
      await platform.transceive(Uint8List.fromList([0x80, 0x10])),
      Uint8List.fromList([0x90, 0]),
    );
    expect(platform.sessionState, NfcSessionState.connected);
    await platform.stopSession();
    expect(platform.sessionState, NfcSessionState.closed);
  });

  test('failed session returns to idle and maps native error codes', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'NFC_DISABLED');
    });
    final platform = MethodChannelWalletNfc(channel: channel);

    await expectLater(
      platform.startSession(),
      throwsA(isA<PlatformException>()),
    );
    expect(platform.sessionState, NfcSessionState.idle);
    expect(
      WalletNfcErrorCode.fromPlatformCode('NFC_DISABLED'),
      WalletNfcErrorCode.disabled,
    );
    expect(
      WalletNfcErrorCode.fromPlatformCode('NFC_TRANSCEIVE_FAILED'),
      WalletNfcErrorCode.transceiveFailed,
    );
    expect(
      WalletNfcErrorCode.fromPlatformCode('NFC_SESSION_CLOSE_TIMEOUT'),
      WalletNfcErrorCode.transceiveFailed,
    );
    expect(
      WalletNfcErrorCode.fromPlatformCode('FUTURE_NATIVE_ERROR'),
      WalletNfcErrorCode.unknown,
    );
  });

  test('times out a native transceive that never completes', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) => Completer<Object?>().future,
    );
    final platform = MethodChannelWalletNfc(
      channel: channel,
      transceiveTimeout: const Duration(milliseconds: 10),
    );

    await expectLater(
      platform.transceive(Uint8List.fromList([0x80, 0x10])),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'NFC_TRANSCEIVE_FAILED',
        ),
      ),
    );
    expect(platform.sessionState, NfcSessionState.connected);
  });

  test('times out a native availability check that never completes', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) => Completer<Object?>().future,
    );
    final platform = MethodChannelWalletNfc(
      channel: channel,
      platformStatusTimeout: const Duration(milliseconds: 10),
    );

    await expectLater(
      platform.isAvailable(),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'NFC_TIMEOUT',
        ),
      ),
    );
  });

  test('times out a native session close that never completes', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) => Completer<Object?>().future,
    );
    final platform = MethodChannelWalletNfc(
      channel: channel,
      stopSessionTimeout: const Duration(milliseconds: 10),
    );

    await expectLater(
      platform.stopSession(),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'NFC_SESSION_CLOSE_TIMEOUT',
        ),
      ),
    );
    expect(platform.sessionState, NfcSessionState.closed);
  });
}
