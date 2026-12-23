import 'dart:typed_data';

Uint8List hexToBytes(String value) {
  final compact = value.replaceAll(RegExp(r'\s+'), '');
  final normalized =
      (compact.startsWith('0x') || compact.startsWith('0X')
              ? compact.substring(2)
              : compact)
          .toUpperCase();
  if (normalized.length.isOdd || !RegExp(r'^[0-9A-F]*$').hasMatch(normalized)) {
    throw const FormatException('Hex must contain complete byte pairs.');
  }
  return Uint8List.fromList([
    for (var index = 0; index < normalized.length; index += 2)
      int.parse(normalized.substring(index, index + 2), radix: 16),
  ]);
}

String bytesToHex(List<int> value) {
  return value
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join()
      .toUpperCase();
}
