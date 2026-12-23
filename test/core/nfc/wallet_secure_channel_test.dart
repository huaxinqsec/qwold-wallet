import 'dart:math';
import 'dart:typed_data';

import 'package:qwold/core/nfc/config/wallet_card_issuer_config.dart';
import 'package:qwold/core/nfc/protocol/apdu.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/wallet_secure_channel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('trusts the embedded production issuer under key id 16', () {
    final publicKey =
        WalletCardIssuerConfig
            .productionTrustedIssuerKeys[WalletCardIssuerConfig
            .productionIssuerKeyId];

    expect(publicKey, isNotNull);
    expect(publicKey, hasLength(65));
    expect(publicKey!.first, 0x04);
    expect(
      bytesToHex(publicKey),
      '04C163534D8003F51352DE772DEFCA4E26759848742CB316D9E295DC3127ECB349C400EC7764EF883776669A36EF839E6ED5F947F0AE06DD2C079525FA7BF98F56',
    );
    expect(
      WalletCardIssuerConfig.trustedIssuerKeys[0x10],
      orderedEquals(publicKey),
    );
    expect(
      WalletCardIssuerConfig.trustedIssuerKeys.keys,
      orderedEquals([0x10]),
    );
  });

  test('verifies protocol vector certificate', () {
    final identity = WalletSecureChannel.verifyCertificate(
      _certificate,
      _vectorTrustedIssuerKeys,
    );

    expect(identity.issuerKeyId, 1);
    expect(bytesToHex(identity.serial), '0102030405060708');
    expect(bytesToHex(identity.cardId), '000102030405060708090A0B0C0D0E0F');
    expect(identity.protocolVersion, WalletSecureChannel.protocolVersion);
  });

  test('rejects tampered and unknown-issuer certificates', () {
    final tampered = Uint8List.fromList(_certificate)..last ^= 1;
    expect(
      () => WalletSecureChannel.verifyCertificate(
        tampered,
        _vectorTrustedIssuerKeys,
      ),
      throwsA(isA<WalletSecureChannelException>()),
    );
    final unknownIssuer = Uint8List.fromList(_certificate)..[1] = 2;
    expect(
      () => WalletSecureChannel.verifyCertificate(
        unknownIssuer,
        _vectorTrustedIssuerKeys,
      ),
      throwsA(isA<WalletSecureChannelException>()),
    );
  });

  test('establishes channel and wraps a business APDU byte-exactly', () async {
    var exchangeIndex = 0;
    final messenger = await WalletSecureChannel.establish(
      trustedIssuerKeys: _vectorTrustedIssuerKeys,
      random: _vectorRandom(),
      exchange: (command) async {
        switch (exchangeIndex++) {
          case 0:
            expect(command.instruction, 0x14);
            return _success(_certificate);
          case 1:
            expect(command.instruction, 0x15);
            expect(
              bytesToHex(command.data),
              '10${_hexRange(0x10, 16)}${bytesToHex(_hostPublicKey)}',
            );
            return _success(_openResponse);
          case 2:
            expect(command.instruction, 0x16);
            expect(bytesToHex(command.data), bytesToHex(_confirmRequest));
            return _success(const [0x10]);
          case 3:
            expect(command.instruction, 0x17);
            expect(bytesToHex(command.data), bytesToHex(_secureRequest));
            return _success(_secureResponse);
          default:
            fail('Unexpected APDU exchange.');
        }
      },
    );

    final response = await messenger.send(ApduCommand(instruction: 0x40));

    expect(response.statusWord, 0x9000);
    expect(response.data, orderedEquals(List<int>.generate(21, (i) => i)));
    expect(exchangeIndex, 4);
  });

  test('authentication failure closes channel without retry', () async {
    var exchangeCount = 0;
    final messenger = await WalletSecureChannel.establish(
      trustedIssuerKeys: _vectorTrustedIssuerKeys,
      random: _vectorRandom(),
      exchange: (command) async {
        exchangeCount++;
        if (command.instruction == 0x14) return _success(_certificate);
        if (command.instruction == 0x15) return _success(_openResponse);
        if (command.instruction == 0x16) return _success(const [0x10]);
        final tampered = Uint8List.fromList(_secureResponse)..last ^= 1;
        return _success(tampered);
      },
    );

    await expectLater(
      messenger.send(ApduCommand(instruction: 0x40)),
      throwsA(isA<WalletSecureChannelException>()),
    );
    final countAfterFailure = exchangeCount;
    await expectLater(
      messenger.send(ApduCommand(instruction: 0x40)),
      throwsA(isA<WalletSecureChannelException>()),
    );
    expect(exchangeCount, countAfterFailure);
  });

  test('decrypts the firmware maximum 212-byte response', () async {
    final messenger = await WalletSecureChannel.establish(
      trustedIssuerKeys: _vectorTrustedIssuerKeys,
      random: _vectorRandom(),
      exchange: (command) async {
        if (command.instruction == 0x14) return _success(_certificate);
        if (command.instruction == 0x15) return _success(_openResponse);
        if (command.instruction == 0x16) return _success(const [0x10]);
        expect(command.instruction, 0x17);
        return _success(_maximumSecureResponse);
      },
    );

    final response = await messenger.send(
      ApduCommand(instruction: 0x2d, data: List<int>.filled(99, 0x5a)),
    );

    expect(response.statusWord, 0x9000);
    expect(response.data.length, 212);
    expect(response.data, orderedEquals(List<int>.generate(212, (i) => i)));
  });
}

