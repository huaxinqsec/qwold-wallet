abstract final class RecoveryUpdatePolicy {
  static bool isCompletedAuthorizationRetry({
    required int cardIndex,
    required int keyVersion,
    required String publicKeyHex,
    required int expectedCardIndex,
    required int expectedVersion,
    required String expectedPublicKeyHex,
  }) =>
      cardIndex == expectedCardIndex &&
      keyVersion == expectedVersion &&
      publicKeyHex == expectedPublicKeyHex;

  static bool canUpdate({
    required int cardIndex,
    required int firstReadCardIndex,
    required int secondReadCardIndex,
    required Set<int> completedCardIndices,
    required bool replacesLostCard,
    required bool isFirstRotation,
  }) {
    if (cardIndex < 1 ||
        cardIndex > 3 ||
        completedCardIndices.contains(cardIndex)) {
      return false;
    }
    if (replacesLostCard) {
      return cardIndex == firstReadCardIndex ||
          cardIndex == secondReadCardIndex;
    }
    return !isFirstRotation || cardIndex != firstReadCardIndex;
  }

  static bool requiresUnreadCardAuthorization({
    required int cardIndex,
    required int firstReadCardIndex,
    required int secondReadCardIndex,
  }) => cardIndex != firstReadCardIndex && cardIndex != secondReadCardIndex;
}
