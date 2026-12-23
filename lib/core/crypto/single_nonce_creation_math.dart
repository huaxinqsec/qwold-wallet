import 'dart:math';

import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:flutter/foundation.dart';

class Ed25519Card1Recovery {
  Ed25519Card1Recovery({
    required this.fullScalar,
    required List<int> appShareLe,
  }) : appShareLe = Uint8List.fromList(appShareLe);

  final BigInt fullScalar;
  final Uint8List appShareLe;
}

class Ed25519CardShares {
  Ed25519CardShares({
    required List<int> cardShare2Le,
    required List<int> appShare2Le,
    required List<int> cardShare3Le,
    required List<int> appShare3Le,
  }) : cardShare2Le = Uint8List.fromList(cardShare2Le),
       appShare2Le = Uint8List.fromList(appShare2Le),
       cardShare3Le = Uint8List.fromList(cardShare3Le),
       appShare3Le = Uint8List.fromList(appShare3Le);

  final Uint8List cardShare2Le;
  final Uint8List appShare2Le;
  final Uint8List cardShare3Le;
  final Uint8List appShare3Le;
}

abstract final class SingleNonceCreationMath {
  static final _field = (BigInt.one << 255) - BigInt.from(19);
  static final order =
      (BigInt.one << 252) +
      BigInt.parse('27742317777372353535851937790883648493');
  static final _d =
      (-BigInt.from(121665) * _inverse(BigInt.from(121666))) % _field;
  static final _baseY = (BigInt.from(4) * _inverse(BigInt.from(5))) % _field;
  static final _base = (_recoverX(_baseY, BigInt.zero), _baseY);
  static final _identity = (BigInt.zero, BigInt.one);

  static BigInt randomScalar() {
    final random = Random.secure();
    while (true) {
      final value = BigInt.parse(
        List<int>.generate(
          32,
          (_) => random.nextInt(256),
        ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(),
        radix: 16,
      );
      if (value > BigInt.zero && value < order) return value;
    }
  }

  static (BigInt, BigInt) decodePoint(List<int> encoded) {
    if (encoded.length != 32)
      throw ArgumentError('Ed25519 point must be 32 bytes.');
    final value = _fromLittleEndian(encoded);
    final sign = (value >> 255) & BigInt.one;
    return (
      _recoverX(value & ((BigInt.one << 255) - BigInt.one), sign),
      value & ((BigInt.one << 255) - BigInt.one),
    );
  }

  static (BigInt, BigInt) multiply(BigInt scalar) => _multiply(scalar);
  static (BigInt, BigInt) add((BigInt, BigInt) left, (BigInt, BigInt) right) =>
      _add(left, right);
  static Uint8List encodePoint((BigInt, BigInt) point) => _encodePoint(point);
  static BigInt fromLittleEndian(List<int> bytes) => _fromLittleEndian(bytes);
  static Uint8List littleEndian32(BigInt value) => _littleEndian32(value);

  static Ed25519Card1Recovery recoverCard1(
    InitWalletResult init, {
    required int smallRangeMin,
    required int smallRangeMax,
  }) {
    final appShare = _fromLittleEndian(init.appShareLe) % order;
    for (
      var candidate = smallRangeMin;
      candidate <= smallRangeMax;
      candidate++
    ) {
      final scalar = (appShare + BigInt.from(candidate)) % order;
      if (listEquals(_encodePoint(_multiply(scalar)), init.publicKey)) {
        return Ed25519Card1Recovery(
          fullScalar: scalar,
          appShareLe: _littleEndian32(appShare),
        );
      }
    }
    throw StateError(
      'Card share is outside advertised range [$smallRangeMin,$smallRangeMax].',
    );
  }

  static Ed25519CardShares createCardShares(
    BigInt fullScalar,
    List<int> publicKey, {
    required int smallRangeMin,
    required int smallRangeMax,
    Random? random,
  }) {
    final secureRandom = random ?? Random.secure();
    BigInt randomShare() => BigInt.from(
      smallRangeMin + secureRandom.nextInt(smallRangeMax - smallRangeMin + 1),
    );
    final card2 = randomShare();
    final card3 = randomShare();
    final app2 = (fullScalar - card2) % order;
    final app3 = (fullScalar - card3) % order;
    if (!listEquals(_encodePoint(_multiply(card2 + app2)), publicKey) ||
        !listEquals(_encodePoint(_multiply(card3 + app3)), publicKey)) {
      throw StateError('Generated Ed25519 shares failed verification.');
    }
    return Ed25519CardShares(
      cardShare2Le: _littleEndian32(card2),
      appShare2Le: _littleEndian32(app2),
      cardShare3Le: _littleEndian32(card3),
      appShare3Le: _littleEndian32(app3),
    );
  }

  static BigInt _inverse(BigInt value) =>
      value.modPow(_field - BigInt.two, _field);

  static BigInt _recoverX(BigInt y, BigInt sign) {
    final ySquared = y * y % _field;
    final xSquared =
        (ySquared - BigInt.one) * _inverse(_d * ySquared + BigInt.one) % _field;
    var x = xSquared.modPow(
      (_field + BigInt.from(3)) ~/ BigInt.from(8),
      _field,
    );
    if (x * x % _field != xSquared) {
      final sqrtMinusOne = BigInt.two.modPow(
        (_field - BigInt.one) ~/ BigInt.from(4),
        _field,
      );
      x = x * sqrtMinusOne % _field;
    }
    if (x * x % _field != xSquared) {
      throw StateError('Invalid Edwards25519 point.');
    }
    return x.isOdd == sign.isOdd ? x : _field - x;
  }

  static (BigInt, BigInt) _add((BigInt, BigInt) left, (BigInt, BigInt) right) {
    final (x1, y1) = left;
    final (x2, y2) = right;
    final factor = _d * x1 * x2 * y1 * y2 % _field;
    return (
      (x1 * y2 + y1 * x2) * _inverse(BigInt.one + factor) % _field,
      (y1 * y2 + x1 * x2) * _inverse(BigInt.one - factor) % _field,
    );
  }

  static (BigInt, BigInt) _multiply(BigInt scalar) {
    var result = _identity;
    var addend = _base;
    var remaining = scalar % order;
    while (remaining > BigInt.zero) {
      if (remaining.isOdd) result = _add(result, addend);
      addend = _add(addend, addend);
      remaining >>= 1;
    }
    return result;
  }

  static Uint8List _encodePoint((BigInt, BigInt) point) {
    final bytes = _littleEndian32Value(point.$2);
    if (point.$1.isOdd) bytes[31] |= 0x80;
    return bytes;
  }

  static BigInt _fromLittleEndian(List<int> bytes) => BigInt.parse(
    bytes.reversed.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(),
    radix: 16,
  );

  static Uint8List _littleEndian32(BigInt value) {
    return _littleEndian32Value(value % order);
  }

  static Uint8List _littleEndian32Value(BigInt value) {
    final output = Uint8List(32);
    var remaining = value;
    for (var index = 0; index < output.length; index++) {
      output[index] = (remaining & BigInt.from(0xff)).toInt();
      remaining >>= 8;
    }
    return output;
  }
}