ApduResponse _success(List<int> data) =>
    ApduResponse(data: data, statusWord: 0x9000);

_VectorRandom _vectorRandom() => _VectorRandom([
  ...List<int>.generate(16, (index) => 0x10 + index),
  ...List<int>.filled(31, 0),
  3,
]);

String _hexRange(int start, int length) =>
    bytesToHex(List<int>.generate(length, (index) => start + index));

class _VectorRandom implements Random {
  _VectorRandom(this.values);

  final List<int> values;
  var _index = 0;

  @override
  bool nextBool() => nextInt(2) == 1;

  @override
  double nextDouble() => nextInt(1 << 26) / (1 << 26);

  @override
  int nextInt(int max) {
    if (_index >= values.length) fail('Deterministic random input exhausted.');
    return values[_index++] % max;
  }
}

final Uint8List _certificate = hexToBytes(
  '01010102030405060708000102030405060708090a0b0c0d0e0f10047cf27b188d034f7e8a52380304b51ac3c08969e277f21b35a60b48fc4766997807775510db8ed040293d9ac69f7430dbba7dade63ce982299e04b79d227873d1431f88823fa2d38ab9eb2b41fad53ada414cee872703c89d4fb51b189e4550a6c94bb80c8b4258bfd933d0e2dd1cd675fd45d697e10f83f021792b78432e1335',
);
final Map<int, Uint8List> _vectorTrustedIssuerKeys = {
  1: hexToBytes(
    '044463361ca423749258afb080a974bfb88568dec34a4a9f37ecd078c41f589091bba1b83d8ba873f1114d501d3974063ea46e86477825739a58c265cd2df09883',
  ),
};
final Uint8List _hostPublicKey = hexToBytes(
  '045ecbe4d1a6330a44c8f7ef951d4bf165e6c6b721efada985fb41661bc6e7fd6c8734640c4998ff7e374b06ce1a64a2ecd82ab036384fb83d9a79b127a27d5032',
);
final Uint8List _openResponse = hexToBytes(
  '10202122232425262728292a2b2c2d2e2f30313233343536376a99e0b303da9dbc20d3d7508eec0cbb',
);
final Uint8List _confirmRequest = hexToBytes(
  '303132333435363770f9281eac490f43fad2bbbac95c4b5b',
);
final Uint8List _secureRequest = hexToBytes(
  '000000017e6ef5d6bd5bd1164710cf0755eaa446203cdddd47e2782ab7c964d7d918379d',
);
final Uint8List _secureResponse = hexToBytes(
  '00000001b232a6f51d50f4756591fbb4e8fa59cc179775c4804101f1b9385336346525c7bd389a23dce3d8144c2316d20129dcaf',
);
final Uint8List _maximumSecureResponse = hexToBytes(
  '00000001b232a6f51d50f4756591fbb4e8fa59ccb5a51e20a749829c4e0ad24832d0417f463d4092fe138222e7ff9bac047f6a1bdb14eb9de7413474cd19a3208658642dd48ae1bfb0bf9bc05b828fff49ac0330c18c41979e74d801b4ab60d92fc01b3031245868ad8903a9b8f23dfc57c7f2e6cc59e8b78a5a5252316c8a58db41cfe4521a44588cc142816b6ff2c2a362d446697a6d922ed92458c635a8c2db0f25d9b3184bbdc6116e87af85ee332f2aa144f702262b176d4c0bfebb9b74ebeae9245093460d40a9278200cb9c8360768437019ad3f7fa53f2f14a0f7eaa718eaeca3a1f08e83102141159aba95a90b3ced9',
);
