import 'dart:typed_data';

import 'apdu.dart';

abstract final class SingleNonceInstruction {
  static const getCapabilities = 0x10;
  static const selfTest = 0x11;
  static const getPinStatus = 0x20;
  static const setPin = 0x21;
  static const verifyPin = 0x22;
  static const changePin = 0x23;
  static const getUnblockChallenge = 0x24;
  static const authorizeUnblock = 0x25;
  static const unblockPin = 0x26;
  static const syncUnblockKey = 0x27;
  static const beginSign = 0x30;
  static const finishSign = 0x31;
  static const abortSign = 0x32;
  static const getStatus = 0x40;
  static const wipe = 0x50;
  static const initWallet = 0x60;
  static const getPendingInit = 0x61;
  static const acknowledgeInit = 0x62;
  static const getPublicKey = 0x63;
  static const importWalletShare = 0x64;
  static const getWalletInfo = 0x65;
  static const importWalletPackage = 0x66;
  static const getRecoveryShare = 0x67;
  static const getRotationStatus = 0x68;
  static const stageRotation = 0x69;
  static const commitRotation = 0x6a;
  static const finalizeRotation = 0x6b;
  static const abortRotation = 0x6c;
  static const initMath = 0x70;
  static const secpInit = 0x71;
  static const secpGetPending = 0x72;
  static const secpAcknowledgeInit = 0x73;
  static const secpImport = 0x74;
  static const secpGetInfo = 0x75;
  static const secpBeginSign = 0x76;
  static const secpFinishSign = 0x77;
  static const secpAbortSign = 0x78;
  static const secpRotateShare = 0x79;
  static const getCreationStatus = 0x7a;
  static const finalizeCreation = 0x7b;
  static const beginRecoveryAuth = 0x28;
  static const confirmRecoveryAuth = 0x29;
  static const endRecoveryAuth = 0x2a;
  static const resetPinAfterRecovery = 0x2b;
  static const prepareRecoveryV2 = 0x2c;
  static const completeRecoveryV2 = 0x2d;
  static const authorizeRecoveryGrant = 0x2e;
}

abstract final class SingleNonceCapabilityFlag {
  static const shareImport = 0x08;
  static const recoveryAuth = 0x20;
  static const sssRecovery = 0x40;
  static const insecureSmallShare = 0x80;
}

abstract final class SingleNonceRotationState {
  static const none = 0;
  static const staged = 1;
  static const committed = 2;
}

abstract final class SingleNonceWalletState {
  static const empty = 0;
  static const exportPending = 1;
  static const ready = 2;
  static const consuming = 3;
  static const consumed = 4;
}

class InitWalletResult {
  InitWalletResult({
    required List<int> initSession,
    required this.cardIndex,
    required this.keyVersion,
    required List<int> appShareLe,
    required List<int> publicKey,
    required List<int> recoveryShare2Le,
    required List<int> recoveryShare3Le,
    List<int> recoveryAuthKey = const <int>[],
  }) : initSession = Uint8List.fromList(initSession),
       appShareLe = Uint8List.fromList(appShareLe),
       publicKey = Uint8List.fromList(publicKey),
       recoveryShare2Le = Uint8List.fromList(recoveryShare2Le),
       recoveryShare3Le = Uint8List.fromList(recoveryShare3Le),
       recoveryAuthKey = Uint8List.fromList(recoveryAuthKey);

  final Uint8List initSession;
  final int cardIndex;
  final int keyVersion;
  final Uint8List appShareLe;
  final Uint8List publicKey;
  final Uint8List recoveryShare2Le;
  final Uint8List recoveryShare3Le;
  final Uint8List recoveryAuthKey;
}

class Ed25519ProvisioningResult {
  Ed25519ProvisioningResult({
    required List<int> initSession,
    required this.cardIndex,
    required this.keyVersion,
    required List<int> cardShareLe,
    required List<int> appShareLe,
    required List<int> publicKey,
    required List<int> recoveryShareLe,
  }) : initSession = Uint8List.fromList(initSession),
       cardShareLe = Uint8List.fromList(cardShareLe),
       appShareLe = Uint8List.fromList(appShareLe),
       publicKey = Uint8List.fromList(publicKey),
       recoveryShareLe = Uint8List.fromList(recoveryShareLe);

  final Uint8List initSession;
  final int cardIndex;
  final int keyVersion;
  final Uint8List cardShareLe;
  final Uint8List appShareLe;
  final Uint8List publicKey;
  final Uint8List recoveryShareLe;
}

class Secp256k1ProvisioningResult {
  Secp256k1ProvisioningResult({
    required List<int> initSession,
    required this.cardIndex,
    required this.keyVersion,
    required List<int> publicKey,
    required List<int> cardShareD1Be,
    required List<int> appShareD2Be,
    required List<int> appShareD3Be,
  }) : initSession = Uint8List.fromList(initSession),
       publicKey = Uint8List.fromList(publicKey),
       cardShareD1Be = Uint8List.fromList(cardShareD1Be),
       appShareD2Be = Uint8List.fromList(appShareD2Be),
       appShareD3Be = Uint8List.fromList(appShareD3Be);

