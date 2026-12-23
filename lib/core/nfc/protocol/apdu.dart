import 'dart:typed_data';

class ApduCommand {
  ApduCommand({
    required this.instruction,
    this.cla = 0x80,
    this.p1 = 0,
    this.p2 = 0,
    List<int> data = const [],
  }) : data = Uint8List.fromList(data) {
    for (final value in [cla, instruction, p1, p2]) {
      if (value < 0 || value > 0xff) {
        throw RangeError.range(value, 0, 0xff);
      }
    }
    if (this.data.length > 0xff) {
      throw ArgumentError.value(
        data.length,
        'data',
        'Short APDU limit is 255 bytes.',
      );
    }
  }

  factory ApduCommand.selectByAid(List<int> aid) {
    return ApduCommand(cla: 0, instruction: 0xa4, p1: 0x04, data: aid);
  }

  final int cla;
  final int instruction;
  final int p1;
  final int p2;
  final Uint8List data;

  Uint8List encode() =>
      Uint8List.fromList([cla, instruction, p1, p2, data.length, ...data]);

  String get instructionHex =>
      instruction.toRadixString(16).padLeft(2, '0').toUpperCase();
}

class ApduResponse {
  ApduResponse({required List<int> data, required this.statusWord})
    : data = Uint8List.fromList(data) {
    if (statusWord < 0 || statusWord > 0xffff) {
      throw RangeError.range(statusWord, 0, 0xffff);
    }
  }

  factory ApduResponse.decode(List<int> raw) {
    if (raw.length < 2) {
      throw const FormatException('APDU response must include a status word.');
    }
    return ApduResponse(
      data: raw.sublist(0, raw.length - 2),
      statusWord: (raw[raw.length - 2] << 8) | raw.last,
    );
  }

  final Uint8List data;
  final int statusWord;

  bool get isSuccess => statusWord == 0x9000;
  String get statusWordHex =>
      statusWord.toRadixString(16).padLeft(4, '0').toUpperCase();
}

class CardStatusException implements Exception {
  const CardStatusException({
    required this.statusWord,
    required this.instruction,
    required this.message,
  });

  final String statusWord;
  final String instruction;
  final String message;

  @override
  String toString() => 'CardStatusException(ins=$instruction, sw=$statusWord)';
}

String cardStatusMessage(String statusWord, String instruction) {
  final normalized = statusWord.toUpperCase();
  if (normalized == '6983') {
    return 'Card password is blocked after five incorrect attempts';
  }
  if (normalized.startsWith('63C')) {
    final retries = int.tryParse(normalized.substring(3), radix: 16) ?? 0;
    return 'Incorrect card password. $retries attempt(s) remaining';
  }
  if (normalized == '6982') {
    return 'Card security condition is not satisfied';
  }
  if (normalized == '6989') {
    return 'Unblock authorization does not match the blocked card';
  }
  return 'APDU INS=$instruction failed, SW=$normalized';
}

Uint8List encodeBeUint16(int value) {
  if (value < 0 || value > 0xffff) {
    throw RangeError.range(value, 0, 0xffff);
  }
  return Uint8List.fromList([value >> 8, value & 0xff]);
}

int decodeBeUint16(List<int> value, int offset) {
  if (offset < 0 || offset + 1 >= value.length) {
    throw RangeError('Two bytes are required at offset $offset.');
  }
  return (value[offset] << 8) | value[offset + 1];
}
