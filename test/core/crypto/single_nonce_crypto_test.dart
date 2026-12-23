import 'package:qwold/core/crypto/single_nonce_creation_math.dart';
import 'package:qwold/core/crypto/single_nonce_root_key_derivation.dart';
import 'package:qwold/core/crypto/single_nonce_secp256k1_signer.dart';
import 'package:qwold/core/crypto/single_nonce_signing_math.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final root = List<int>.generate(32, (index) => index + 1);
  final slope = List<int>.generate(32, (index) => 0xa5 ^ index);

  test('hex decoding accepts EVM-prefixed signing payloads', () {
    expect(hexToBytes('0x01aB'), [0x01, 0xab]);
    expect(hexToBytes('0X01AB'), [0x01, 0xab]);
    expect(hexToBytes('01AB'), [0x01, 0xab]);
  });

  test('creation math recovers the card-one scalar from the base point', () {
    final init = InitWalletResult(
      initSession: const [0, 1],
      cardIndex: 1,
      keyVersion: 1,
      appShareLe: List.filled(32, 0),
      publicKey: hexToBytes(
        '5866666666666666666666666666666666666666666666666666666666666666',
      ),
      recoveryShare2Le: List.filled(32, 2),
      recoveryShare3Le: List.filled(32, 3),
    );
    final recovered = SingleNonceCreationMath.recoverCard1(
      init,
      smallRangeMin: 1,
      smallRangeMax: 20,
    );
    final shares = SingleNonceCreationMath.createCardShares(
      recovered.fullScalar,
      init.publicKey,
      smallRangeMin: 1,
      smallRangeMax: 20,
    );

    expect(recovered.fullScalar, BigInt.one);
    expect(recovered.appShareLe, List.filled(32, 0));
    expect(shares.cardShare2Le, hasLength(32));
    expect(shares.appShare3Le, hasLength(32));
  });

  test('HKDF-SHA512 vectors match Android and card firmware', () {
    expect(
      bytesToHex(SingleNonceRootKeyDerivation.deriveEd25519Seed(root))
          .toLowerCase(),
      'a77b05330b294e7223af292fafa3120c8506faf105b60984fbe9de4985cc2473',
    );
    expect(
      bytesToHex(SingleNonceRootKeyDerivation.deriveUnblockKey(root)),
      'E4BCEC61ED94D8664D731A62CD42A3F1DF9D1C93ECBCCA8448DAF1EC82CFE266',
    );
  });

  test('GF(256) golden vectors and every two-card pair recover root', () {
    expect(SingleNonceRootKeyDerivation.gfMultiply(0x57, 0x13), 0xfe);
    final shares = SingleNonceRootKeyDerivation.createRecoveryShares(
      root,
      slope,
    );
    for (final pair in const [(1, 2), (1, 3), (2, 3)]) {
      expect(
        SingleNonceRootKeyDerivation.recoverRoot(
          pair.$1,
          shares[pair.$1]!,
          pair.$2,
          shares[pair.$2]!,
        ),
        root,
      );
    }
  });

  test('recovery rejects duplicate indexes and malformed shares', () {
    expect(
      () => SingleNonceRootKeyDerivation.recoverRoot(1, root, 1, root),
      throwsArgumentError,
    );
    expect(
      () => SingleNonceRootKeyDerivation.recoverRoot(1, [1], 2, root),
      throwsArgumentError,
    );
  });

  test('secp256k1 cooperative round matches Android arithmetic', () {
    final d1 = BigInt.from(7);
    final d2 = BigInt.from(11);
    final d3 = BigInt.from(13);
    final k1 = BigInt.from(17);
    final k2 = BigInt.from(19);
    final blind = BigInt.from(23);
    final digest = sha256Bytes('dual-curve-single-nonce');
    final q1 = SingleNonceSecp256k1Math.compressedPublicKey(k1);

    final round2 = SingleNonceSecp256k1Math.computeRound2(
      digest: digest,
      q1Encoded: q1,
      d2: d2,
      d3: d3,
      k2: k2,
    );
    final blindedNonce = (blind * k1) % SingleNonceSecp256k1Math.order;
    final inputs = SingleNonceSecp256k1Math.precomputeCardInputs(
      round2,
      blindedNonce.modInverse(SingleNonceSecp256k1Math.order),
    );
    final cardS =
        (blind * (d1 * inputs.t1 + inputs.t2)) % SingleNonceSecp256k1Math.order;
    final privateKey = (d1 * d2 + d3) % SingleNonceSecp256k1Math.order;

    expect(
      round2.r.toRadixString(16),
      '6c709880b959eb7c5179b29cc5578fdc6cb2ae13ddcede29d5f81d95de0ab4aa',
    );
    expect(
      SingleNonceSecp256k1Math.verify(
        publicKey: SingleNonceSecp256k1Math.compressedPublicKey(privateKey),
        digest: digest,
        r: round2.r,
        s: cardS,
      ),
      isTrue,
    );
    expect(
      SingleNonceSecp256k1Math.verify(
        publicKey: SingleNonceSecp256k1Math.compressedPublicKey(privateKey),
        digest: digest,
        r: round2.r,
        s: (cardS + BigInt.one) % SingleNonceSecp256k1Math.order,
      ),
      isFalse,
    );
  });

  test('Ethereum aliases use recoverable secp256k1 signatures', () {
    for (final chainCode in const [
      'ETH',
      'ethereum',
      'EVM',
      'EVM:8453',
      '42161',
      'BSC',
      'BNB',
      'POL',
      'FLOW',
      'TRON',
      'TRX',
    ]) {
      expect(
        SingleNonceSecp256k1Signer.usesRecoverableSignature(chainCode),
        isTrue,
        reason: chainCode,
      );
    }
    expect(
      SingleNonceSecp256k1Signer.usesRecoverableSignature('BITCOIN'),
      isFalse,
    );
  });

  test('Ed25519/Solana aggregation matches RFC 8032 vector', () async {
    final publicKey = hexToBytes(
      'D75A980182B10AB7D54BFED3C964073A0EE172F3DAA62325AF021A68F707511A',
    );
    final expectedSignature = hexToBytes(
      'E5564300C360AC729086E2CC806E828A84877F1EB8E5D974D873E06522490155'
      '5FB8821590A33BACC61E39701CF9B46BD25BF5F0595BBE24655141438E7A100B',
    );
    final expectedResponse = BigInt.parse(
      bytesToHex(expectedSignature.sublist(32).reversed.toList()),
      radix: 16,
    );
    final signature = SingleNonceEd25519Math.aggregateSignature(
      encodedCommitment: expectedSignature.sublist(0, 32),
      appResponse: BigInt.one,
      cardResponse:
          (expectedResponse - BigInt.one) % SingleNonceEd25519Math.order,
    );

    expect(signature, expectedSignature);
    expect(
      await SingleNonceEd25519Math.verify(
        publicKey: publicKey,
        message: const [],
        signature: signature,
      ),
      isTrue,
    );
    signature[0] ^= 1;
    expect(
      await SingleNonceEd25519Math.verify(
        publicKey: publicKey,
        message: const [],
        signature: signature,
      ),
      isFalse,
    );
  });
}