  final Uint8List initSession;
  final int cardIndex;
  final int keyVersion;
  final Uint8List publicKey;
  final Uint8List cardShareD1Be;
  final Uint8List appShareD2Be;
  final Uint8List appShareD3Be;
}

class Secp256k1WalletInfo {
  Secp256k1WalletInfo({
    required this.cardIndex,
    required this.keyVersion,
    required List<int> publicKey,
    required this.state,
  }) : publicKey = Uint8List.fromList(publicKey);

  final int cardIndex;
  final int keyVersion;
  final Uint8List publicKey;
  final int state;
}

class CardCapabilities {
  const CardCapabilities({
    required this.version,
    required this.scalarLength,
    required this.pointLength,
    required this.flags,
    required this.mvpStage,
    required this.smallRangeMin,
    required this.smallRangeMax,
    required this.secureChannelSuite,
  });

  final int version;
  final int scalarLength;
  final int pointLength;
  final int flags;
  final int mvpStage;
  final int smallRangeMin;
  final int smallRangeMax;
  final int secureChannelSuite;

  bool get hasShareImport => flags & SingleNonceCapabilityFlag.shareImport != 0;
  bool get hasRecoveryAuth =>
      flags & SingleNonceCapabilityFlag.recoveryAuth != 0;
  bool get hasSssRecovery => flags & SingleNonceCapabilityFlag.sssRecovery != 0;
  bool get hasInsecureSmallShare =>
      flags & SingleNonceCapabilityFlag.insecureSmallShare != 0;
}

class CardStatus {
  const CardStatus({
    required this.version,
    required this.mathInitialized,
    required this.walletState,
    required this.initSession,
    required this.signSession,
    required this.beginCounter,
    required this.burnCounter,
    required this.mvpStage,
    required this.smallRangeMin,
    required this.smallRangeMax,
    required this.cardIndex,
    required this.activeVersion,
    required this.rotationState,
    required this.stagedVersion,
    required this.activeSlot,
  });

  final int version;
  final bool mathInitialized;
  final int walletState;
  final int initSession;
  final int signSession;
  final int beginCounter;
  final int burnCounter;
  final int mvpStage;
  final int smallRangeMin;
  final int smallRangeMax;
  final int cardIndex;
  final int activeVersion;
  final int rotationState;
  final int stagedVersion;
  final int activeSlot;
}

class WalletInfo {
  WalletInfo({
    required this.cardIndex,
    required this.keyVersion,
    required List<int> publicKey,
  }) : publicKey = Uint8List.fromList(publicKey);

  final int cardIndex;
  final int keyVersion;
  final Uint8List publicKey;
}

class CreationCardStatus {
  const CreationCardStatus({
    required this.card,
    required this.wallet,
    required this.secp256k1,
    required this.pin,
  });

  final CardStatus card;
  final WalletInfo wallet;
  final Secp256k1WalletInfo secp256k1;
  final PinStatus pin;
}

class BeginSignResult {
  BeginSignResult({
    required List<int> signSession,
    required this.cardIndex,
    required this.keyVersion,
    required List<int> publicKey,
    required List<int> rCard,
  }) : signSession = Uint8List.fromList(signSession),
       publicKey = Uint8List.fromList(publicKey),
       rCard = Uint8List.fromList(rCard);

  final Uint8List signSession;
  final int cardIndex;
  final int keyVersion;
  final Uint8List publicKey;
  final Uint8List rCard;
}

class Secp256k1BeginSignResult {
  Secp256k1BeginSignResult({
    required List<int> signSession,
    required this.cardIndex,
    required this.keyVersion,
    required List<int> publicKey,
    required List<int> q1,
    required List<int> blindedNonce,
  }) : signSession = Uint8List.fromList(signSession),
       publicKey = Uint8List.fromList(publicKey),
       q1 = Uint8List.fromList(q1),
       blindedNonce = Uint8List.fromList(blindedNonce);

  final Uint8List signSession;
  final int cardIndex;
  final int keyVersion;
  final Uint8List publicKey;
  final Uint8List q1;
  final Uint8List blindedNonce;
}

class PinStatus {
  const PinStatus({
    required this.initialized,
    required this.validated,
    required this.retriesRemaining,
    required this.blocked,
    required this.version,
  });

  final bool initialized;
  final bool validated;
  final int retriesRemaining;
  final bool blocked;
  final int version;
}

class UnblockChallenge {
  UnblockChallenge({
    required this.counter,
    required this.targetCardIndex,
    required List<int> walletPublicKey,
    required List<int> challenge,
  }) : walletPublicKey = Uint8List.fromList(walletPublicKey),
       challenge = Uint8List.fromList(challenge);

  final int counter;
  final int targetCardIndex;
  final Uint8List walletPublicKey;
  final Uint8List challenge;

  Uint8List encode() => Uint8List.fromList([
    ...encodeBeUint16(counter),
    targetCardIndex,
    ...walletPublicKey,
    ...challenge,
  ]);
}

