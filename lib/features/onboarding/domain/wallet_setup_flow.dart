enum WalletSetupKind { creation, recovery, lostCardRecovery }

enum WalletSetupStep {
  enterPin,
  authorizeCardOne,
  authorizeCardTwo,
  readCardOne,
  readCardTwo,
  setRecoveryPin,
  cardOne,
  cardTwo,
  cardThree,
  rotateCardOne,
  rotateCardTwo,
  rotateCardThree,
  complete,
}

enum WalletSetupIssue {
  nfcUnavailable,
  nfcDisabled,
  cancelled,
  timeout,
  nfcCommunicationInterrupted,
  duplicateCard,
  cardNotPending,
  wrongWallet,
  unsupportedVersion,
  abnormalCard,
  blankRecoveryCard,
  blankReplacementRequired,
  pinIncorrect,
  pinBlocked,
  operationFailed,
}

class WalletSetupState {
  const WalletSetupState({
    required this.kind,
    required this.step,
    this.completedCardIds = const {},
    this.completedCardIndices = const {},
    this.busy = false,
    this.issue,
  });

  factory WalletSetupState.initial(WalletSetupKind kind) => WalletSetupState(
    kind: kind,
    step: kind == WalletSetupKind.creation
        ? WalletSetupStep.enterPin
        : WalletSetupStep.authorizeCardOne,
  );

  final WalletSetupKind kind;
  final WalletSetupStep step;
  final Set<String> completedCardIds;
  final Set<int> completedCardIndices;
  final bool busy;
  final WalletSetupIssue? issue;

  int get currentCardNumber => switch (step) {
    WalletSetupStep.authorizeCardOne || WalletSetupStep.readCardOne => 1,
    WalletSetupStep.authorizeCardTwo || WalletSetupStep.readCardTwo => 2,
    WalletSetupStep.cardOne || WalletSetupStep.rotateCardOne => 1,
    WalletSetupStep.cardTwo || WalletSetupStep.rotateCardTwo => 2,
    WalletSetupStep.cardThree || WalletSetupStep.rotateCardThree => 3,
    _ => 0,
  };

  bool get isComplete => step == WalletSetupStep.complete;

  WalletSetupState copyWith({
    WalletSetupStep? step,
    Set<String>? completedCardIds,
    Set<int>? completedCardIndices,
    bool? busy,
    WalletSetupIssue? issue,
    bool clearIssue = false,
  }) => WalletSetupState(
    kind: kind,
    step: step ?? this.step,
    completedCardIds: completedCardIds ?? this.completedCardIds,
    completedCardIndices: completedCardIndices ?? this.completedCardIndices,
    busy: busy ?? this.busy,
    issue: clearIssue ? null : issue ?? this.issue,
  );
}

abstract final class WalletPinPolicy {
  static bool isValid(String value) =>
      value.length >= 6 &&
      value.length <= 16 &&
      value.codeUnits.every((unit) => unit >= 0x21 && unit <= 0x7e);
}

class WalletSetupController {
  WalletSetupController(this._kind) : _state = WalletSetupState.initial(_kind);

  final WalletSetupKind _kind;
  WalletSetupState _state;

  WalletSetupState get state => _state;

  void confirmPin(String pin, String confirmation) {
    if (_state.step != WalletSetupStep.enterPin) {
      throw StateError(
        'Password can only be entered at the start of wallet setup.',
      );
    }
    if (!WalletPinPolicy.isValid(pin)) {
      throw const FormatException(
        'Password must contain 6 to 16 printable characters.',
      );
    }
    if (pin != confirmation) {
      throw const FormatException('Password confirmation does not match.');
    }
    _state = _state.copyWith(step: WalletSetupStep.cardOne);
  }

  void confirmRecoveryPin(String pin) {
    if (_kind == WalletSetupKind.creation ||
        _state.step != WalletSetupStep.setRecoveryPin) {
      throw StateError('Recovery password must be set after reading card one.');
    }
    if (!WalletPinPolicy.isValid(pin)) {
      throw const FormatException(
        'Password must contain 6 to 16 printable characters.',
      );
    }
    _state = _state.copyWith(step: WalletSetupStep.authorizeCardTwo);
  }

