import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
    Locale('zh', 'CN'),
    Locale('zh', 'TW'),
  ];

  /// No description provided for @nfcCommunicationInterrupted.
  ///
  /// In en, this message translates to:
  /// **'NFC communication was interrupted. Hold the card firmly against the phone and try again.'**
  String get nfcCommunicationInterrupted;

  /// No description provided for @nfcScanSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Ready to Scan'**
  String get nfcScanSheetTitle;

  /// No description provided for @nfcScanSheetCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get nfcScanSheetCancel;

  /// No description provided for @recoveryPageScanHint.
  ///
  /// In en, this message translates to:
  /// **'Step {current}/5\n{title}\n{description}'**
  String recoveryPageScanHint(int current, String title, String description);

  /// No description provided for @createPageScanHint.
  ///
  /// In en, this message translates to:
  /// **'Step {current}/3\n{title}\n{description}'**
  String createPageScanHint(int current, String title, String description);

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Qwold'**
  String get appTitle;

  /// No description provided for @createWallet.
  ///
  /// In en, this message translates to:
  /// **'Create wallet'**
  String get createWallet;

  /// No description provided for @recoverWallet.
  ///
  /// In en, this message translates to:
  /// **'Recover wallet'**
  String get recoverWallet;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @english.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get english;

  /// No description provided for @simplifiedChinese.
  ///
  /// In en, this message translates to:
  /// **'Simplified Chinese'**
  String get simplifiedChinese;

  /// No description provided for @traditionalChinese.
  ///
  /// In en, this message translates to:
  /// **'Traditional Chinese'**
  String get traditionalChinese;

  /// No description provided for @languagePageChooseTitle.
  ///
  /// In en, this message translates to:
  /// **'Select language'**
  String get languagePageChooseTitle;

  /// No description provided for @languagePageChooseDesc.
  ///
  /// In en, this message translates to:
  /// **'You can change this anytime in settings.'**
  String get languagePageChooseDesc;

  /// No description provided for @languageOptionEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageOptionEnglish;

  /// No description provided for @languageOptionSimplifiedChinese.
  ///
  /// In en, this message translates to:
  /// **'Simplified Chinese'**
  String get languageOptionSimplifiedChinese;

  /// No description provided for @languageOptionTraditionalChinese.
  ///
  /// In en, this message translates to:
  /// **'Traditional Chinese'**
  String get languageOptionTraditionalChinese;

  /// No description provided for @languagePagePrivacyTitle.
  ///
  /// In en, this message translates to:
  /// **'Secure & Private'**
  String get languagePagePrivacyTitle;

  /// No description provided for @languagePagePrivacyDesc.
  ///
  /// In en, this message translates to:
  /// **'Your language preference is stored locally and never shared.'**
  String get languagePagePrivacyDesc;

  /// No description provided for @walletSettings.
  ///
  /// In en, this message translates to:
  /// **'Wallet Settings'**
  String get walletSettings;

  /// No description provided for @settingsPageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage your wallet and application settings'**
  String get settingsPageSubtitle;

  /// No description provided for @settingsWalletSecurity.
  ///
  /// In en, this message translates to:
  /// **'Wallet & Security'**
  String get settingsWalletSecurity;

  /// No description provided for @settingsChangeWalletPassword.
  ///
  /// In en, this message translates to:
  /// **'Change Card Password'**
  String get settingsChangeWalletPassword;

  /// No description provided for @settingsUnblockCardPin.
  ///
  /// In en, this message translates to:
  /// **'Unblock Card'**
  String get settingsUnblockCardPin;

  /// No description provided for @settingsResetCard.
  ///
  /// In en, this message translates to:
  /// **'Reset Wallet Card'**
  String get settingsResetCard;

  /// No description provided for @settingsRecoverLostCard.
  ///
  /// In en, this message translates to:
  /// **'Recover Lost Card'**
  String get settingsRecoverLostCard;

  /// No description provided for @settingsSupport.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get settingsSupport;

  /// No description provided for @settingsFaq.
  ///
  /// In en, this message translates to:
  /// **'FAQ'**
  String get settingsFaq;

  /// No description provided for @settingsTermsOfService.
  ///
  /// In en, this message translates to:
  /// **'Terms of Service'**
  String get settingsTermsOfService;

  /// No description provided for @settingsVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get settingsVersion;

  /// No description provided for @startupFailed.
  ///
  /// In en, this message translates to:
  /// **'Wallet data could not be loaded.'**
  String get startupFailed;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @privacyAndTerms.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy and terms'**
  String get privacyAndTerms;

  /// No description provided for @acceptAndContinue.
  ///
  /// In en, this message translates to:
  /// **'Accept and continue'**
  String get acceptAndContinue;

  /// No description provided for @wallet.
  ///
  /// In en, this message translates to:
  /// **'Wallet'**
  String get wallet;

  /// No description provided for @walletDataReady.
  ///
  /// In en, this message translates to:
  /// **'Wallet data is ready.'**
  String get walletDataReady;

  /// No description provided for @setCardPin.
  ///
  /// In en, this message translates to:
  /// **'Set card password'**
  String get setCardPin;

  /// No description provided for @pinSetupDescription.
  ///
  /// In en, this message translates to:
  /// **'Enter a 6 to 16 character password. The same password will be written to all three wallet cards.'**
  String get pinSetupDescription;

  /// No description provided for @cardPin.
  ///
  /// In en, this message translates to:
  /// **'Card password'**
  String get cardPin;

  /// No description provided for @confirmCardPin.
  ///
  /// In en, this message translates to:
  /// **'Confirm card password'**
  String get confirmCardPin;

  /// No description provided for @pinMismatch.
  ///
  /// In en, this message translates to:
  /// **'The passwords do not match.'**
  String get pinMismatch;

  /// No description provided for @pinFormatError.
  ///
  /// In en, this message translates to:
  /// **'Password must contain 6 to 16 characters.'**
  String get pinFormatError;

  /// No description provided for @pinStoredOnCardOnly.
  ///
  /// In en, this message translates to:
  /// **'Your password is stored locally on your wallet cards.'**
  String get pinStoredOnCardOnly;

  /// No description provided for @continueLabel.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueLabel;

  /// No description provided for @walletSetupComplete.
  ///
  /// In en, this message translates to:
  /// **'Wallet cards are ready'**
  String get walletSetupComplete;

  /// No description provided for @holdCardNearPhone.
  ///
  /// In en, this message translates to:
  /// **'Hold the requested card against the phone until the operation finishes.'**
  String get holdCardNearPhone;

  /// No description provided for @scanCard.
  ///
  /// In en, this message translates to:
  /// **'Scan card'**
  String get scanCard;

  /// No description provided for @waitingForCard.
  ///
  /// In en, this message translates to:
  /// **'Waiting for card'**
  String get waitingForCard;

  /// No description provided for @scanWalletCard.
  ///
  /// In en, this message translates to:
  /// **'Scan wallet card {cardNumber}'**
  String scanWalletCard(int cardNumber);

  /// No description provided for @updateCard.
  ///
  /// In en, this message translates to:
  /// **'Update wallet card {cardNumber}'**
  String updateCard(int cardNumber);

  /// No description provided for @nfcUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This phone does not support NFC.'**
  String get nfcUnavailable;

  /// No description provided for @nfcDisabled.
  ///
  /// In en, this message translates to:
  /// **'Turn on NFC and try again.'**
  String get nfcDisabled;

  /// No description provided for @nfcCancelled.
  ///
  /// In en, this message translates to:
  /// **'Card scanning was cancelled.'**
  String get nfcCancelled;

  /// No description provided for @nfcTimeout.
  ///
  /// In en, this message translates to:
  /// **'No card was found before the scan timed out.'**
  String get nfcTimeout;

  /// No description provided for @duplicateCard.
  ///
  /// In en, this message translates to:
  /// **'This card was already used in an earlier step. Please use a different card to continue.'**
  String get duplicateCard;

  /// No description provided for @wrongWalletCard.
  ///
  /// In en, this message translates to:
  /// **'This card does not belong to the current wallet. Please use a card from this wallet and try again.'**
  String get wrongWalletCard;

  /// No description provided for @unsupportedCardVersion.
  ///
  /// In en, this message translates to:
  /// **'This card version is not supported.'**
  String get unsupportedCardVersion;

  /// No description provided for @abnormalCard.
  ///
  /// In en, this message translates to:
  /// **'The card is in an unexpected state.'**
  String get abnormalCard;

  /// No description provided for @pinIncorrect.
  ///
  /// In en, this message translates to:
  /// **'The card password is incorrect.'**
  String get pinIncorrect;

  /// No description provided for @pinBlocked.
  ///
  /// In en, this message translates to:
  /// **'This card is locked. Unlock it before continuing.'**
  String get pinBlocked;

  /// No description provided for @cardWritingPending.
  ///
  /// In en, this message translates to:
  /// **'Card writing is not enabled in this build yet. No card data was changed.'**
  String get cardWritingPending;

  /// No description provided for @createWithThreeCards.
  ///
  /// In en, this message translates to:
  /// **'Create Wallet with 3 Cards'**
  String get createWithThreeCards;

  /// No description provided for @createSecureWallet.
  ///
  /// In en, this message translates to:
  /// **'Create your secure wallet'**
  String get createSecureWallet;

  /// No description provided for @createSecureWalletDescription.
  ///
  /// In en, this message translates to:
  /// **'Protect your wallet key with shares across 3 NFC cards.'**
  String get createSecureWalletDescription;

  /// No description provided for @pinSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'Set card password'**
  String get pinSetupTitle;

  /// No description provided for @pinSetupShortDescription.
  ///
  /// In en, this message translates to:
  /// **'Enter a 6-16 character password.'**
  String get pinSetupShortDescription;

  /// No description provided for @recoveryPinShortDescription.
  ///
  /// In en, this message translates to:
  /// **'Enter the password shared by the cards in this wallet before recovery.'**
  String get recoveryPinShortDescription;

  /// No description provided for @stepCounter.
  ///
  /// In en, this message translates to:
  /// **'Step {current}/{total}'**
  String stepCounter(int current, int total);

  /// No description provided for @totalCardScans.
  ///
  /// In en, this message translates to:
  /// **'{count} card scans'**
  String totalCardScans(int count);

  /// No description provided for @scanStep.
  ///
  /// In en, this message translates to:
  /// **'Scan card {cardNumber}'**
  String scanStep(int cardNumber);

  /// No description provided for @initializeFirstCard.
  ///
  /// In en, this message translates to:
  /// **'Initialize Card 1'**
  String get initializeFirstCard;

  /// No description provided for @initializeFirstCardDescription.
  ///
  /// In en, this message translates to:
  /// **'Scan a blank card and keep it against the phone. This card becomes Card 1 and creates the wallet key.'**
  String get initializeFirstCardDescription;

  /// No description provided for @prepareSecondCard.
  ///
  /// In en, this message translates to:
  /// **'Prepare Card 2'**
  String get prepareSecondCard;

  /// No description provided for @prepareSecondCardDescription.
  ///
  /// In en, this message translates to:
  /// **'Scan a different blank card and keep it against the phone. It will become Card 2 for this wallet.'**
  String get prepareSecondCardDescription;

  /// No description provided for @prepareThirdCard.
  ///
  /// In en, this message translates to:
  /// **'Prepare Card 3'**
  String get prepareThirdCard;

  /// No description provided for @prepareThirdCardDescription.
  ///
  /// In en, this message translates to:
  /// **'Scan a third blank card and keep it against the phone. It will become Card 3 and complete the wallet set.'**
  String get prepareThirdCardDescription;

  /// No description provided for @readRecoveryCard.
  ///
  /// In en, this message translates to:
  /// **'Read recovery card {cardNumber}'**
  String readRecoveryCard(int cardNumber);

  /// No description provided for @readRecoveryCardDescription.
  ///
  /// In en, this message translates to:
  /// **'Scan a different wallet card and keep it against the phone until reading finishes.'**
  String get readRecoveryCardDescription;

  /// No description provided for @rotateRecoveryCard.
  ///
  /// In en, this message translates to:
  /// **'Update wallet card {cardNumber}'**
  String rotateRecoveryCard(int cardNumber);

  /// No description provided for @rotateRecoveryCardDescription.
  ///
  /// In en, this message translates to:
  /// **'Scan the requested card to write its refreshed recovery material.'**
  String get rotateRecoveryCardDescription;

  /// No description provided for @blankCardNote.
  ///
  /// In en, this message translates to:
  /// **'Use a blank card for this step. A card that already contains wallet data will be rejected.'**
  String get blankCardNote;

  /// No description provided for @creationOverview.
  ///
  /// In en, this message translates to:
  /// **'This setup needs 3 NFC scans. Use three blank cards in order: Card 1 creates the wallet key, then Cards 2 and 3 receive the wallet shares.'**
  String get creationOverview;

  /// No description provided for @recoveryOverview.
  ///
  /// In en, this message translates to:
  /// **'Recovery needs 4 card taps: read the first card, read and update the second card in one tap, then update the other two cards.'**
  String get recoveryOverview;

  /// No description provided for @keepCardStill.
  ///
  /// In en, this message translates to:
  /// **'Keep the card still until the operation completes'**
  String get keepCardStill;

  /// No description provided for @createStepCounter.
  ///
  /// In en, this message translates to:
  /// **'Step {current} of 3'**
  String createStepCounter(int current);

  /// No description provided for @createScanStep.
  ///
  /// In en, this message translates to:
  /// **'Scan step {current}/3'**
  String createScanStep(int current);

  /// No description provided for @savingWalletTitle.
  ///
  /// In en, this message translates to:
  /// **'Saving wallet'**
  String get savingWalletTitle;

  /// No description provided for @savingWalletDescription.
  ///
  /// In en, this message translates to:
  /// **'The three cards are ready. The app is saving the wallet locally.'**
  String get savingWalletDescription;

  /// No description provided for @creationDoneDescription.
  ///
  /// In en, this message translates to:
  /// **'All three cards are set up. Store them separately.'**
  String get creationDoneDescription;

  /// No description provided for @creationDoneButton.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get creationDoneButton;

  /// No description provided for @loadingLabel.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get loadingLabel;

  /// No description provided for @createOperationError.
  ///
  /// In en, this message translates to:
  /// **'Operation failed: {message}'**
  String createOperationError(String message);

  /// No description provided for @createPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Create wallet'**
  String get createPageTitle;

  /// No description provided for @createPageSecureTitle.
  ///
  /// In en, this message translates to:
  /// **'Create your secure wallet'**
  String get createPageSecureTitle;

  /// No description provided for @createPageSecureDescription.
  ///
  /// In en, this message translates to:
  /// **'Protect your wallet key with shares across 3 NFC cards.'**
  String get createPageSecureDescription;

  /// No description provided for @createPagePinTitle.
  ///
  /// In en, this message translates to:
  /// **'Set password'**
  String get createPagePinTitle;

  /// No description provided for @createPagePinDescription.
  ///
  /// In en, this message translates to:
  /// **'One password for all three cards.'**
  String get createPagePinDescription;

  /// No description provided for @createPagePinStorage.
  ///
  /// In en, this message translates to:
  /// **'Your password is stored only on your cards'**
  String get createPagePinStorage;

  /// No description provided for @createPageDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Wallet cards ready'**
  String get createPageDoneTitle;

  /// No description provided for @createPageStep1Title.
  ///
  /// In en, this message translates to:
  /// **'Set up card 1'**
  String get createPageStep1Title;

  /// No description provided for @createPageStep1Description.
  ///
  /// In en, this message translates to:
  /// **'Hold the first blank card against your phone until complete.'**
  String get createPageStep1Description;

  /// No description provided for @createPageStep2Title.
  ///
  /// In en, this message translates to:
  /// **'Set up card 2'**
  String get createPageStep2Title;

  /// No description provided for @createPageStep2Description.
  ///
  /// In en, this message translates to:
  /// **'Use a different blank card. Keep it in place until complete.'**
  String get createPageStep2Description;

  /// No description provided for @createPageStep3Title.
  ///
  /// In en, this message translates to:
  /// **'Set up card 3'**
  String get createPageStep3Title;

  /// No description provided for @createPageStep3Description.
  ///
  /// In en, this message translates to:
  /// **'Use the last blank card to complete your wallet.'**
  String get createPageStep3Description;

  /// No description provided for @createPageBlankNote.
  ///
  /// In en, this message translates to:
  /// **'Use a blank card for this step. A card that already contains wallet data will be rejected.'**
  String get createPageBlankNote;

  /// No description provided for @createPageOverview.
  ///
  /// In en, this message translates to:
  /// **'This setup needs 3 NFC scans. Use three blank cards in order: Card 1 creates the wallet key, then Cards 2 and 3 receive the wallet shares.'**
  String get createPageOverview;

  /// No description provided for @recoveryPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore Wallet'**
  String get recoveryPageTitle;

  /// No description provided for @recoveryPageStepCounter.
  ///
  /// In en, this message translates to:
  /// **'Step {current} of 5'**
  String recoveryPageStepCounter(int current);

  /// No description provided for @recoveryPageDoneShort.
  ///
  /// In en, this message translates to:
  /// **'Recovery complete'**
  String get recoveryPageDoneShort;

  /// No description provided for @recoveryPagePinTitle.
  ///
  /// In en, this message translates to:
  /// **'Set password'**
  String get recoveryPagePinTitle;

  /// No description provided for @recoveryPagePinDescription.
  ///
  /// In en, this message translates to:
  /// **'Set a new card password. No old password needed.'**
  String get recoveryPagePinDescription;

  /// No description provided for @recoveryPageEnterPin.
  ///
  /// In en, this message translates to:
  /// **'Enter password'**
  String get recoveryPageEnterPin;

  /// No description provided for @recoveryPageScanCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan card {cardNumber}'**
  String recoveryPageScanCardTitle(int cardNumber);

  /// No description provided for @recoveryPageReadCardDescription.
  ///
  /// In en, this message translates to:
  /// **'Hold card {cardNumber} against the back of your phone.'**
  String recoveryPageReadCardDescription(int cardNumber);

  /// No description provided for @recoveryPageScanStep.
  ///
  /// In en, this message translates to:
  /// **'Scan step {current}/5'**
  String recoveryPageScanStep(int current);

  /// No description provided for @recoveryPageCurrentCard.
  ///
  /// In en, this message translates to:
  /// **'Current card'**
  String get recoveryPageCurrentCard;

  /// No description provided for @recoveryPageAvailableCard.
  ///
  /// In en, this message translates to:
  /// **'Available card'**
  String get recoveryPageAvailableCard;

  /// No description provided for @recoveryPageNewCard.
  ///
  /// In en, this message translates to:
  /// **'New card'**
  String get recoveryPageNewCard;

  /// No description provided for @recoveryPageUpdateRemainingTitle.
  ///
  /// In en, this message translates to:
  /// **'Update card'**
  String get recoveryPageUpdateRemainingTitle;

  /// No description provided for @recoveryPageUpdateRemainingDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap any card that has not been updated.'**
  String get recoveryPageUpdateRemainingDescription;

  /// No description provided for @recoveryPageUpdateFirstTitle.
  ///
  /// In en, this message translates to:
  /// **'Update First Card'**
  String get recoveryPageUpdateFirstTitle;

  /// No description provided for @recoveryPageUpdateFirstDescription.
  ///
  /// In en, this message translates to:
  /// **'Scan the first card again to write and activate its new share.'**
  String get recoveryPageUpdateFirstDescription;

  /// No description provided for @recoveryPageUpdateSecondTitle.
  ///
  /// In en, this message translates to:
  /// **'Update Second Card'**
  String get recoveryPageUpdateSecondTitle;

  /// No description provided for @recoveryPageUpdateSecondDescription.
  ///
  /// In en, this message translates to:
  /// **'Scan the second card again to write and activate its new share.'**
  String get recoveryPageUpdateSecondDescription;

  /// No description provided for @recoveryPageUpdateThirdTitle.
  ///
  /// In en, this message translates to:
  /// **'Update last card'**
  String get recoveryPageUpdateThirdTitle;

  /// No description provided for @recoveryPageUpdateThirdDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap the last card that has not been updated.'**
  String get recoveryPageUpdateThirdDescription;

  /// No description provided for @recoveryPageImportReplacementTitle.
  ///
  /// In en, this message translates to:
  /// **'Add new card'**
  String get recoveryPageImportReplacementTitle;

  /// No description provided for @recoveryPageImportReplacementDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap a blank replacement card to finish recovery.'**
  String get recoveryPageImportReplacementDescription;

  /// No description provided for @recoveryPageSecondTouchNote.
  ///
  /// In en, this message translates to:
  /// **'Keep the card in place until the update finishes.'**
  String get recoveryPageSecondTouchNote;

  /// No description provided for @recoveryPageDone.
  ///
  /// In en, this message translates to:
  /// **'Your wallet is ready to use.'**
  String get recoveryPageDone;

  /// No description provided for @recoveryPageOverview.
  ///
  /// In en, this message translates to:
  /// **'Recovery takes 4 card taps. The second card is read and updated in one tap, followed by updates to the other two cards.'**
  String get recoveryPageOverview;

  /// No description provided for @recoveryPageReplaceOverview.
  ///
  /// In en, this message translates to:
  /// **'This recovery uses two cards for authorization without their password, updates those two cards, then writes one blank replacement card. The replacement card password is configured separately.'**
  String get recoveryPageReplaceOverview;

  /// No description provided for @recoveryPageClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get recoveryPageClose;

  /// No description provided for @recoveryPageSkipThirdCard.
  ///
  /// In en, this message translates to:
  /// **'Skip, finish recovery'**
  String get recoveryPageSkipThirdCard;

  /// No description provided for @recoveryPageSkipThirdCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Skip updating the third card?'**
  String get recoveryPageSkipThirdCardTitle;

  /// No description provided for @recoveryPageSkipThirdCardWarning.
  ///
  /// In en, this message translates to:
  /// **'The app can finish recovery with two cards. The third card will keep its old version and cannot be added to this wallet later. If it is found, treat it as invalid and replace or reset it.'**
  String get recoveryPageSkipThirdCardWarning;

  /// No description provided for @recoveryPageSkipThirdCardConfirm.
  ///
  /// In en, this message translates to:
  /// **'Skip and finish'**
  String get recoveryPageSkipThirdCardConfirm;

  /// No description provided for @recoveryPageBlankRecoveryCard.
  ///
  /// In en, this message translates to:
  /// **'This is a blank card. To recover the wallet, scan one of the existing wallet cards at this step.'**
  String get recoveryPageBlankRecoveryCard;

  /// No description provided for @recoveryPageBlankReplacementRequired.
  ///
  /// In en, this message translates to:
  /// **'Please scan a new blank card.'**
  String get recoveryPageBlankReplacementRequired;

  /// No description provided for @cardPinSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter card password'**
  String get cardPinSheetTitle;

  /// No description provided for @cardPinSheetDescription.
  ///
  /// In en, this message translates to:
  /// **'Verify your password to continue this secure wallet action'**
  String get cardPinSheetDescription;

  /// No description provided for @cardPinSheetLocalVerification.
  ///
  /// In en, this message translates to:
  /// **'Password is verified locally on the card'**
  String get cardPinSheetLocalVerification;

  /// No description provided for @cardPinSheetAttemptWarning.
  ///
  /// In en, this message translates to:
  /// **'The card is temporarily locked after 5 incorrect attempts'**
  String get cardPinSheetAttemptWarning;

  /// No description provided for @cardPinSheetConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm and continue'**
  String get cardPinSheetConfirm;

  /// No description provided for @selectLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get selectLanguage;

  /// No description provided for @welcomeBrandName.
  ///
  /// In en, this message translates to:
  /// **'Qwold'**
  String get welcomeBrandName;

  /// No description provided for @welcomeBrandEnglish.
  ///
  /// In en, this message translates to:
  /// **'Qwold'**
  String get welcomeBrandEnglish;

  /// No description provided for @welcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Your assets. Truly yours.'**
  String get welcomeTitle;

  /// No description provided for @welcomeDescription.
  ///
  /// In en, this message translates to:
  /// **'Three-card shares · Local encryption · No exposed private key'**
  String get welcomeDescription;

  /// No description provided for @welcomeSecurityNote.
  ///
  /// In en, this message translates to:
  /// **'Keys are generated inside the cards'**
  String get welcomeSecurityNote;

  /// No description provided for @welcomeCreateTitle.
  ///
  /// In en, this message translates to:
  /// **'Create New Wallet'**
  String get welcomeCreateTitle;

  /// No description provided for @welcomeRecoverTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore existing wallet'**
  String get welcomeRecoverTitle;

  /// No description provided for @welcomeRecoverDescription.
  ///
  /// In en, this message translates to:
  /// **'Use two wallet cards to restore app data'**
  String get welcomeRecoverDescription;

  /// No description provided for @welcomeReplaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset wallet card'**
  String get welcomeReplaceTitle;

  /// No description provided for @welcomeReplaceDescription.
  ///
  /// In en, this message translates to:
  /// **'Clear an interrupted card and restore it to blank'**
  String get welcomeReplaceDescription;

  /// No description provided for @cardPinErrorIncorrectWithRemaining.
  ///
  /// In en, this message translates to:
  /// **'Incorrect card password. {retries} attempt(s) remaining.'**
  String cardPinErrorIncorrectWithRemaining(int retries);

  /// No description provided for @cardPinErrorBlocked.
  ///
  /// In en, this message translates to:
  /// **'This card is frozen. Unfreeze it before trying again.'**
  String get cardPinErrorBlocked;

  /// No description provided for @cardNotPending.
  ///
  /// In en, this message translates to:
  /// **'This card has already been updated. Scan a wallet card that has not been updated yet.'**
  String get cardNotPending;

  /// No description provided for @recoveryWrongCardStepThree.
  ///
  /// In en, this message translates to:
  /// **'This card was already scanned in Step 1. For Step 3, scan either of the other two wallet cards.'**
  String get recoveryWrongCardStepThree;

  /// No description provided for @recoveryWrongCardStepFour.
  ///
  /// In en, this message translates to:
  /// **'This card was updated in Step 3. For Step 4, scan either of the other two wallet cards that have not been updated.'**
  String get recoveryWrongCardStepFour;

  /// No description provided for @recoveryWrongCardFinalStep.
  ///
  /// In en, this message translates to:
  /// **'This card has already been updated. For the final step, scan the only wallet card that has not been updated yet.'**
  String get recoveryWrongCardFinalStep;

  /// No description provided for @recoveryWrongCardTip.
  ///
  /// In en, this message translates to:
  /// **'Wrong card for this step. Follow the instructions and try another card.'**
  String get recoveryWrongCardTip;

  /// No description provided for @recoveryPageSuccess.
  ///
  /// In en, this message translates to:
  /// **'Recovery successful'**
  String get recoveryPageSuccess;

  /// No description provided for @recoveryProtocol.
  ///
  /// In en, this message translates to:
  /// **'SECURE RECOVERY'**
  String get recoveryProtocol;

  /// No description provided for @recoveryPhaseRead.
  ///
  /// In en, this message translates to:
  /// **'Read card'**
  String get recoveryPhaseRead;

  /// No description provided for @recoveryPhasePassword.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get recoveryPhasePassword;

  /// No description provided for @recoveryPhaseRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get recoveryPhaseRestore;

  /// No description provided for @recoveryPhaseUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update cards'**
  String get recoveryPhaseUpdate;

  /// No description provided for @recoveryPhaseFinish.
  ///
  /// In en, this message translates to:
  /// **'Final card'**
  String get recoveryPhaseFinish;

  /// No description provided for @recoveryReadyToScan.
  ///
  /// In en, this message translates to:
  /// **'Ready to scan'**
  String get recoveryReadyToScan;

  /// No description provided for @recoveryKeepCardStill.
  ///
  /// In en, this message translates to:
  /// **'Keep the card in place'**
  String get recoveryKeepCardStill;

  /// No description provided for @recoveryPasswordAction.
  ///
  /// In en, this message translates to:
  /// **'Save new password'**
  String get recoveryPasswordAction;

  /// No description provided for @recoveryFirstCardDescription.
  ///
  /// In en, this message translates to:
  /// **'Hold any original wallet card against the back of your phone.'**
  String get recoveryFirstCardDescription;

  /// No description provided for @recoverySecondCardDescription.
  ///
  /// In en, this message translates to:
  /// **'Tap another card from this wallet to authorize recovery.'**
  String get recoverySecondCardDescription;

  /// No description provided for @recoverySecurityCaption.
  ///
  /// In en, this message translates to:
  /// **'Two cards authorize recovery. Your old password is not required.'**
  String get recoverySecurityCaption;

  /// No description provided for @recoveryCardUpdatedCaption.
  ///
  /// In en, this message translates to:
  /// **'Keep the card in place until the update finishes.'**
  String get recoveryCardUpdatedCaption;

  /// No description provided for @recoveryCompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Wallet restored'**
  String get recoveryCompleteTitle;

  /// No description provided for @recoveryNextStep.
  ///
  /// In en, this message translates to:
  /// **'Next: {step}'**
  String recoveryNextStep(String step);

  /// No description provided for @recoveryPasswordMismatch.
  ///
  /// In en, this message translates to:
  /// **'The passwords do not match.'**
  String get recoveryPasswordMismatch;

  /// No description provided for @recoveryRetry.
  ///
  /// In en, this message translates to:
  /// **'Scan again'**
  String get recoveryRetry;

  /// No description provided for @recoveryLocalPasswordNote.
  ///
  /// In en, this message translates to:
  /// **'This new password will be written to the cards as they are updated.'**
  String get recoveryLocalPasswordNote;

  /// No description provided for @recoveryActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Unable to complete this step. Please try again.'**
  String get recoveryActionFailed;

  /// No description provided for @recoveryBackgroundFailed.
  ///
  /// In en, this message translates to:
  /// **'Cards restored successfully, but background wallet setup failed. Retry to finish saving wallet data; no card scan is needed.'**
  String get recoveryBackgroundFailed;

  /// No description provided for @recoveryBackgroundRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry setup'**
  String get recoveryBackgroundRetry;

  /// No description provided for @creationBackgroundFailed.
  ///
  /// In en, this message translates to:
  /// **'Cards created successfully, but background wallet setup failed. Retry to finish saving wallet data; no card scan is needed.'**
  String get creationBackgroundFailed;

  /// No description provided for @creationPasswordNote.
  ///
  /// In en, this message translates to:
  /// **'This password protects all three cards. Keep it safe.'**
  String get creationPasswordNote;

  /// No description provided for @creationPasswordAction.
  ///
  /// In en, this message translates to:
  /// **'Save password & scan'**
  String get creationPasswordAction;

  /// No description provided for @creationPasswordFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not set the password. Please try again.'**
  String get creationPasswordFailed;

  /// No description provided for @creationEyebrow.
  ///
  /// In en, this message translates to:
  /// **'SECURE SETUP'**
  String get creationEyebrow;

  /// No description provided for @creationPhasePassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get creationPhasePassword;

  /// No description provided for @creationPhaseCard.
  ///
  /// In en, this message translates to:
  /// **'Card {number}'**
  String creationPhaseCard(int number);

  /// No description provided for @creationCardReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get creationCardReady;

  /// No description provided for @creationCardCurrent.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get creationCardCurrent;

  /// No description provided for @creationCardWaiting.
  ///
  /// In en, this message translates to:
  /// **'Blank card'**
  String get creationCardWaiting;

  /// No description provided for @creationPrepareCards.
  ///
  /// In en, this message translates to:
  /// **'Have three blank cards ready before you begin.'**
  String get creationPrepareCards;

  /// No description provided for @creationScanAction.
  ///
  /// In en, this message translates to:
  /// **'Scan card {number}'**
  String creationScanAction(int number);

  /// No description provided for @creationNextCard.
  ///
  /// In en, this message translates to:
  /// **'Set the completed card aside. Pick up the next blank card.'**
  String get creationNextCard;

  /// No description provided for @creationFinishAction.
  ///
  /// In en, this message translates to:
  /// **'Open wallet'**
  String get creationFinishAction;

  /// No description provided for @creationExitTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave setup?'**
  String get creationExitTitle;

  /// No description provided for @creationExitDescription.
  ///
  /// In en, this message translates to:
  /// **'Your wallet is not fully set up. Keep all three cards and finish setup before using it.'**
  String get creationExitDescription;

  /// No description provided for @creationStay.
  ///
  /// In en, this message translates to:
  /// **'Continue setup'**
  String get creationStay;

  /// No description provided for @creationLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave setup'**
  String get creationLeave;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+country codes are specified.
  switch (locale.languageCode) {
    case 'zh':
      {
        switch (locale.countryCode) {
          case 'CN':
            return AppLocalizationsZhCn();
          case 'TW':
            return AppLocalizationsZhTw();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
