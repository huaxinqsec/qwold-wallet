import 'dart:typed_data';

import 'package:qwold/core/crypto/single_nonce_creation_math.dart';
import 'package:qwold/core/crypto/single_nonce_root_key_derivation.dart';
import 'package:qwold/core/crypto/single_nonce_signing_math.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:crypto/crypto.dart';

class RecoveryRotationPlan {
  RecoveryRotationPlan({
    required this.oldVersion,
    required this.newVersion,
    required this.rotationId,
    required this.publicKey,
    required this.secp256k1PublicKey,
    required this.packages,
    required this.appSharesLeHex,
    required this.secp256k1AppShares,
    required this.unblockKey,
  });

  final int oldVersion;
  final int newVersion;
  final Uint8List rotationId;
  final Uint8List publicKey;
  final Uint8List secp256k1PublicKey;
  final Map<int, RotationPackage> packages;
  final Map<int, String> appSharesLeHex;
  final Map<int, Map<String, String>> secp256k1AppShares;
  final Uint8List unblockKey;
}

abstract final class SingleNonceRecoveryMath {
  static RecoveryRotationPlan createRotationPlan(
    RecoveryShare left,
    RecoveryShare right,
  ) {
    if (left.cardIndex == right.cardIndex ||
        left.keyVersion != right.keyVersion ||
        !_equal(left.ed25519PublicKey, right.ed25519PublicKey) ||
        !_equal(left.secp256k1PublicKey, right.secp256k1PublicKey)) {
      throw StateError('Recovery cards do not form a valid wallet pair.');
    }
    if (left.keyVersion < 1 || left.keyVersion >= 0x7fff) {
      throw StateError('Key version cannot be incremented.');
    }
    final root = SingleNonceRootKeyDerivation.recoverRoot(
      left.cardIndex,
      left.share,
      right.cardIndex,
      right.share,
    );
    final secpPrivate = _bigEndian(root);
    final secpOrder = SingleNonceSecp256k1Math.order;
    if (secpPrivate <= BigInt.zero ||
        secpPrivate >= secpOrder ||
        !_equal(
          SingleNonceSecp256k1Math.compressedPublicKey(secpPrivate),
          left.secp256k1PublicKey,
        )) {
      root.fillRange(0, root.length, 0);
      throw StateError('Recovered root does not match the wallet public key.');
    }
    final edSeed = SingleNonceRootKeyDerivation.deriveEd25519Seed(root);
    final digest = Uint8List.fromList(sha512.convert(edSeed).bytes);
    digest[0] &= 248;
    digest[31] &= 63;
    digest[31] |= 64;
    final edScalar =
        _littleEndian(digest.sublist(0, 32)) % SingleNonceCreationMath.order;
    // A different share algorithm must not resume a staged legacy package.
    final rotationId = _derive(
      root,
      left.keyVersion,
      'rotation-id-ed25519-full-range-v1',
      4,
    );
    final recoveryShares = SingleNonceRootKeyDerivation.createRecoveryShares(
      root,
      _derive(root, left.keyVersion, 'recovery-polynomial', 32),
    );
    final packages = <int, RotationPackage>{};
    final appShares = <int, String>{};
    final secpAppShares = <int, Map<String, String>>{};
    for (var cardIndex = 1; cardIndex <= 3; cardIndex++) {
      // Keep recovery deterministic for NFC retries, with the full nonzero
      // scalar range used by card-side wallet creation.
      final cardShare = _derivedScalar(
        root,
        left.keyVersion,
        'ed25519-card-$cardIndex',
        SingleNonceCreationMath.order,
      );
      final appShare = (edScalar - cardShare) % SingleNonceCreationMath.order;
      final d1 = _derivedScalar(
        root,
        left.keyVersion,
        'secp256k1-d1-$cardIndex',
        secpOrder,
      );
      final d2 = _derivedScalar(
        root,
        left.keyVersion,
        'secp256k1-d2-$cardIndex',
        secpOrder,
      );
      final d3 = (secpPrivate - d1 * d2) % secpOrder;
      packages[cardIndex] = RotationPackage(
        cardIndex: cardIndex,
        expectedVersion: left.keyVersion,
        newVersion: left.keyVersion + 1,
        rotationId: rotationId,
        cardShareLe: _littleEndian32(cardShare),
        recoveryShareLe: recoveryShares[cardIndex]!,
        publicKey: left.ed25519PublicKey,
        secp256k1PublicKey: left.secp256k1PublicKey,
        secp256k1CardShareD1Be: _bigEndian32(d1),
      );
      appShares[cardIndex] = bytesToHex(_littleEndian32(appShare));
      secpAppShares[cardIndex] = {
        'd2BeHex': bytesToHex(_bigEndian32(d2)),
        'd3BeHex': bytesToHex(_bigEndian32(d3)),
      };
    }
    final unblockKey = SingleNonceRootKeyDerivation.deriveUnblockKey(root);
    root.fillRange(0, root.length, 0);
    edSeed.fillRange(0, edSeed.length, 0);
    digest.fillRange(0, digest.length, 0);
    return RecoveryRotationPlan(
      oldVersion: left.keyVersion,
      newVersion: left.keyVersion + 1,
      rotationId: rotationId,
      publicKey: Uint8List.fromList(left.ed25519PublicKey),
      secp256k1PublicKey: Uint8List.fromList(left.secp256k1PublicKey),
      packages: packages,
      appSharesLeHex: appShares,
      secp256k1AppShares: secpAppShares,
      unblockKey: unblockKey,
    );
  }

  static Uint8List _derive(
    List<int> root,
    int version,
    String label,
    int length,
  ) => Uint8List.fromList(
    Hmac(sha512, root)
        .convert([
          ...'qwold-recovery-v2/'.codeUnits,
          ...label.codeUnits,
          version >> 8,
          version & 0xff,
        ])
        .bytes
        .sublist(0, length),
  );

  static BigInt _derivedScalar(
    List<int> root,
    int version,
    String label,
    BigInt order,
  ) =>
      (_bigEndian(_derive(root, version, label, 32)) % (order - BigInt.one)) +
      BigInt.one;

  static BigInt _bigEndian(List<int> bytes) => BigInt.parse(
    bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join(),
    radix: 16,
  );

  static BigInt _littleEndian(List<int> bytes) =>
      _bigEndian(bytes.reversed.toList());

  static Uint8List _littleEndian32(BigInt value) =>
      Uint8List.fromList(_bigEndian32(value).reversed.toList());

  static Uint8List _bigEndian32(BigInt value) {
    final output = Uint8List(32);
    var remaining = value;
    for (var index = output.length - 1; index >= 0; index--) {
      output[index] = (remaining & BigInt.from(0xff)).toInt();
      remaining >>= 8;
    }
    return output;
  }

  static bool _equal(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left[index] ^ right[index];
    }
    return difference == 0;
  }
}
