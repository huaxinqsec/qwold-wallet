import 'package:qwold/features/onboarding/domain/wallet_setup_flow.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WalletPinPolicy', () {
    test('accepts 6 to 16 printable ASCII characters', () {
      expect(WalletPinPolicy.isValid('123456'), isTrue);
      expect(WalletPinPolicy.isValid('12345678'), isTrue);
      expect(WalletPinPolicy.isValid('12345'), isFalse);
      expect(WalletPinPolicy.isValid('123456789'), isTrue);
      expect(WalletPinPolicy.isValid('12345a'), isTrue);
      expect(WalletPinPolicy.isValid('12345678901234567'), isFalse);
      expect(WalletPinPolicy.isValid('１２３４５６'), isFalse);
    });
  });

  group('wallet creation flow', () {
    test('NFC cancellation keeps the current step without an issue', () {
      final flow = WalletSetupController(WalletSetupKind.creation);
      flow.confirmPin('123456', '123456');
      flow.beginCardOperation();

      flow.cardCancelled();

      expect(flow.state.step, WalletSetupStep.cardOne);
      expect(flow.state.busy, isFalse);
      expect(flow.state.issue, isNull);
    });

    test('requires matching PIN and three distinct cards', () {
      final flow = WalletSetupController(WalletSetupKind.creation);
      expect(() => flow.confirmPin('123456', '654321'), throwsFormatException);
      flow.confirmPin('123456', '123456');
      expect(flow.state.step, WalletSetupStep.cardOne);
      flow.beginCardOperation();
      flow.cardSucceeded('card-1');
      flow.beginCardOperation();
      flow.cardSucceeded('card-1');
      expect(flow.state.issue, WalletSetupIssue.duplicateCard);
      expect(flow.state.step, WalletSetupStep.cardTwo);
      flow.beginCardOperation();
      flow.cardSucceeded('card-2');
      flow.beginCardOperation();
      flow.cardSucceeded('card-3');
      expect(flow.state.isComplete, isTrue);
    });

    test('checkpoint restore rejects a skipped card', () {
      final flow = WalletSetupController(WalletSetupKind.creation);
      expect(
        () => flow.restore(step: WalletSetupStep.cardThree, cardIds: {'one'}),
        throwsArgumentError,
      );
    });
  });

  test('recovery reads two cards then rotates all three', () {
    final flow = WalletSetupController(WalletSetupKind.recovery);
    expect(flow.state.step, WalletSetupStep.authorizeCardOne);
    flow.beginCardOperation();
    flow.cardSucceeded('card-1');
    expect(flow.state.step, WalletSetupStep.setRecoveryPin);
    expect(() => flow.confirmRecoveryPin('12345'), throwsFormatException);
    flow.confirmRecoveryPin('123456');
    flow.beginCardOperation();
    flow.cardSucceeded('card-2');
    expect(flow.state.step, WalletSetupStep.rotateCardOne);
    for (final cardId in ['card-1', 'card-3']) {
      flow.beginCardOperation();
      flow.cardSucceeded(cardId);
    }
    expect(flow.state.isComplete, isTrue);
    expect(flow.state.completedCardIds, {'card-1', 'card-2', 'card-3'});
  });

  test('recovery can finish with two updated cards', () {
    final flow = WalletSetupController(WalletSetupKind.recovery);
    flow.beginCardOperation();
    flow.cardSucceeded('card-1');
    flow.confirmRecoveryPin('123456');
    flow.beginCardOperation();
    flow.cardSucceeded('card-2');
    flow.beginCardOperation();
    flow.cardSucceeded('card-1');

    expect(flow.state.step, WalletSetupStep.rotateCardTwo);
    flow.skipThirdCard();

    expect(flow.state.isComplete, isTrue);
    expect(flow.state.completedCardIds, {'card-1', 'card-2'});
  });

  test('lost card recovery reads twice and writes twice', () {
    final flow = WalletSetupController(WalletSetupKind.lostCardRecovery);
    expect(flow.state.step, WalletSetupStep.authorizeCardOne);
    flow.beginCardOperation();
    flow.cardSucceeded('card-1');
    expect(flow.state.step, WalletSetupStep.setRecoveryPin);
    flow.confirmRecoveryPin('123456');
    flow.beginCardOperation();
    flow.cardSucceeded('card-2');
    for (final cardId in ['card-1', 'blank-card']) {
      flow.beginCardOperation();
      flow.cardSucceeded(cardId);
    }
    expect(flow.state.isComplete, isTrue);
  });
}
