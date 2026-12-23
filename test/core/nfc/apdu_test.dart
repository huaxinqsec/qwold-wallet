import 'dart:typed_data';

import 'package:qwold/core/nfc/protocol/apdu.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('APDU encoding matches the original Kotlin short-APDU format', () {
    final command = ApduCommand(
      instruction: 0x67,
      p1: 2,
      data: const [0x12, 0x34],
    );

    expect(bytesToHex(command.encode()), '80670200021234');
    expect(
      bytesToHex(
        ApduCommand.selectByAid(hexToBytes('68756178696e01')).encode(),
      ),
      '00A404000768756178696E01',
    );
  });

  test('APDU rejects invalid header bytes and extended payloads', () {
    expect(() => ApduCommand(instruction: 0x100), throwsRangeError);
    expect(
      () => ApduCommand(instruction: 1, data: Uint8List(256)),
      throwsArgumentError,
    );
  });

  test('APDU response separates data from status word', () {
    final response = ApduResponse.decode(hexToBytes('0102A0FF9000'));
    expect(bytesToHex(response.data), '0102A0FF');
    expect(response.statusWordHex, '9000');
    expect(response.isSuccess, isTrue);
    expect(() => ApduResponse.decode([0x90]), throwsFormatException);
  });

  test('hex and big-endian codecs reject malformed input', () {
    expect(bytesToHex(hexToBytes('aa 01 FF')), 'AA01FF');
    expect(() => hexToBytes('ABC'), throwsFormatException);
    expect(() => hexToBytes('GG'), throwsFormatException);
    expect(bytesToHex(encodeBeUint16(0xabcd)), 'ABCD');
    expect(decodeBeUint16([0xab, 0xcd], 0), 0xabcd);
    expect(() => decodeBeUint16([0], 0), throwsRangeError);
  });

  test('card status messages preserve native error semantics', () {
    expect(cardStatusMessage('63C2', '22'), contains('2 attempt'));
    expect(cardStatusMessage('6983', '22'), contains('blocked'));
    expect(cardStatusMessage('6982', '31'), contains('security condition'));
    expect(cardStatusMessage('6A80', '31'), 'APDU INS=31 failed, SW=6A80');
  });
}
