import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/apdu.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';
import 'package:qwold/core/nfc/protocol/wallet_secure_channel.dart';

SingleNonceCardClient plaintextCardClient(WalletNfcPlatform platform) =>
    SingleNonceCardClient(
      platform,
      secureChannelEstablisher: (_) async =>
          _PlaintextSecureMessenger(platform),
    );

class _PlaintextSecureMessenger implements SecureApduMessenger {
  _PlaintextSecureMessenger(this._platform);

  final WalletNfcPlatform _platform;

  @override
  Future<ApduResponse> send(ApduCommand command) async =>
      ApduResponse.decode(await _platform.transceive(command.encode()));

  @override
  void close() {}
}
