import 'package:qwold/features/onboarding/domain/recovery_update_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('completed authorization retry recognizes the already rotated card', () {
    expect(
      RecoveryUpdatePolicy.isCompletedAuthorizationRetry(
        cardIndex: 2,
        keyVersion: 8,
        publicKeyHex: 'wallet-a',
        expectedCardIndex: 2,
        expectedVersion: 8,
        expectedPublicKeyHex: 'wallet-a',
      ),
      isTrue,
    );
    expect(
      RecoveryUpdatePolicy.isCompletedAuthorizationRetry(
        cardIndex: 2,
        keyVersion: 7,
        publicKeyHex: 'wallet-a',
        expectedCardIndex: 2,
        expectedVersion: 8,
        expectedPublicKeyHex: 'wallet-a',
      ),
      isFalse,
    );
    expect(
      RecoveryUpdatePolicy.isCompletedAuthorizationRetry(
        cardIndex: 2,
        keyVersion: 8,
        publicKeyHex: 'wallet-b',
        expectedCardIndex: 2,
        expectedVersion: 8,
        expectedPublicKeyHex: 'wallet-a',
      ),
      isFalse,
    );
  });

  test('app recovery accepts all unfinished cards in any order', () {
    final completed = <int>{};

    for (final cardIndex in const [3, 1, 2]) {
      expect(
        RecoveryUpdatePolicy.canUpdate(
          cardIndex: cardIndex,
          firstReadCardIndex: 1,
          secondReadCardIndex: 2,
          completedCardIndices: completed,
          replacesLostCard: false,
          isFirstRotation: cardIndex == 3,
        ),
        isTrue,
      );
      completed.add(cardIndex);
    }
  });

  test('already updated card cannot advance the recovery flow twice', () {
    expect(
      RecoveryUpdatePolicy.canUpdate(
        cardIndex: 3,
        firstReadCardIndex: 1,
        secondReadCardIndex: 2,
        completedCardIndices: const {3},
        replacesLostCard: false,
        isFirstRotation: false,
      ),
      isFalse,
    );
  });

  test('lost-card recovery only updates the two authorization cards', () {
    expect(
      RecoveryUpdatePolicy.canUpdate(
        cardIndex: 3,
        firstReadCardIndex: 1,
        secondReadCardIndex: 2,
        completedCardIndices: const {},
        replacesLostCard: true,
        isFirstRotation: true,
      ),
      isFalse,
    );
    expect(
      RecoveryUpdatePolicy.canUpdate(
        cardIndex: 2,
        firstReadCardIndex: 1,
        secondReadCardIndex: 2,
        completedCardIndices: const {},
        replacesLostCard: true,
        isFirstRotation: true,
      ),
      isTrue,
    );
  });

  test('only the unread card needs delegated authorization', () {
    expect(
      RecoveryUpdatePolicy.requiresUnreadCardAuthorization(
        cardIndex: 3,
        firstReadCardIndex: 1,
        secondReadCardIndex: 2,
      ),
      isTrue,
    );
    expect(
      RecoveryUpdatePolicy.requiresUnreadCardAuthorization(
        cardIndex: 1,
        firstReadCardIndex: 1,
        secondReadCardIndex: 2,
      ),
      isFalse,
    );
  });
}
