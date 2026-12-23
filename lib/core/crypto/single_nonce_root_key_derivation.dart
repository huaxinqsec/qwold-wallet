import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

abstract final class SingleNonceRootKeyDerivation {
  static final _hkdfSalt = ascii.encode('huaxin-wallet-root-v1');
  static final _ed25519Info = ascii.encode('huaxin-wallet-ed25519-v1');
  static final _unblockInfo = ascii.encode('huaxin-wallet-unblock-v1');

  static Uint8List deriveEd25519Seed(List<int> rootSecret) {
    _require32(rootSecret, 'rootSecret');
    return _hkdfSha512(rootSecret, _ed25519Info, 32);
  }

  static Uint8List deriveUnblockKey(List<int> rootSecret) {
    _require32(rootSecret, 'rootSecret');
    return _hkdfSha512(rootSecret, _unblockInfo, 32);
  }

  static Map<int, Uint8List> createRecoveryShares(
    List<int> rootSecret,
    List<int> slope,
  ) {
    _require32(rootSecret, 'rootSecret');
    _require32(slope, 'slope');
    return {
      for (var index = 1; index <= 3; index++)
        index: Uint8List.fromList([
          for (var offset = 0; offset < 32; offset++)
            rootSecret[offset] ^ gfMultiply(slope[offset], index),
        ]),
    };
  }

  static Uint8List recoverRoot(
    int leftIndex,
    List<int> leftShare,
    int rightIndex,
    List<int> rightShare,
  ) {
    if (leftIndex < 1 ||
        leftIndex > 3 ||
        rightIndex < 1 ||
        rightIndex > 3 ||
        leftIndex == rightIndex) {
      throw ArgumentError('Recovery requires two different card indexes.');
    }
    _require32(leftShare, 'leftShare');
    _require32(rightShare, 'rightShare');
    final denominatorInverse = _gfInverse(leftIndex ^ rightIndex);
    return Uint8List.fromList([
      for (var offset = 0; offset < 32; offset++)
        leftShare[offset] ^
            gfMultiply(
              gfMultiply(
                leftShare[offset] ^ rightShare[offset],
                denominatorInverse,
              ),
              leftIndex,
            ),
    ]);
  }

  static int gfMultiply(int left, int right) {
    if (left < 0 || left > 0xff || right < 0 || right > 0xff) {
      throw RangeError('GF(256) operands must be bytes.');
    }
    var a = left;
    var b = right;
    var result = 0;
    for (var bit = 0; bit < 8; bit++) {
      if (b & 1 != 0) {
        result ^= a;
      }
      a = a & 0x80 != 0 ? (a << 1) ^ 0x11b : a << 1;
      b >>= 1;
    }
    return result & 0xff;
  }

  static Uint8List _hkdfSha512(List<int> ikm, List<int> info, int length) {
    if (length < 1 || length > 64) {
      throw RangeError.range(length, 1, 64, 'length');
    }
    final prk = Hmac(sha512, _hkdfSalt).convert(ikm).bytes;
    final output = Hmac(sha512, prk).convert([...info, 1]).bytes;
    return Uint8List.fromList(output.sublist(0, length));
  }

  static int _gfInverse(int value) {
    if (value == 0) {
      throw ArgumentError('Zero has no GF(256) inverse.');
    }
    var result = 1;
    var base = value;
    var exponent = 254;
    while (exponent != 0) {
      if (exponent & 1 != 0) {
        result = gfMultiply(result, base);
      }
      base = gfMultiply(base, base);
      exponent >>= 1;
    }
    return result;
  }

  static void _require32(List<int> value, String name) {
    if (value.length != 32) {
      throw ArgumentError.value(value.length, name, 'Must contain 32 bytes.');
    }
    if (value.any((byte) => byte < 0 || byte > 0xff)) {
      throw ArgumentError.value(value, name, 'Contains a non-byte value.');
    }
  }
}
