import 'dart:typed_data';

import 'package:qwold/core/crypto/single_nonce_creation_math.dart';
import 'package:qwold/core/crypto/single_nonce_signing_math.dart';
import 'package:qwold/core/crypto/wallet_card_mismatch_exception.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';

class SingleNonceEd25519Signer {
  const SingleNonceEd25519Signer._();

  static Future<Uint8List> coSign({
    required SingleNonceCardClient client,
    required String publicKeyHex,
    required Map<int, String> appSharesLeHex,
    required List<int> message,
  }) async {
    final expectedPublicKey = hexToBytes(publicKeyHex);
    final info = await client.getWalletInfo();
    if (!_same(info.publicKey, expectedPublicKey)) {
      throw const WalletCardMismatchException();
    }
    final shareHex = appSharesLeHex[info.cardIndex];
    if (shareHex == null) {
      throw StateError('No app share stored for card ${info.cardIndex}.');
    }
    final appShare = SingleNonceCreationMath.fromLittleEndian(
      hexToBytes(shareHex),
    );
    final begin = await client.beginSign();
    if (!_same(begin.publicKey, expectedPublicKey) ||
        begin.cardIndex != info.cardIndex ||
        begin.keyVersion != info.keyVersion) {
      throw StateError('Card signing context does not match wallet.');
    }
    try {
      final appNonce = SingleNonceCreationMath.randomScalar();
      final combined = SingleNonceCreationMath.add(
        SingleNonceCreationMath.decodePoint(begin.rCard),
        SingleNonceCreationMath.multiply(appNonce),
      );
      final encodedCommitment = SingleNonceCreationMath.encodePoint(combined);
      final challenge = SingleNonceEd25519Math.challengeScalar(
        encodedCommitment,
        begin.publicKey,
        message,
      );
      final appResponse =
          (appNonce + challenge * appShare) % SingleNonceCreationMath.order;
      final cardResponse = SingleNonceCreationMath.fromLittleEndian(
        await client.finishSign(
          begin.signSession,
          SingleNonceCreationMath.littleEndian32(challenge),
        ),
      );
      final signature = SingleNonceEd25519Math.aggregateSignature(
        encodedCommitment: encodedCommitment,
        appResponse: appResponse,
        cardResponse: cardResponse,
      );
      if (!await SingleNonceEd25519Math.verify(
        publicKey: begin.publicKey,
        message: message,
        signature: signature,
      )) {
        throw StateError('Aggregated Ed25519 signature verification failed.');
      }
      return signature;
    } catch (_) {
      await client.abortSign(begin.signSession).catchError((_) {});
      rethrow;
    }
  }

  static bool _same(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }
}
