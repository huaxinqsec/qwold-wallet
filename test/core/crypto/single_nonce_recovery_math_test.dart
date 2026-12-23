import 'dart:typed_data';

import 'package:qwold/core/crypto/single_nonce_creation_math.dart';
import 'package:qwold/core/crypto/single_nonce_recovery_math.dart';
import 'package:qwold/core/crypto/single_nonce_root_key_derivation.dart';
import 'package:qwold/core/crypto/single_nonce_signing_math.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/rotation_resume_policy.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final root = Uint8List(32)..[31] = 7;
  final shares = SingleNonceRootKeyDerivation.createRecoveryShares(
    root,
    List<int>.generate(32, (index) => index + 1),
  );
  final secpPublicKey = SingleNonceSecp256k1Math.compressedPublicKey(
    BigInt.from(7),
  );
  final seed = SingleNonceRootKeyDerivation.deriveEd25519Seed(root);
  final digest = Uint8List.fromList(sha512.convert(seed).bytes);
  digest[0] &= 248;
  digest[31] &= 63;
  digest[31] |= 64;
  final order = SingleNonceCreationMath.order;
  final edScalar =
      SingleNonceCreationMath.fromLittleEndian(digest.sublist(0, 32)) % order;
  final edPublicKey = SingleNonceCreationMath.encodePoint(
    SingleNonceCreationMath.multiply(edScalar),
  );
  RecoveryShare card(int index) => RecoveryShare(
    cardIndex: index,
    keyVersion: 3,
    ed25519PublicKey: edPublicKey,
    secp256k1PublicKey: secpPublicKey,
    share: shares[index]!,
  );

  test(
    'rotation plan is deterministic across retries and recovery card order',
    () {
      final first = SingleNonceRecoveryMath.createRotationPlan(
        card(1),
        card(2),
      );
      for (final restarted in [
        SingleNonceRecoveryMath.createRotationPlan(card(1), card(2)),
        SingleNonceRecoveryMath.createRotationPlan(card(2), card(1)),
        SingleNonceRecoveryMath.createRotationPlan(card(1), card(3)),
        SingleNonceRecoveryMath.createRotationPlan(card(2), card(3)),
      ]) {
        expect(restarted.rotationId, first.rotationId);
        expect(restarted.unblockKey, first.unblockKey);
        for (var index = 1; index <= 3; index++) {
          expect(
            restarted.packages[index]!.cardShareLe,
            first.packages[index]!.cardShareLe,
          );
          expect(
            restarted.packages[index]!.recoveryShareLe,
            first.packages[index]!.recoveryShareLe,
          );
          expect(
            restarted.packages[index]!.secp256k1CardShareD1Be,
            first.packages[index]!.secp256k1CardShareD1Be,
          );
          expect(restarted.appSharesLeHex[index], first.appSharesLeHex[index]);
          expect(
            restarted.secp256k1AppShares[index],
            first.secp256k1AppShares[index],
          );
        }
      }
    },
  );

  for (var missing = 1; missing <= 3; missing++) {
    test(
      'recovery and lost-card replacement $missing produce matching full-range shares',
      () async {
        final remaining = [1, 2, 3]..remove(missing);
        final plan = SingleNonceRecoveryMath.createRotationPlan(
          card(remaining[0]),
          card(remaining[1]),
        );
        expect(plan.publicKey, edPublicKey);
        expect(plan.secp256k1PublicKey, secpPublicKey);
        expect(plan.oldVersion, 3);
        expect(plan.newVersion, 4);
        final cardValues = <BigInt>{};
        // The missing card uses importWalletPackage; surviving cards use
        // stageRotation. Both paths consume these same per-card packages.
        for (var index = 1; index <= 3; index++) {
          final package = plan.packages[index]!;
          final cardShare = SingleNonceCreationMath.fromLittleEndian(
            package.cardShareLe,
          );
          final appShare = SingleNonceCreationMath.fromLittleEndian(
            hexToBytes(plan.appSharesLeHex[index]!),
          );
          expect(cardShare > BigInt.from(20), isTrue);
          expect(cardShare < order, isTrue);
          expect(appShare >= BigInt.zero && appShare < order, isTrue);
          expect((cardShare + appShare) % order, edScalar);
          cardValues.add(cardShare);
          expect(package.cardIndex, index);
          expect(package.expectedVersion, 3);
          expect(package.newVersion, 4);
          expect(package.publicKey, edPublicKey);

          final message = 'recovered-card-$index'.codeUnits;
          final cardNonce = BigInt.from(11);
          final appNonce = BigInt.from(17);
          final commitment = SingleNonceCreationMath.encodePoint(
            SingleNonceCreationMath.multiply(cardNonce + appNonce),
          );
          final challenge = SingleNonceEd25519Math.challengeScalar(
            commitment,
            edPublicKey,
            message,
          );
          final signature = SingleNonceEd25519Math.aggregateSignature(
            encodedCommitment: commitment,
            appResponse: (appNonce + challenge * appShare) % order,
            cardResponse: (cardNonce + challenge * cardShare) % order,
          );
          expect(
            await SingleNonceEd25519Math.verify(
              publicKey: edPublicKey,
              message: message,
              signature: signature,
            ),
            isTrue,
          );
          final secpApp = plan.secp256k1AppShares[index]!;
          final d1 = BigInt.parse(
            bytesToHex(package.secp256k1CardShareD1Be),
            radix: 16,
          );
          final d2 = BigInt.parse(secpApp['d2BeHex']!, radix: 16);
          final d3 = BigInt.parse(secpApp['d3BeHex']!, radix: 16);
          expect(
            (d1 * d2 + d3) % SingleNonceSecp256k1Math.order,
            BigInt.from(7),
          );
        }
        expect(cardValues, hasLength(3));
        // A replacement's new recovery share must work with either survivor
        // on the next recovery, preserving both public keys.
        RecoveryShare updated(int index) => RecoveryShare(
          cardIndex: index,
          keyVersion: plan.newVersion,
          ed25519PublicKey: plan.publicKey,
          secp256k1PublicKey: plan.secp256k1PublicKey,
          share: plan.packages[index]!.recoveryShareLe,
        );
        for (final survivor in remaining) {
          final next = SingleNonceRecoveryMath.createRotationPlan(
            updated(missing),
            updated(survivor),
          );
          expect(next.publicKey, edPublicKey);
          expect(next.secp256k1PublicKey, secpPublicKey);
          expect(next.newVersion, 5);
        }
      },
    );
  }

  test('new derivation cannot resume a legacy small-share rotation', () {
    final plan = SingleNonceRecoveryMath.createRotationPlan(card(1), card(2));
    final legacyId = Hmac(sha512, root)
        .convert([...'qwold-recovery-v2/rotation-id'.codeUnits, 0, 3])
        .bytes
        .sublist(0, 4);
    expect(plan.rotationId, isNot(legacyId));
    for (final state in [
      SingleNonceRotationState.staged,
      SingleNonceRotationState.committed,
      SingleNonceRotationState.none,
    ]) {
      expect(
        RotationResumePolicy.decide(
          status: RotationStatus(
            cardIndex: 2,
            publicKey: plan.publicKey,
            activeVersion: state == SingleNonceRotationState.staged ? 3 : 4,
            inactiveVersion: 4,
            rotationState: state,
            rotationId: legacyId,
          ),
          expectedCardIndex: 2,
          expectedPublicKey: plan.publicKey,
          oldVersion: 3,
          newVersion: 4,
          rotationId: plan.rotationId,
        ),
        RotationResumeAction.rejectOtherRotation,
      );
    }
  });
}
