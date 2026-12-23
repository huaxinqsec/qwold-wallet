import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:flutter/foundation.dart';

abstract final class RotationResumePolicy {
  static RotationResumeAction decide({
    required RotationStatus status,
    required int expectedCardIndex,
    required List<int> expectedPublicKey,
    required int oldVersion,
    required int newVersion,
    required List<int> rotationId,
  }) {
    if (!listEquals(status.publicKey, expectedPublicKey)) {
      return RotationResumeAction.rejectWrongWallet;
    }
    if (status.cardIndex != expectedCardIndex) {
      return RotationResumeAction.rejectWrongCard;
    }
    final sameRotation = listEquals(status.rotationId, rotationId);
    final clearedRotation = status.rotationId.every((value) => value == 0);

    if (status.rotationState == SingleNonceRotationState.none &&
        status.activeVersion == newVersion &&
        (sameRotation || clearedRotation)) {
      return RotationResumeAction.verifyOnly;
    }
    if (status.rotationState == SingleNonceRotationState.none &&
        status.activeVersion == newVersion) {
      return RotationResumeAction.rejectOtherRotation;
    }
    if (status.rotationState == SingleNonceRotationState.committed &&
        status.activeVersion == newVersion &&
        sameRotation) {
      return RotationResumeAction.finalize;
    }
    if (status.rotationState == SingleNonceRotationState.staged &&
        status.activeVersion == oldVersion &&
        status.inactiveVersion == newVersion &&
        sameRotation) {
      return RotationResumeAction.commitFinalize;
    }
    if (status.rotationState == SingleNonceRotationState.none &&
        status.activeVersion == oldVersion) {
      return RotationResumeAction.stageCommitFinalize;
    }
    if (status.rotationState == SingleNonceRotationState.staged ||
        status.rotationState == SingleNonceRotationState.committed) {
      return RotationResumeAction.rejectOtherRotation;
    }
    return RotationResumeAction.rejectUnexpectedState;
  }
}