  void beginCardOperation() {
    if (_state.currentCardNumber == 0 || _state.isComplete) {
      throw StateError('The current step does not accept a card.');
    }
    _state = _state.copyWith(busy: true, clearIssue: true);
  }

  void cardSucceeded(String cardId, {int? cardIndex}) {
    if (!_state.busy) {
      throw StateError('No card operation is active.');
    }
    final rejectsDuplicate =
        _kind == WalletSetupKind.creation ||
        _state.step == WalletSetupStep.cardOne ||
        _state.step == WalletSetupStep.cardTwo;
    if (rejectsDuplicate && _state.completedCardIds.contains(cardId)) {
      _state = _state.copyWith(
        busy: false,
        issue: WalletSetupIssue.duplicateCard,
      );
      return;
    }
    final completed = {..._state.completedCardIds, cardId};
    _state = _state.copyWith(
      step: _nextStep(_state.step),
      completedCardIds: completed,
      completedCardIndices: cardIndex == null
          ? _state.completedCardIndices
          : {..._state.completedCardIndices, cardIndex},
      busy: false,
      clearIssue: true,
    );
  }

  void cardFailed(WalletSetupIssue issue) {
    if (!_state.busy) {
      throw StateError('No card operation is active.');
    }
    _state = _state.copyWith(busy: false, issue: issue);
  }

  void cardCancelled() {
    if (!_state.busy) {
      throw StateError('No card operation is active.');
    }
    _state = _state.copyWith(busy: false, clearIssue: true);
  }

  void skipThirdCard() {
    if (_kind != WalletSetupKind.recovery ||
        (_state.step != WalletSetupStep.rotateCardTwo &&
            _state.step != WalletSetupStep.rotateCardThree) ||
        _state.busy) {
      throw StateError(
        'The third card can only be skipped during app recovery.',
      );
    }
    _state = _state.copyWith(step: WalletSetupStep.complete, clearIssue: true);
  }

  void restore({required WalletSetupStep step, required Set<String> cardIds}) {
    if (step == WalletSetupStep.enterPin) {
      throw ArgumentError.value(step, 'step', 'Cannot restore this step.');
    }
    final expectedCompleted = switch ((_kind, step)) {
      (_, WalletSetupStep.cardOne) => 0,
      (_, WalletSetupStep.cardTwo) => 1,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.authorizeCardOne,
      ) =>
        0,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.authorizeCardTwo,
      ) =>
        1,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.readCardOne,
      ) =>
        2,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.readCardTwo,
      ) =>
        2,
      (WalletSetupKind.creation, WalletSetupStep.cardThree) => 2,
      (WalletSetupKind.creation, WalletSetupStep.complete) => 3,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.rotateCardOne,
      ) =>
        2,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.rotateCardTwo,
      ) =>
        2,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.rotateCardThree,
      ) =>
        2,
      _ => throw ArgumentError.value(step, 'step'),
    };
    if (cardIds.length != expectedCompleted) {
      throw ArgumentError('Checkpoint card count does not match its step.');
    }
    _state = WalletSetupState(
      kind: _kind,
      step: step,
      completedCardIds: {...cardIds},
    );
  }

  WalletSetupStep _nextStep(WalletSetupStep current) {
    return switch ((_kind, current)) {
      (WalletSetupKind.creation, WalletSetupStep.cardOne) =>
        WalletSetupStep.cardTwo,
      (WalletSetupKind.creation, WalletSetupStep.cardTwo) =>
        WalletSetupStep.cardThree,
      (WalletSetupKind.creation, WalletSetupStep.cardThree) =>
        WalletSetupStep.complete,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.authorizeCardOne,
      ) =>
        WalletSetupStep.setRecoveryPin,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.authorizeCardTwo,
      ) =>
        WalletSetupStep.rotateCardOne,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.cardOne,
      ) =>
        WalletSetupStep.cardTwo,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.cardTwo,
      ) =>
        WalletSetupStep.rotateCardOne,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.rotateCardOne,
      ) =>
        WalletSetupStep.rotateCardTwo,
      (
        WalletSetupKind.recovery || WalletSetupKind.lostCardRecovery,
        WalletSetupStep.rotateCardTwo,
      ) =>
        WalletSetupStep.complete,
      _ => throw StateError('Unexpected wallet setup step: $current'),
    };
  }
}