class RecoveryShare {
  RecoveryShare({
    required this.cardIndex,
    required this.keyVersion,
    required List<int> ed25519PublicKey,
    required List<int> secp256k1PublicKey,
    required List<int> share,
    List<int> recoveryAuthKey = const <int>[],
  }) : ed25519PublicKey = Uint8List.fromList(ed25519PublicKey),
       secp256k1PublicKey = Uint8List.fromList(secp256k1PublicKey),
       share = Uint8List.fromList(share),
       recoveryAuthKey = Uint8List.fromList(recoveryAuthKey);

  final int cardIndex;
  final int keyVersion;
  final Uint8List ed25519PublicKey;
  final Uint8List secp256k1PublicKey;
  final Uint8List share;
  final Uint8List recoveryAuthKey;
}

class RecoveryAuthChallenge {
  RecoveryAuthChallenge({
    required this.cardIndex,
    required this.keyVersion,
    required List<int> cardNonce,
    required List<int> proof,
  }) : cardNonce = Uint8List.fromList(cardNonce),
       proof = Uint8List.fromList(proof);

  final int cardIndex;
  final int keyVersion;
  final Uint8List cardNonce;
  final Uint8List proof;
}

class RecoveryV2Ticket {
  RecoveryV2Ticket({
    required this.cardIndex,
    required this.keyVersion,
    required List<int> cardNonce,
    required List<int> proof,
    required List<int> encryptedShare,
    required List<int> authenticationTag,
  }) : cardNonce = Uint8List.fromList(cardNonce),
       proof = Uint8List.fromList(proof),
       encryptedShare = Uint8List.fromList(encryptedShare),
       authenticationTag = Uint8List.fromList(authenticationTag);

  final int cardIndex;
  final int keyVersion;
  final Uint8List cardNonce;
  final Uint8List proof;
  final Uint8List encryptedShare;
  final Uint8List authenticationTag;
}

class RecoveryV2Authorization {
  RecoveryV2Authorization({
    required this.cardIndex,
    required this.keyVersion,
    required List<int> cardNonce,
    required List<int> ed25519PublicKey,
    required List<int> secp256k1PublicKey,
    required List<int> recoveryShare,
    required List<int> sessionKey,
    required List<int> grant,
    required List<int> recoveryAuthKey,
  }) : cardNonce = Uint8List.fromList(cardNonce),
       ed25519PublicKey = Uint8List.fromList(ed25519PublicKey),
       secp256k1PublicKey = Uint8List.fromList(secp256k1PublicKey),
       recoveryShare = Uint8List.fromList(recoveryShare),
       sessionKey = Uint8List.fromList(sessionKey),
       grant = Uint8List.fromList(grant),
       recoveryAuthKey = Uint8List.fromList(recoveryAuthKey);

  final int cardIndex;
  final int keyVersion;
  final Uint8List cardNonce;
  final Uint8List ed25519PublicKey;
  final Uint8List secp256k1PublicKey;
  final Uint8List recoveryShare;
  final Uint8List sessionKey;
  final Uint8List grant;
  final Uint8List recoveryAuthKey;
}

class RotationStatus {
  RotationStatus({
    required this.cardIndex,
    required List<int> publicKey,
    required this.activeVersion,
    required this.inactiveVersion,
    required this.rotationState,
    required List<int> rotationId,
  }) : publicKey = Uint8List.fromList(publicKey),
       rotationId = Uint8List.fromList(rotationId);

  final int cardIndex;
  final Uint8List publicKey;
  final int activeVersion;
  final int inactiveVersion;
  final int rotationState;
  final Uint8List rotationId;
}

class RotationPackage {
  RotationPackage({
    required this.cardIndex,
    required this.expectedVersion,
    required this.newVersion,
    required List<int> rotationId,
    required List<int> cardShareLe,
    required List<int> recoveryShareLe,
    required List<int> publicKey,
    required List<int> secp256k1PublicKey,
    required List<int> secp256k1CardShareD1Be,
  }) : rotationId = Uint8List.fromList(rotationId),
       cardShareLe = Uint8List.fromList(cardShareLe),
       recoveryShareLe = Uint8List.fromList(recoveryShareLe),
       publicKey = Uint8List.fromList(publicKey),
       secp256k1PublicKey = Uint8List.fromList(secp256k1PublicKey),
       secp256k1CardShareD1Be = Uint8List.fromList(secp256k1CardShareD1Be);

  final int cardIndex;
  final int expectedVersion;
  final int newVersion;
  final Uint8List rotationId;
  final Uint8List cardShareLe;
  final Uint8List recoveryShareLe;
  final Uint8List publicKey;
  final Uint8List secp256k1PublicKey;
  final Uint8List secp256k1CardShareD1Be;
}

enum RotationResumeAction {
  stageCommitFinalize,
  commitFinalize,
  finalize,
  verifyOnly,
  rejectWrongWallet,
  rejectWrongCard,
  rejectOtherRotation,
  rejectUnexpectedState,
}
