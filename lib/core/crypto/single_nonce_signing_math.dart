import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:pointycastle/ecc/api.dart';

class Secp256k1Round2 {
  const Secp256k1Round2({
    required this.r,
    required this.s1,
    required this.s2,
    required this.recoveryId,
  });

  final BigInt r;
  final BigInt s1;
  final BigInt s2;
  final int recoveryId;
}

class Secp256k1CardInputs {
  const Secp256k1CardInputs(this.t1, this.t2);

  final BigInt t1;
  final BigInt t2;
}

abstract final class SingleNonceSecp256k1Math {
  static final domain = ECDomainParameters('secp256k1');
  static BigInt get order => domain.n;

  static Secp256k1Round2 computeRound2({
    required List<int> digest,
    required List<int> q1Encoded,
    required BigInt d2,
    required BigInt d3,
    required BigInt k2,
  }) {
    if (digest.length != 32) {
      throw ArgumentError.value(digest.length, 'digest', 'Must be 32 bytes.');
    }
    _requireScalar(d2, 'd2');
    if (d3 < BigInt.zero || d3 >= order) {
      throw ArgumentError.value(d3, 'd3', 'Must be canonical.');
    }
    _requireScalar(k2, 'k2');
    final q1 = domain.curve.decodePoint(Uint8List.fromList(q1Encoded));
    if (q1 == null || q1.isInfinity) {
      throw ArgumentError.value(q1Encoded, 'q1Encoded', 'Invalid point.');
    }
    final commitment = q1 * k2;
    if (commitment == null || commitment.isInfinity) {
      throw StateError('Generated the point at infinity.');
    }
    final commitmentX = commitment.x!.toBigInteger()!;
    final r = commitmentX % order;
    if (r == BigInt.zero) {
      throw StateError('Generated zero ECDSA r.');
    }
    final k2Inverse = k2.modInverse(order);
    final s1 = (k2Inverse * d2 * r) % order;
    final z = _unsignedBigInt(digest);
    final s2 = (k2Inverse * (z + d3 * r)) % order;
    if (s1 == BigInt.zero) {
      throw StateError('Generated zero ECDSA s1.');
    }
    final y = commitment.y!.toBigInteger()!;
    final recoveryId = (commitmentX >= order ? 2 : 0) | (y.isOdd ? 1 : 0);
    return Secp256k1Round2(r: r, s1: s1, s2: s2, recoveryId: recoveryId);
  }

  static Secp256k1CardInputs precomputeCardInputs(
    Secp256k1Round2 round2,
    BigInt blindedNonceInverse,
  ) {
    _requireScalar(blindedNonceInverse, 'blindedNonceInverse');
    final t1 = (round2.s1 * blindedNonceInverse) % order;
    final t2 = (round2.s2 * blindedNonceInverse) % order;
    if (t1 == BigInt.zero) {
      throw StateError('Generated zero t1.');
    }
    return Secp256k1CardInputs(t1, t2);
  }

  static bool verify({
    required List<int> publicKey,
    required List<int> digest,
    required BigInt r,
    required BigInt s,
  }) {
    if (digest.length != 32 ||
        r <= BigInt.zero ||
        r >= order ||
        s <= BigInt.zero ||
        s >= order) {
      return false;
    }
    final point = domain.curve.decodePoint(Uint8List.fromList(publicKey));
    if (point == null || point.isInfinity) {
      return false;
    }
    final inverse = s.modInverse(order);
    final u1 = (_unsignedBigInt(digest) * inverse) % order;
    final u2 = (r * inverse) % order;
    final generatorTerm = domain.G * u1;
    final publicKeyTerm = point * u2;
    if (generatorTerm == null || publicKeyTerm == null) {
      return false;
    }
    final result = generatorTerm + publicKeyTerm;
    return result != null &&
        !result.isInfinity &&
        result.x!.toBigInteger()! % order == r;
  }

  static Uint8List compressedPublicKey(BigInt privateKey) {
    _requireScalar(privateKey, 'privateKey');
    return (domain.G * privateKey)!.getEncoded(true);
  }

  static void _requireScalar(BigInt value, String name) {
    if (value <= BigInt.zero || value >= order) {
      throw ArgumentError.value(value, name, 'Must be in [1, n-1].');
    }
  }
}

abstract final class SingleNonceEd25519Math {
  static final order =
      (BigInt.one << 252) +
      BigInt.parse('27742317777372353535851937790883648493');

  static BigInt challengeScalar(
    List<int> encodedCommitment,
    List<int> publicKey,
    List<int> message,
  ) {
    if (encodedCommitment.length != 32 || publicKey.length != 32) {
      throw ArgumentError('Ed25519 points must contain 32 bytes.');
    }
    final digest = sha512.convert([
      ...encodedCommitment,
      ...publicKey,
      ...message,
    ]).bytes;
    return _littleEndianBigInt(digest) % order;
  }

  static Uint8List aggregateSignature({
    required List<int> encodedCommitment,
    required BigInt appResponse,
    required BigInt cardResponse,
  }) {
    if (encodedCommitment.length != 32 ||
        appResponse < BigInt.zero ||
        appResponse >= order ||
        cardResponse < BigInt.zero ||
        cardResponse >= order) {
      throw ArgumentError('Non-canonical Ed25519 signing value.');
    }
    final response = (appResponse + cardResponse) % order;
    return Uint8List.fromList([
      ...encodedCommitment,
      ..._littleEndian32(response),
    ]);
  }

  static Future<bool> verify({
    required List<int> publicKey,
    required List<int> message,
    required List<int> signature,
  }) async {
    if (publicKey.length != 32 || signature.length != 64) {
      return false;
    }
    return Ed25519().verify(
      message,
      signature: Signature(
        signature,
        publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519),
      ),
    );
  }
}

BigInt _unsignedBigInt(List<int> bytes) {
  return BigInt.parse(
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(),
    radix: 16,
  );
}

BigInt _littleEndianBigInt(List<int> bytes) =>
    _unsignedBigInt(bytes.reversed.toList());

Uint8List _littleEndian32(BigInt value) {
  final bytes = Uint8List(32);
  var remaining = value;
  for (var index = 0; index < bytes.length; index++) {
    bytes[index] = (remaining & BigInt.from(0xff)).toInt();
    remaining >>= 8;
  }
  return bytes;
}

Uint8List sha256Bytes(String value) =>
    Uint8List.fromList(sha256.convert(utf8.encode(value)).bytes);
