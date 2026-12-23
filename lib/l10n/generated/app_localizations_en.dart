// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get nfcCommunicationInterrupted =>
      'NFC communication was interrupted. Hold the card firmly against the phone and try again.';

  @override
  String get nfcScanSheetTitle => 'Ready to Scan';

  @override
  String get nfcScanSheetCancel => 'Cancel';

  @override
  String recoveryPageScanHint(int current, String title, String description) {
    return 'Step $current/5\n$title\n$description';
  }

  @override
  String createPageScanHint(int current, String title, String description) {
    return 'Step $current/3\n$title\n$description';
  }

  @override
  String get appTitle => 'Qwold';

  @override
  String get createWallet => 'Create wallet';

  @override
  String get recoverWallet => 'Recover wallet';

  @override
  String get language => 'Language';

  @override
  String get english => 'English';

  @override
  String get simplifiedChinese => 'Simplified Chinese';

  @override
  String get traditionalChinese => 'Traditional Chinese';

  @override
  String get languagePageChooseTitle => 'Select language';

  @override
  String get languagePageChooseDesc =>
      'You can change this anytime in settings.';

  @override
  String get languageOptionEnglish => 'English';

  @override
  String get languageOptionSimplifiedChinese => 'Simplified Chinese';

  @override
  String get languageOptionTraditionalChinese => 'Traditional Chinese';

  @override
  String get languagePagePrivacyTitle => 'Secure & Private';

  @override
  String get languagePagePrivacyDesc =>
      'Your language preference is stored locally and never shared.';

  @override
  String get walletSettings => 'Wallet Settings';

  @override
  String get settingsPageSubtitle =>
      'Manage your wallet and application settings';

  @override
  String get settingsWalletSecurity => 'Wallet & Security';

  @override
  String get settingsChangeWalletPassword => 'Change Card Password';

  @override
  String get settingsUnblockCardPin => 'Unblock Card';

  @override
  String get settingsResetCard => 'Reset Wallet Card';

  @override
  String get settingsRecoverLostCard => 'Recover Lost Card';

  @override
  String get settingsSupport => 'Support';

  @override
  String get settingsFaq => 'FAQ';

  @override
  String get settingsTermsOfService => 'Terms of Service';

  @override
  String get settingsVersion => 'Version';

  @override
  String get startupFailed => 'Wallet data could not be loaded.';

  @override
  String get retry => 'Retry';

  @override
  String get privacyAndTerms => 'Privacy policy and terms';

  @override
  String get acceptAndContinue => 'Accept and continue';

  @override
  String get wallet => 'Wallet';

  @override
  String get walletDataReady => 'Wallet data is ready.';

  @override
  String get setCardPin => 'Set card password';

  @override
  String get pinSetupDescription =>
      'Enter a 6 to 16 character password. The same password will be written to all three wallet cards.';

  @override
  String get cardPin => 'Card password';

  @override
  String get confirmCardPin => 'Confirm card password';

  @override
  String get pinMismatch => 'The passwords do not match.';

  @override
  String get pinFormatError => 'Password must contain 6 to 16 characters.';

  @override
  String get pinStoredOnCardOnly =>
      'Your password is stored locally on your wallet cards.';

  @override
  String get continueLabel => 'Continue';

  @override
  String get walletSetupComplete => 'Wallet cards are ready';

  @override
  String get holdCardNearPhone =>
      'Hold the requested card against the phone until the operation finishes.';

  @override
  String get scanCard => 'Scan card';

  @override
  String get waitingForCard => 'Waiting for card';

  @override
  String scanWalletCard(int cardNumber) {
    return 'Scan wallet card $cardNumber';
  }

  @override
  String updateCard(int cardNumber) {
    return 'Update wallet card $cardNumber';
  }

  @override
  String get nfcUnavailable => 'This phone does not support NFC.';

  @override
  String get nfcDisabled => 'Turn on NFC and try again.';

  @override
  String get nfcCancelled => 'Card scanning was cancelled.';

  @override
  String get nfcTimeout => 'No card was found before the scan timed out.';

  @override
  String get duplicateCard =>
      'This card was already used in an earlier step. Please use a different card to continue.';

  @override
  String get wrongWalletCard =>
      'This card does not belong to the current wallet. Please use a card from this wallet and try again.';

  @override
  String get unsupportedCardVersion => 'This card version is not supported.';

  @override
  String get abnormalCard => 'The card is in an unexpected state.';

  @override
  String get pinIncorrect => 'The card password is incorrect.';

  @override
  String get pinBlocked => 'This card is locked. Unlock it before continuing.';

  @override
  String get cardWritingPending =>
      'Card writing is not enabled in this build yet. No card data was changed.';

  @override
  String get createWithThreeCards => 'Create Wallet with 3 Cards';

  @override
  String get createSecureWallet => 'Create your secure wallet';

  @override
  String get createSecureWalletDescription =>
      'Protect your wallet key with shares across 3 NFC cards.';

  @override
  String get pinSetupTitle => 'Set card password';

  @override
  String get pinSetupShortDescription => 'Enter a 6-16 character password.';

  @override
  String get recoveryPinShortDescription =>
      'Enter the password shared by the cards in this wallet before recovery.';

  @override
  String stepCounter(int current, int total) {
    return 'Step $current/$total';
  }

  @override
  String totalCardScans(int count) {
    return '$count card scans';
  }

  @override
  String scanStep(int cardNumber) {
    return 'Scan card $cardNumber';
  }

  @override
  String get initializeFirstCard => 'Initialize Card 1';

  @override
  String get initializeFirstCardDescription =>
      'Scan a blank card and keep it against the phone. This card becomes Card 1 and creates the wallet key.';

  @override
  String get prepareSecondCard => 'Prepare Card 2';

  @override
  String get prepareSecondCardDescription =>
      'Scan a different blank card and keep it against the phone. It will become Card 2 for this wallet.';

  @override
  String get prepareThirdCard => 'Prepare Card 3';

  @override
  String get prepareThirdCardDescription =>
      'Scan a third blank card and keep it against the phone. It will become Card 3 and complete the wallet set.';

  @override
  String readRecoveryCard(int cardNumber) {
    return 'Read recovery card $cardNumber';
  }

  @override
  String get readRecoveryCardDescription =>
      'Scan a different wallet card and keep it against the phone until reading finishes.';

  @override
  String rotateRecoveryCard(int cardNumber) {
    return 'Update wallet card $cardNumber';
  }

  @override
  String get rotateRecoveryCardDescription =>
      'Scan the requested card to write its refreshed recovery material.';

  @override
  String get blankCardNote =>
      'Use a blank card for this step. A card that already contains wallet data will be rejected.';

  @override
  String get creationOverview =>
      'This setup needs 3 NFC scans. Use three blank cards in order: Card 1 creates the wallet key, then Cards 2 and 3 receive the wallet shares.';

  @override
  String get recoveryOverview =>
      'Recovery needs 4 card taps: read the first card, read and update the second card in one tap, then update the other two cards.';

  @override
  String get keepCardStill =>
      'Keep the card still until the operation completes';

  @override
  String createStepCounter(int current) {
    return 'Step $current of 3';
  }

  @override
  String createScanStep(int current) {
    return 'Scan step $current/3';
  }

  @override
  String get savingWalletTitle => 'Saving wallet';

  @override
  String get savingWalletDescription =>
      'The three cards are ready. The app is saving the wallet locally.';

  @override
  String get creationDoneDescription =>
      'All three cards are set up. Store them separately.';

  @override
  String get creationDoneButton => 'Done';

  @override
  String get loadingLabel => 'Loading';

  @override
  String createOperationError(String message) {
    return 'Operation failed: $message';
  }

  @override
  String get createPageTitle => 'Create wallet';

  @override
  String get createPageSecureTitle => 'Create your secure wallet';

  @override
  String get createPageSecureDescription =>
      'Protect your wallet key with shares across 3 NFC cards.';

  @override
  String get createPagePinTitle => 'Set password';

  @override
  String get createPagePinDescription => 'One password for all three cards.';

  @override
  String get createPagePinStorage =>
      'Your password is stored only on your cards';

  @override
  String get createPageDoneTitle => 'Wallet cards ready';

  @override
  String get createPageStep1Title => 'Set up card 1';

  @override
  String get createPageStep1Description =>
      'Hold the first blank card against your phone until complete.';

  @override
  String get createPageStep2Title => 'Set up card 2';

  @override
  String get createPageStep2Description =>
      'Use a different blank card. Keep it in place until complete.';

  @override
  String get createPageStep3Title => 'Set up card 3';

  @override
  String get createPageStep3Description =>
      'Use the last blank card to complete your wallet.';

  @override
  String get createPageBlankNote =>
      'Use a blank card for this step. A card that already contains wallet data will be rejected.';

  @override
  String get createPageOverview =>
      'This setup needs 3 NFC scans. Use three blank cards in order: Card 1 creates the wallet key, then Cards 2 and 3 receive the wallet shares.';

  @override
  String get recoveryPageTitle => 'Restore Wallet';

  @override
  String recoveryPageStepCounter(int current) {
    return 'Step $current of 5';
  }

  @override
  String get recoveryPageDoneShort => 'Recovery complete';

  @override
  String get recoveryPagePinTitle => 'Set password';

  @override
  String get recoveryPagePinDescription =>
      'Set a new card password. No old password needed.';

  @override
  String get recoveryPageEnterPin => 'Enter password';

  @override
  String recoveryPageScanCardTitle(int cardNumber) {
    return 'Scan card $cardNumber';
  }

  @override
  String recoveryPageReadCardDescription(int cardNumber) {
    return 'Hold card $cardNumber against the back of your phone.';
  }

  @override
  String recoveryPageScanStep(int current) {
    return 'Scan step $current/5';
  }

  @override
  String get recoveryPageCurrentCard => 'Current card';

  @override
  String get recoveryPageAvailableCard => 'Available card';

  @override
  String get recoveryPageNewCard => 'New card';

  @override
  String get recoveryPageUpdateRemainingTitle => 'Update card';

  @override
  String get recoveryPageUpdateRemainingDescription =>
      'Tap any card that has not been updated.';

  @override
  String get recoveryPageUpdateFirstTitle => 'Update First Card';

  @override
  String get recoveryPageUpdateFirstDescription =>
      'Scan the first card again to write and activate its new share.';

  @override
  String get recoveryPageUpdateSecondTitle => 'Update Second Card';

  @override
  String get recoveryPageUpdateSecondDescription =>
      'Scan the second card again to write and activate its new share.';

  @override
  String get recoveryPageUpdateThirdTitle => 'Update last card';

  @override
  String get recoveryPageUpdateThirdDescription =>
      'Tap the last card that has not been updated.';

  @override
  String get recoveryPageImportReplacementTitle => 'Add new card';

  @override
  String get recoveryPageImportReplacementDescription =>
      'Tap a blank replacement card to finish recovery.';

  @override
  String get recoveryPageSecondTouchNote =>
      'Keep the card in place until the update finishes.';

  @override
  String get recoveryPageDone => 'Your wallet is ready to use.';

  @override
  String get recoveryPageOverview =>
      'Recovery takes 4 card taps. The second card is read and updated in one tap, followed by updates to the other two cards.';

  @override
  String get recoveryPageReplaceOverview =>
      'This recovery uses two cards for authorization without their password, updates those two cards, then writes one blank replacement card. The replacement card password is configured separately.';

  @override
  String get recoveryPageClose => 'Close';

  @override
  String get recoveryPageSkipThirdCard => 'Skip, finish recovery';

  @override
  String get recoveryPageSkipThirdCardTitle => 'Skip updating the third card?';

  @override
  String get recoveryPageSkipThirdCardWarning =>
      'The app can finish recovery with two cards. The third card will keep its old version and cannot be added to this wallet later. If it is found, treat it as invalid and replace or reset it.';

  @override
  String get recoveryPageSkipThirdCardConfirm => 'Skip and finish';

  @override
  String get recoveryPageBlankRecoveryCard =>
      'This is a blank card. To recover the wallet, scan one of the existing wallet cards at this step.';

  @override
  String get recoveryPageBlankReplacementRequired =>
      'Please scan a new blank card.';

  @override
  String get cardPinSheetTitle => 'Enter card password';

  @override
  String get cardPinSheetDescription =>
      'Verify your password to continue this secure wallet action';

  @override
  String get cardPinSheetLocalVerification =>
      'Password is verified locally on the card';

  @override
  String get cardPinSheetAttemptWarning =>
      'The card is temporarily locked after 5 incorrect attempts';

  @override
  String get cardPinSheetConfirm => 'Confirm and continue';

  @override
  String get selectLanguage => 'Language';

  @override
  String get welcomeBrandName => 'Qwold';

  @override
  String get welcomeBrandEnglish => 'Qwold';

  @override
  String get welcomeTitle => 'Your assets. Truly yours.';

  @override
  String get welcomeDescription =>
      'Three-card shares · Local encryption · No exposed private key';

  @override
  String get welcomeSecurityNote => 'Keys are generated inside the cards';

  @override
  String get welcomeCreateTitle => 'Create New Wallet';

  @override
  String get welcomeRecoverTitle => 'Restore existing wallet';

  @override
  String get welcomeRecoverDescription =>
      'Use two wallet cards to restore app data';

  @override
  String get welcomeReplaceTitle => 'Reset wallet card';

  @override
  String get welcomeReplaceDescription =>
      'Clear an interrupted card and restore it to blank';

  @override
  String cardPinErrorIncorrectWithRemaining(int retries) {
    return 'Incorrect card password. $retries attempt(s) remaining.';
  }

  @override
  String get cardPinErrorBlocked =>
      'This card is frozen. Unfreeze it before trying again.';

  @override
  String get cardNotPending =>
      'This card has already been updated. Scan a wallet card that has not been updated yet.';

  @override
  String get recoveryWrongCardStepThree =>
      'This card was already scanned in Step 1. For Step 3, scan either of the other two wallet cards.';

  @override
  String get recoveryWrongCardStepFour =>
      'This card was updated in Step 3. For Step 4, scan either of the other two wallet cards that have not been updated.';

  @override
  String get recoveryWrongCardFinalStep =>
      'This card has already been updated. For the final step, scan the only wallet card that has not been updated yet.';

  @override
  String get recoveryWrongCardTip =>
      'Wrong card for this step. Follow the instructions and try another card.';

  @override
  String get recoveryPageSuccess => 'Recovery successful';

  @override
  String get recoveryProtocol => 'SECURE RECOVERY';

  @override
  String get recoveryPhaseRead => 'Read card';

  @override
  String get recoveryPhasePassword => 'New password';

  @override
  String get recoveryPhaseRestore => 'Restore';

  @override
  String get recoveryPhaseUpdate => 'Update cards';

  @override
  String get recoveryPhaseFinish => 'Final card';

  @override
  String get recoveryReadyToScan => 'Ready to scan';

  @override
  String get recoveryKeepCardStill => 'Keep the card in place';

  @override
  String get recoveryPasswordAction => 'Save new password';

  @override
  String get recoveryFirstCardDescription =>
      'Hold any original wallet card against the back of your phone.';

  @override
  String get recoverySecondCardDescription =>
      'Tap another card from this wallet to authorize recovery.';

  @override
  String get recoverySecurityCaption =>
      'Two cards authorize recovery. Your old password is not required.';

  @override
  String get recoveryCardUpdatedCaption =>
      'Keep the card in place until the update finishes.';

  @override
  String get recoveryCompleteTitle => 'Wallet restored';

  @override
  String recoveryNextStep(String step) {
    return 'Next: $step';
  }

  @override
  String get recoveryPasswordMismatch => 'The passwords do not match.';

  @override
  String get recoveryRetry => 'Scan again';

  @override
  String get recoveryLocalPasswordNote =>
      'This new password will be written to the cards as they are updated.';

  @override
  String get recoveryActionFailed =>
      'Unable to complete this step. Please try again.';

  @override
  String get recoveryBackgroundFailed =>
      'Cards restored successfully, but background wallet setup failed. Retry to finish saving wallet data; no card scan is needed.';

  @override
  String get recoveryBackgroundRetry => 'Retry setup';

  @override
  String get creationBackgroundFailed =>
      'Cards created successfully, but background wallet setup failed. Retry to finish saving wallet data; no card scan is needed.';

  @override
  String get creationPasswordNote =>
      'This password protects all three cards. Keep it safe.';

  @override
  String get creationPasswordAction => 'Save password & scan';

  @override
  String get creationPasswordFailed =>
      'Could not set the password. Please try again.';

  @override
  String get creationEyebrow => 'SECURE SETUP';

  @override
  String get creationPhasePassword => 'Password';

  @override
  String creationPhaseCard(int number) {
    return 'Card $number';
  }

  @override
  String get creationCardReady => 'Ready';

  @override
  String get creationCardCurrent => 'Next';

  @override
  String get creationCardWaiting => 'Blank card';

  @override
  String get creationPrepareCards =>
      'Have three blank cards ready before you begin.';

  @override
  String creationScanAction(int number) {
    return 'Scan card $number';
  }

  @override
  String get creationNextCard =>
      'Set the completed card aside. Pick up the next blank card.';

  @override
  String get creationFinishAction => 'Open wallet';

  @override
  String get creationExitTitle => 'Leave setup?';

  @override
  String get creationExitDescription =>
      'Your wallet is not fully set up. Keep all three cards and finish setup before using it.';

  @override
  String get creationStay => 'Continue setup';

  @override
  String get creationLeave => 'Leave setup';
}
