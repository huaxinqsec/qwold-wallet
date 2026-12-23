import 'package:qwold/core/nfc/protocol/rotation_resume_policy.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const expectedKey = [1, 2, 3];
  const rotationId = [4, 5, 6, 7];

  RotationResumeAction decide({
    int cardIndex = 2,
    List<int> publicKey = expectedKey,
    int activeVersion = 8,
    int inactiveVersion = 9,
    int state = SingleNonceRotationState.none,
    List<int> actualRotationId = rotationId,
  }) {
    return RotationResumePolicy.decide(
      status: RotationStatus(
        cardIndex: cardIndex,
        publicKey: publicKey,
        activeVersion: activeVersion,
        inactiveVersion: inactiveVersion,
        rotationState: state,
        rotationId: actualRotationId,
      ),
      expectedCardIndex: 2,
      expectedPublicKey: expectedKey,
      oldVersion: 8,
      newVersion: 9,
      rotationId: rotationId,
    );
  }

  test('resumes each valid rotation checkpoint', () {
    expect(decide(), RotationResumeAction.stageCommitFinalize);
    expect(
      decide(state: SingleNonceRotationState.staged),
      RotationResumeAction.commitFinalize,
    );
    expect(
      decide(activeVersion: 9, state: SingleNonceRotationState.committed),
      RotationResumeAction.finalize,
    );
    expect(
      decide(activeVersion: 9, actualRotationId: const [0, 0, 0, 0]),
      RotationResumeAction.verifyOnly,
    );
  });

  test('rejects wrong wallet, card, and unrelated rotation', () {
    expect(
      decide(publicKey: const [9]),
      RotationResumeAction.rejectWrongWallet,
    );
    expect(decide(cardIndex: 3), RotationResumeAction.rejectWrongCard);
    expect(
      decide(
        state: SingleNonceRotationState.staged,
        actualRotationId: const [9, 9, 9, 9],
      ),
      RotationResumeAction.rejectOtherRotation,
    );
  });
}
