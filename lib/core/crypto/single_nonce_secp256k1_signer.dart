import 'dart:math';
import 'dart:typed_data';

import 'package:qwold/core/crypto/single_nonce_signing_math.dart';
import 'package:qwold/core/crypto/wallet_card_mismatch_exception.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';

class SingleNonceSecp256k1Signer {
  const SingleNonceSecp256k1Signer._();

  static bool usesRecoverableSignature(String chainCode) {
    final normalized = chainCode.trim().toUpperCase();
    return normalized.startsWith('EVM:') ||
        RegExp(r'^\d+$').hasMatch(normalized) ||
        const {
          'BSC',
          'BNB',
          'BNBCHAIN',
          'EVM',
          'ETH',
          'ETHEREUM',
          'FLOW',
          'POL',
          'POLYGON',
          'TRON',
          'TRX',
        }.contains(normalized);
  }

  static Future<Uint8List> coSign({
    required SingleNonceCardClient client,
    required String publicKeyHex,
    required Map<int, Map<String, String>> appShares,
    required List<int> digest,
    required String chainCode,
  }) async {
    final expected = hexToBytes(publicKeyHex);
    final begin = await client.beginSecp256k1Sign();
    if (!_same(begin.publicKey, expected)) {
      throw const WalletCardMismatchException();
    }
    final share = appShares[begin.cardIndex];
    if (share == null) {
      throw StateError('No Secp256k1 app share for card ${begin.cardIndex}.');
    }
    final d2 = _bigEndian(hexToBytes(share['d2BeHex']!));
    final d3 = _bigEndian(hexToBytes(share['d3BeHex']!));
    final blinded = _bigEndian(begin.blindedNonce);
    try {
      final random = Random.secure();
      BigInt k;
      Secp256k1Round2 round;
      do {
        k = _randomScalar(random, SingleNonceSecp256k1Math.order);
        round = SingleNonceSecp256k1Math.computeRound2(
          digest: digest,
          q1Encoded: begin.q1,
          d2: d2,
          d3: d3,
          k2: k,
        );
      } while (round.recoveryId >= 2);
      final inputs = SingleNonceSecp256k1Math.precomputeCardInputs(
        round,
        blinded.modInverse(SingleNonceSecp256k1Math.order),
      );
      final cardS = _bigEndian(
        await client.finishSecp256k1Sign(
          begin.signSession,
          _bigEndian32(inputs.t1),
          _bigEndian32(inputs.t2),
        ),
      );
      var recoveryId = round.recoveryId;
      var s = cardS;
      final half = SingleNonceSecp256k1Math.order >> 1;
      if (s > half) {
        s = SingleNonceSecp256k1Math.order - s;
        recoveryId ^= 1;
      }
      if (!SingleNonceSecp256k1Math.verify(
        publicKey: expected,
        digest: digest,
        r: round.r,
        s: s,
      )) {
        throw StateError(
          'Collaborative Secp256k1 signature verification failed.',
        );
      }
      final raw = <int>[..._bigEndian32(round.r), ..._bigEndian32(s)];
      if (usesRecoverableSignature(chainCode)) {
        raw.add(recoveryId);
        return Uint8List.fromList(raw);
      }
      if ({
        'BITCOIN',
        'FRACTALBITCOIN',
        'BCH',
        'BSV',
      }.contains(chainCode.toUpperCase())) {
        return Uint8List.fromList(_der(round.r, s));
      }
      return Uint8List.fromList(raw);
    } catch (_) {
      await client.abortSecp256k1Sign(begin.signSession).catchError((_) {});
      rethrow;
    }
  }

  static BigInt _randomScalar(Random random, BigInt order) {
    while (true) {
      final value = _bigEndian(
        List<int>.generate(32, (_) => random.nextInt(256)),
      );
      if (value > BigInt.zero && value < order) return value;
    }
  }

  static BigInt _bigEndian(List<int> bytes) => BigInt.parse(
    bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join(),
    radix: 16,
  );
  static Uint8List _bigEndian32(BigInt value) {
    final out = Uint8List(32);
    var remaining = value;
    for (var i = 31; i >= 0; i--) {
      out[i] = (remaining & BigInt.from(255)).toInt();
      remaining >>= 8;
    }
    return out;
  }

  static List<int> _der(BigInt r, BigInt s) {
    List<int> integer(BigInt value) {
      final bytes = _bigEndian32(value).skipWhile((v) => v == 0).toList();
      final normalized = bytes.isEmpty ? [0] : bytes;
      return normalized.first & 0x80 != 0 ? [0, ...normalized] : normalized;
    }

    final body = [
      ...[0x02, integer(r).length],
      ...integer(r),
      ...[0x02, integer(s).length],
      ...integer(s),
    ];
    return [0x30, body.length, ...body];
  }

  static bool _same(List<int> a, List<int> b) =>
      a.length == b.length &&
      List.generate(a.length, (i) => a[i] == b[i]).every((v) => v);
}
