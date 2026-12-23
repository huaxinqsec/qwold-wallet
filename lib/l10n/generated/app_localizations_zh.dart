// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get nfcCommunicationInterrupted => 'NFC 通信中断，请将卡片紧贴手机并保持不动后重试。';

  @override
  String get nfcScanSheetTitle => '准备扫描';

  @override
  String get nfcScanSheetCancel => '取消';

  @override
  String recoveryPageScanHint(int current, String title, String description) {
    return '第 $current/5 步\n$title\n$description';
  }

  @override
  String createPageScanHint(int current, String title, String description) {
    return '第 $current/3 步\n$title\n$description';
  }

  @override
  String get appTitle => 'Qwold';

  @override
  String get createWallet => '创建钱包';

  @override
  String get recoverWallet => '恢复钱包';

  @override
  String get language => '语言';

  @override
  String get english => '英文';

  @override
  String get simplifiedChinese => '简体中文';

  @override
  String get traditionalChinese => '繁体中文';

  @override
  String get languagePageChooseTitle => '选择语言';

  @override
  String get languagePageChooseDesc => '您可以随时在设置中更改语言。';

  @override
  String get languageOptionEnglish => '英语';

  @override
  String get languageOptionSimplifiedChinese => '简体中文';

  @override
  String get languageOptionTraditionalChinese => '繁体中文';

  @override
  String get languagePagePrivacyTitle => '安全与隐私';

  @override
  String get languagePagePrivacyDesc => '语言偏好仅保存在本地，不会被共享。';

  @override
  String get walletSettings => '钱包设置';

  @override
  String get settingsPageSubtitle => '管理您的钱包和应用设置';

  @override
  String get settingsWalletSecurity => '钱包与安全';

  @override
  String get settingsChangeWalletPassword => '修改卡片密码';

  @override
  String get settingsUnblockCardPin => '解冻卡片';

  @override
  String get settingsResetCard => '重置钱包卡';

  @override
  String get settingsRecoverLostCard => '遗失卡片还原';

  @override
  String get settingsSupport => '支持';

  @override
  String get settingsFaq => '常见问题';

  @override
  String get settingsTermsOfService => '服务条款';

  @override
  String get settingsVersion => '版本';

  @override
  String get startupFailed => '无法加载钱包数据。';

  @override
  String get retry => '重试';

  @override
  String get privacyAndTerms => '隐私政策与服务条款';

  @override
  String get acceptAndContinue => '同意并继续';

  @override
  String get wallet => '钱包';

  @override
  String get walletDataReady => '钱包数据已就绪。';

  @override
  String get setCardPin => '设置卡片密码';

  @override
  String get pinSetupDescription => '请输入 6 至 16 位任意字符密码，同一密码将写入三张钱包卡。';

  @override
  String get cardPin => '卡片密码';

  @override
  String get confirmCardPin => '确认卡片密码';

  @override
  String get pinMismatch => '两次输入的密码不一致。';

  @override
  String get pinFormatError => '密码必须为 6 至 16 位字符。';

  @override
  String get pinStoredOnCardOnly => '密码仅在您的钱包卡本地保存。';

  @override
  String get continueLabel => '继续';

  @override
  String get walletSetupComplete => '钱包卡已准备好';

  @override
  String get holdCardNearPhone => '请将指定卡片贴近手机，直到操作结束。';

  @override
  String get scanCard => '扫描卡片';

  @override
  String get waitingForCard => '等待卡片';

  @override
  String scanWalletCard(int cardNumber) {
    return '扫描钱包卡 $cardNumber';
  }

  @override
  String updateCard(int cardNumber) {
    return '更新钱包卡 $cardNumber';
  }

  @override
  String get nfcUnavailable => '此手机不支持 NFC。';

  @override
  String get nfcDisabled => '请开启 NFC 后重试。';

  @override
  String get nfcCancelled => '已取消扫描卡片。';

  @override
  String get nfcTimeout => '扫描超时，未检测到卡片。';

  @override
  String get duplicateCard => '这张卡已在前面步骤使用过，请更换另一张卡继续。';

  @override
  String get wrongWalletCard => '这张卡不属于当前钱包，请换用当前钱包的卡片重试。';

  @override
  String get unsupportedCardVersion => '不支持此卡片版本。';

  @override
  String get abnormalCard => '卡片状态异常。';

  @override
  String get pinIncorrect => '卡片密码错误。';

  @override
  String get pinBlocked => '此卡已锁定，请先解锁后继续。';

  @override
  String get cardWritingPending => '当前版本尚未启用写卡，卡片数据未发生更改。';

  @override
  String get createWithThreeCards => '用 3 张卡创建钱包';

  @override
  String get createSecureWallet => '创建你的安全钱包';

  @override
  String get createSecureWalletDescription => '通过 3 张 NFC 卡分片守护钱包密钥。';

  @override
  String get pinSetupTitle => '设置卡片密码';

  @override
  String get pinSetupShortDescription => '请输入 6-16 位任意字符密码。';

  @override
  String get recoveryPinShortDescription => '恢复前请输入此钱包三张卡共用的密码。';

  @override
  String stepCounter(int current, int total) {
    return '第 $current/$total 步';
  }

  @override
  String totalCardScans(int count) {
    return '共 $count 次贴卡';
  }

  @override
  String scanStep(int cardNumber) {
    return '扫描第 $cardNumber 张卡';
  }

  @override
  String get initializeFirstCard => '初始化第 1 张卡';

  @override
  String get initializeFirstCardDescription =>
      '请扫描一张空白卡并保持贴住手机。它会成为第 1 张卡，并在卡内创建钱包密钥。';

  @override
  String get prepareSecondCard => '准备第 2 张卡';

  @override
  String get prepareSecondCardDescription => '请扫描另一张空白卡并保持贴住手机。它会成为本钱包的第 2 张卡。';

  @override
  String get prepareThirdCard => '准备第 3 张卡';

  @override
  String get prepareThirdCardDescription =>
      '请扫描第三张空白卡并保持贴住手机。它会成为第 3 张卡，并完成钱包创建。';

  @override
  String readRecoveryCard(int cardNumber) {
    return '读取恢复卡 $cardNumber';
  }

  @override
  String get readRecoveryCardDescription => '扫描一张不同的钱包卡并保持贴住手机，直到读取完成。';

  @override
  String rotateRecoveryCard(int cardNumber) {
    return '更新钱包卡 $cardNumber';
  }

  @override
  String get rotateRecoveryCardDescription => '扫描指定卡片，写入更新后的恢复材料。';

  @override
  String get blankCardNote => '本步骤必须使用空白卡。已经写入钱包数据的卡会被拒绝。';

  @override
  String get creationOverview =>
      '本次创建需要 3 次 NFC 贴卡：按顺序使用三张空白卡。第 1 张卡创建钱包密钥，第 2、3 张卡写入钱包分片。';

  @override
  String get recoveryOverview => '共需 4 次贴卡：读取第一张卡，读取并同时更新第二张卡，再更新其余两张卡。';

  @override
  String get keepCardStill => '请保持卡片不动，直到操作完成';

  @override
  String createStepCounter(int current) {
    return '第 $current/3 步';
  }

  @override
  String createScanStep(int current) {
    return '扫描第 $current/3 步';
  }

  @override
  String get savingWalletTitle => '正在保存钱包';

  @override
  String get savingWalletDescription => '三张卡已经准备完成，App 正在把钱包信息保存到本机。';

  @override
  String get creationDoneDescription => '三张卡片已完成设置，请分开妥善保管。';

  @override
  String get creationDoneButton => '完成';

  @override
  String get loadingLabel => '加载中';

  @override
  String createOperationError(String message) {
    return '操作失败：$message';
  }

  @override
  String get createPageTitle => '创建钱包';

  @override
  String get createPageSecureTitle => '创建你的安全钱包';

  @override
  String get createPageSecureDescription => '通过 3 张 NFC 卡分片守护钱包密钥。';

  @override
  String get createPagePinTitle => '设置密码';

  @override
  String get createPagePinDescription => '三张卡片，共用一个钱包密码。';

  @override
  String get createPagePinStorage => '密码仅存储在你的卡片中';

  @override
  String get createPageDoneTitle => '钱包卡片已就绪';

  @override
  String get createPageStep1Title => '设置卡片 1';

  @override
  String get createPageStep1Description => '将第一张空白卡贴近手机，保持至完成。';

  @override
  String get createPageStep2Title => '设置卡片 2';

  @override
  String get createPageStep2Description => '换一张空白卡，贴近手机并保持至完成。';

  @override
  String get createPageStep3Title => '设置卡片 3';

  @override
  String get createPageStep3Description => '使用最后一张空白卡，完成钱包创建。';

  @override
  String get createPageBlankNote => '本步骤必须使用空白卡。已经写入钱包数据的卡会被拒绝。';

  @override
  String get createPageOverview =>
      '本次创建需要 3 次 NFC 贴卡：按顺序使用三张空白卡。第 1 张卡创建钱包密钥，第 2、3 张卡写入钱包分片。';

  @override
  String get recoveryPageTitle => '恢复钱包';

  @override
  String recoveryPageStepCounter(int current) {
    return '第 $current/5 步';
  }

  @override
  String get recoveryPageDoneShort => '恢复完成';

  @override
  String get recoveryPagePinTitle => '设置密码';

  @override
  String get recoveryPagePinDescription => '设置新的卡片密码，无需原密码。';

  @override
  String get recoveryPageEnterPin => '输入密码';

  @override
  String recoveryPageScanCardTitle(int cardNumber) {
    return '扫描卡片 $cardNumber';
  }

  @override
  String recoveryPageReadCardDescription(int cardNumber) {
    return '将第 $cardNumber 张卡贴近手机背面。';
  }

  @override
  String recoveryPageScanStep(int current) {
    return '扫描第 $current/5 步';
  }

  @override
  String get recoveryPageCurrentCard => '当前卡片';

  @override
  String get recoveryPageAvailableCard => '可选卡片';

  @override
  String get recoveryPageNewCard => '新卡片';

  @override
  String get recoveryPageUpdateRemainingTitle => '更新卡片';

  @override
  String get recoveryPageUpdateRemainingDescription => '请贴任意一张尚未更新的卡片。';

  @override
  String get recoveryPageUpdateFirstTitle => '更新第一张卡片';

  @override
  String get recoveryPageUpdateFirstDescription => '再次扫描第一张卡片，写入并激活它的新分片。';

  @override
  String get recoveryPageUpdateSecondTitle => '更新第二张卡片';

  @override
  String get recoveryPageUpdateSecondDescription => '再次扫描第二张卡片，写入并激活它的新分片。';

  @override
  String get recoveryPageUpdateThirdTitle => '更新最后一张卡';

  @override
  String get recoveryPageUpdateThirdDescription => '请贴最后一张尚未更新的卡片。';

  @override
  String get recoveryPageImportReplacementTitle => '添加新卡';

  @override
  String get recoveryPageImportReplacementDescription => '请贴一张空白替换卡，完成补卡。';

  @override
  String get recoveryPageSecondTouchNote => '请保持贴卡，直至更新完成。';

  @override
  String get recoveryPageDone => '钱包已可正常使用。';

  @override
  String get recoveryPageOverview => '本次恢复共需 4 次贴卡。第二张卡会在读取后立即完成更新，随后再更新其余两张卡。';

  @override
  String get recoveryPageReplaceOverview =>
      '本次补卡由两张卡免密码授权，更新这两张卡后写入一张空白替换卡；替换卡密码单独配置。';

  @override
  String get recoveryPageClose => '关闭';

  @override
  String get recoveryPageSkipThirdCard => '跳过，完成恢复';

  @override
  String get recoveryPageSkipThirdCardTitle => '确认暂不更新第三张卡？';

  @override
  String get recoveryPageSkipThirdCardWarning =>
      '可以只用两张卡完成恢复。第三张卡会保留旧版本，之后不能再补刷加入当前钱包；如果找回，请将其视为失效卡并进行替换或重置。';

  @override
  String get recoveryPageSkipThirdCardConfirm => '跳过并完成恢复';

  @override
  String get recoveryPageBlankRecoveryCard =>
      '检测到空白卡。当前恢复步骤需要扫描原钱包中的正常卡片，请更换卡片后重试。';

  @override
  String get recoveryPageBlankReplacementRequired => '请刷新的空白卡片。';

  @override
  String get cardPinSheetTitle => '请输入卡片密码';

  @override
  String get cardPinSheetDescription => '验证后继续当前操作，保护钱包安全';

  @override
  String get cardPinSheetLocalVerification => '密码仅在卡片本地验证';

  @override
  String get cardPinSheetAttemptWarning => '连续输错 5 次，卡片将被临时锁定';

  @override
  String get cardPinSheetConfirm => '确认并继续';

  @override
  String get selectLanguage => '语言';

  @override
  String get welcomeBrandName => 'Qwold';

  @override
  String get welcomeBrandEnglish => 'Qwold';

  @override
  String get welcomeTitle => '让资产真正属于你';

  @override
  String get welcomeDescription => '三卡分片 · 本地加密 · 无私钥暴露';

  @override
  String get welcomeSecurityNote => '密钥只在卡片中生成';

  @override
  String get welcomeCreateTitle => '创建新钱包';

  @override
  String get welcomeRecoverTitle => '恢复已有钱包';

  @override
  String get welcomeRecoverDescription => '使用两张钱包卡恢复 App 数据';

  @override
  String get welcomeReplaceTitle => '重置钱包卡';

  @override
  String get welcomeReplaceDescription => '清除创建中断的卡片并恢复为空白卡';

  @override
  String cardPinErrorIncorrectWithRemaining(int retries) {
    return '卡片密码错误，还可尝试 $retries 次。';
  }

  @override
  String get cardPinErrorBlocked => '此卡已冻结，请先解冻后再试。';

  @override
  String get cardNotPending => '这张卡已经完成更新，请扫描尚未更新的钱包卡。';

  @override
  String get recoveryWrongCardStepThree =>
      '这张卡已在第 1 步扫描过。第 3 步请扫描另外两张钱包卡中的任意一张。';

  @override
  String get recoveryWrongCardStepFour =>
      '这张卡已在第 3 步完成更新。第 4 步请扫描另外两张尚未更新的钱包卡中的任意一张。';

  @override
  String get recoveryWrongCardFinalStep => '这张卡已经完成更新。最后一步请扫描唯一一张尚未更新的钱包卡。';

  @override
  String get recoveryWrongCardTip => '请更换另一张卡重试';

  @override
  String get recoveryPageSuccess => '恢复成功';

  @override
  String get recoveryProtocol => '安全恢复协议';

  @override
  String get recoveryPhaseRead => '读取卡片';

  @override
  String get recoveryPhasePassword => '设置密码';

  @override
  String get recoveryPhaseRestore => '恢复钱包';

  @override
  String get recoveryPhaseUpdate => '更新卡片';

  @override
  String get recoveryPhaseFinish => '最后一张';

  @override
  String get recoveryReadyToScan => '等待刷卡';

  @override
  String get recoveryKeepCardStill => '请保持卡片贴近手机';

  @override
  String get recoveryPasswordAction => '确认新密码';

  @override
  String get recoveryFirstCardDescription => '将任意一张原钱包卡贴近手机背面。';

  @override
  String get recoverySecondCardDescription => '请贴同一钱包的另一张卡，完成恢复授权。';

  @override
  String get recoverySecurityCaption => '两张原钱包卡共同授权，无需旧密码。';

  @override
  String get recoveryCardUpdatedCaption => '请保持贴卡，直到更新完成。';

  @override
  String get recoveryCompleteTitle => '钱包已恢复';

  @override
  String recoveryNextStep(String step) {
    return '下一步：$step';
  }

  @override
  String get recoveryPasswordMismatch => '两次输入的密码不一致。';

  @override
  String get recoveryRetry => '重新刷卡';

  @override
  String get recoveryLocalPasswordNote => '新密码将在后续刷卡更新时写入卡片。';

  @override
  String get recoveryActionFailed => '未能完成此步骤，请重试。';

  @override
  String get recoveryBackgroundFailed =>
      '卡片恢复已成功，但后台钱包初始化失败。请重试以完成钱包数据保存，无需重新刷卡。';

  @override
  String get recoveryBackgroundRetry => '重试初始化';

  @override
  String get creationBackgroundFailed =>
      '三张卡片创建已成功，但后台钱包初始化失败。请重试以完成钱包数据保存，无需重新刷卡。';

  @override
  String get creationPasswordNote => '此密码用于保护三张卡片，请妥善牢记。';

  @override
  String get creationPasswordAction => '保存密码并刷卡';

  @override
  String get creationPasswordFailed => '密码设置失败，请重试。';

  @override
  String get creationEyebrow => '安全创建';

  @override
  String get creationPhasePassword => '密码';

  @override
  String creationPhaseCard(int number) {
    return '卡片 $number';
  }

  @override
  String get creationCardReady => '已完成';

  @override
  String get creationCardCurrent => '待设置';

  @override
  String get creationCardWaiting => '空白卡';

  @override
  String get creationPrepareCards => '开始前，请准备好三张空白卡片。';

  @override
  String creationScanAction(int number) {
    return '刷卡片 $number';
  }

  @override
  String get creationNextCard => '请收好已完成的卡片，换下一张空白卡。';

  @override
  String get creationFinishAction => '进入钱包';

  @override
  String get creationExitTitle => '离开创建流程？';

  @override
  String get creationExitDescription => '钱包尚未完成设置，请保留全部三张卡片，完成创建后再使用。';

  @override
  String get creationStay => '继续创建';

  @override
  String get creationLeave => '离开创建';
}

/// The translations for Chinese, as used in China (`zh_CN`).
class AppLocalizationsZhCn extends AppLocalizationsZh {
  AppLocalizationsZhCn() : super('zh_CN');
}

/// The translations for Chinese, as used in Taiwan (`zh_TW`).
class AppLocalizationsZhTw extends AppLocalizationsZh {
  AppLocalizationsZhTw() : super('zh_TW');

  @override
  String get nfcCommunicationInterrupted => 'NFC 通訊中斷，請將卡片緊貼手機並保持不動後重試。';

  @override
  String get nfcScanSheetTitle => '準備掃描';

  @override
  String get nfcScanSheetCancel => '取消';

  @override
  String recoveryPageScanHint(int current, String title, String description) {
    return '第 $current/5 步\n$title\n$description';
  }

  @override
  String createPageScanHint(int current, String title, String description) {
    return '第 $current/3 步\n$title\n$description';
  }

  @override
  String get appTitle => 'Qwold';

  @override
  String get createWallet => '建立錢包';

  @override
  String get recoverWallet => '恢復錢包';

  @override
  String get language => '語言';

  @override
  String get english => '英文';

  @override
  String get simplifiedChinese => '簡體中文';

  @override
  String get traditionalChinese => '繁體中文';

  @override
  String get languagePageChooseTitle => '選擇語言';

  @override
  String get languagePageChooseDesc => '您可以隨時在設定中變更語言。';

  @override
  String get languageOptionEnglish => '英文';

  @override
  String get languageOptionSimplifiedChinese => '簡體中文';

  @override
  String get languageOptionTraditionalChinese => '繁體中文';

  @override
  String get languagePagePrivacyTitle => '安全與隱私';

  @override
  String get languagePagePrivacyDesc => '語言偏好僅儲存在本機，不會被分享。';

  @override
  String get walletSettings => '錢包設定';

  @override
  String get settingsPageSubtitle => '管理您的錢包和應用設定';

  @override
  String get settingsWalletSecurity => '錢包與安全';

  @override
  String get settingsChangeWalletPassword => '修改卡片密碼';

  @override
  String get settingsUnblockCardPin => '解凍卡片';

  @override
  String get settingsResetCard => '重置錢包卡';

  @override
  String get settingsRecoverLostCard => '遺失卡片還原';

  @override
  String get settingsSupport => '支持';

  @override
  String get settingsFaq => '常見問題';

  @override
  String get settingsTermsOfService => '服務條款';

  @override
  String get settingsVersion => '版本';

  @override
  String get startupFailed => '無法載入錢包資料。';

  @override
  String get retry => '重試';

  @override
  String get privacyAndTerms => '隱私政策與服務條款';

  @override
  String get acceptAndContinue => '同意並繼續';

  @override
  String get wallet => '錢包';

  @override
  String get walletDataReady => '錢包資料已就緒。';

  @override
  String get setCardPin => '設定卡片密碼';

  @override
  String get pinSetupDescription => '請輸入 6 至 16 位任意字符密碼，同一密碼將寫入三張錢包卡。';

  @override
  String get cardPin => '卡片密碼';

  @override
  String get confirmCardPin => '確認卡片密碼';

  @override
  String get pinMismatch => '兩次輸入的密碼不一致。';

  @override
  String get pinFormatError => '密碼必須為 6 至 16 位字符。';

  @override
  String get pinStoredOnCardOnly => '密碼僅在您的錢包卡本機儲存。';

  @override
  String get continueLabel => '繼續';

  @override
  String get walletSetupComplete => '錢包卡已準備好';

  @override
  String get holdCardNearPhone => '請將指定卡片貼近手機，直到操作結束。';

  @override
  String get scanCard => '掃描卡片';

  @override
  String get waitingForCard => '等待卡片';

  @override
  String scanWalletCard(int cardNumber) {
    return '掃描錢包卡 $cardNumber';
  }

  @override
  String updateCard(int cardNumber) {
    return '更新錢包卡 $cardNumber';
  }

  @override
  String get nfcUnavailable => '此手機不支援 NFC。';

  @override
  String get nfcDisabled => '請開啟 NFC 後重試。';

  @override
  String get nfcCancelled => '已取消掃描卡片。';

  @override
  String get nfcTimeout => '掃描逾時，未偵測到卡片。';

  @override
  String get duplicateCard => '此卡已在前面的步驟使用過，請更換另一張卡繼續。';

  @override
  String get wrongWalletCard => '這張卡不屬於目前錢包，請換用目前錢包的卡片重試。';

  @override
  String get unsupportedCardVersion => '不支援此卡片版本。';

  @override
  String get abnormalCard => '卡片狀態異常。';

  @override
  String get pinIncorrect => '卡片密碼錯誤。';

  @override
  String get pinBlocked => '此卡已鎖定，請先解鎖後繼續。';

  @override
  String get cardWritingPending => '目前版本尚未啟用寫卡，卡片資料未發生變更。';

  @override
  String get createWithThreeCards => '用 3 張卡建立錢包';

  @override
  String get createSecureWallet => '建立您的安全錢包';

  @override
  String get createSecureWalletDescription => '使用只有您知道的密碼保護每一次錢包操作。';

  @override
  String get pinSetupTitle => '設定卡片密碼';

  @override
  String get pinSetupShortDescription => '請輸入 6 至 16 位可打印字符，三張卡使用同一個密碼。';

  @override
  String get recoveryPinShortDescription => '恢復前請輸入此錢包三張卡共用的密碼。';

  @override
  String stepCounter(int current, int total) {
    return '第 $current/$total 步';
  }

  @override
  String totalCardScans(int count) {
    return '共 $count 次貼卡';
  }

  @override
  String scanStep(int cardNumber) {
    return '掃描第 $cardNumber 張卡';
  }

  @override
  String get initializeFirstCard => '初始化第 1 張卡';

  @override
  String get initializeFirstCardDescription => '掃描第一張空白卡並保持貼住手機，它將在卡內建立錢包金鑰。';

  @override
  String get prepareSecondCard => '準備第 2 張卡';

  @override
  String get prepareSecondCardDescription => '掃描另一張空白卡，它會成為本錢包的第 2 張卡。';

  @override
  String get prepareThirdCard => '準備第 3 張卡';

  @override
  String get prepareThirdCardDescription => '掃描第三張空白卡，完成三卡錢包建立。';

  @override
  String readRecoveryCard(int cardNumber) {
    return '讀取恢復卡 $cardNumber';
  }

  @override
  String get readRecoveryCardDescription => '掃描一張不同的錢包卡並保持貼住手機，直到讀取完成。';

  @override
  String rotateRecoveryCard(int cardNumber) {
    return '更新錢包卡 $cardNumber';
  }

  @override
  String get rotateRecoveryCardDescription => '掃描指定卡片，寫入更新後的恢復資料。';

  @override
  String get blankCardNote => '本步驟必須使用空白卡，已寫入錢包資料的卡會被拒絕。';

  @override
  String get creationOverview => '依序使用三張空白 NFC 卡。第 1 張卡建立錢包金鑰，第 2、3 張卡寫入備份分片。';

  @override
  String get recoveryOverview => '共需 4 次貼卡：讀取第一張卡，讀取並同時更新第二張卡，再更新其餘兩張卡。';

  @override
  String get keepCardStill => '請保持卡片不動，直到操作完成';

  @override
  String createStepCounter(int current) {
    return '第 $current/3 步';
  }

  @override
  String createScanStep(int current) {
    return '掃描第 $current/3 步';
  }

  @override
  String get savingWalletTitle => '正在儲存錢包';

  @override
  String get savingWalletDescription => '三張卡已經準備完成，App 正在把錢包資訊儲存到本機。';

  @override
  String get creationDoneDescription => '三張卡片已完成設定，請分開妥善保管。';

  @override
  String get creationDoneButton => '完成';

  @override
  String get loadingLabel => '載入中';

  @override
  String createOperationError(String message) {
    return '操作失敗：$message';
  }

  @override
  String get createPageTitle => '建立錢包';

  @override
  String get createPageSecureTitle => '創建你的安全錢包';

  @override
  String get createPageSecureDescription => '通過 3 張 NFC 卡分片守護錢包密鑰。';

  @override
  String get createPagePinTitle => '設定密碼';

  @override
  String get createPagePinDescription => '三張卡片，共用一個錢包密碼。';

  @override
  String get createPagePinStorage => '密碼僅存儲在你的卡片中';

  @override
  String get createPageDoneTitle => '錢包卡片已就緒';

  @override
  String get createPageStep1Title => '設定卡片 1';

  @override
  String get createPageStep1Description => '將第一張空白卡貼近手機，保持至完成。';

  @override
  String get createPageStep2Title => '設定卡片 2';

  @override
  String get createPageStep2Description => '換一張空白卡，貼近手機並保持至完成。';

  @override
  String get createPageStep3Title => '設定卡片 3';

  @override
  String get createPageStep3Description => '使用最後一張空白卡，完成錢包建立。';

  @override
  String get createPageBlankNote => '本步骤必须使用空白卡。已經寫入錢包資料的卡會被拒绝。';

  @override
  String get createPageOverview =>
      '本次創建需要 3 次 NFC 貼卡：按順序使用三張空白卡。第 1 張卡創建錢包密鑰，第 2、3 張卡寫入錢包分片。';

  @override
  String get recoveryPageTitle => '恢復錢包';

  @override
  String recoveryPageStepCounter(int current) {
    return '第 $current/5 步';
  }

  @override
  String get recoveryPageDoneShort => '恢復完成';

  @override
  String get recoveryPagePinTitle => '設定密碼';

  @override
  String get recoveryPagePinDescription => '設定新的卡片密碼，無需原密碼。';

  @override
  String get recoveryPageEnterPin => '輸入密碼';

  @override
  String recoveryPageScanCardTitle(int cardNumber) {
    return '掃描卡片 $cardNumber';
  }

  @override
  String recoveryPageReadCardDescription(int cardNumber) {
    return '將第 $cardNumber 張卡貼近手機背面。';
  }

  @override
  String recoveryPageScanStep(int current) {
    return '掃描第 $current/5 步';
  }

  @override
  String get recoveryPageCurrentCard => '當前卡片';

  @override
  String get recoveryPageAvailableCard => '可選卡片';

  @override
  String get recoveryPageNewCard => '新卡片';

  @override
  String get recoveryPageUpdateRemainingTitle => '更新卡片';

  @override
  String get recoveryPageUpdateRemainingDescription => '請感應任意一張尚未更新的卡片。';

  @override
  String get recoveryPageUpdateFirstTitle => '更新第一張卡片';

  @override
  String get recoveryPageUpdateFirstDescription => '再次掃描第一張卡片，寫入並啟用它的新分片。';

  @override
  String get recoveryPageUpdateSecondTitle => '更新第二張卡片';

  @override
  String get recoveryPageUpdateSecondDescription => '再次掃描第二張卡片，寫入並啟用它的新分片。';

  @override
  String get recoveryPageUpdateThirdTitle => '更新最後一張卡';

  @override
  String get recoveryPageUpdateThirdDescription => '請感應最後一張尚未更新的卡片。';

  @override
  String get recoveryPageImportReplacementTitle => '新增卡片';

  @override
  String get recoveryPageImportReplacementDescription => '請感應一張空白替換卡，完成補卡。';

  @override
  String get recoveryPageSecondTouchNote => '請保持感應，直至更新完成。';

  @override
  String get recoveryPageDone => '錢包已可正常使用。';

  @override
  String get recoveryPageOverview => '本次恢復共需 4 次貼卡。第二張卡會在讀取後立即完成更新，隨後再更新其餘兩張卡。';

  @override
  String get recoveryPageReplaceOverview =>
      '本次補卡由兩張卡免密碼授權，更新這兩張卡後寫入一張空白替換卡；替換卡密碼單獨配置。';

  @override
  String get recoveryPageClose => '關閉';

  @override
  String get recoveryPageSkipThirdCard => '跳過，完成恢復';

  @override
  String get recoveryPageSkipThirdCardTitle => '確認暫不更新第三張卡？';

  @override
  String get recoveryPageSkipThirdCardWarning =>
      '可以只用兩張卡完成恢復。第三張卡會保留舊版本，之後不能再補刷加入目前錢包；如果找回，請將其視為失效卡並進行替換或重置。';

  @override
  String get recoveryPageSkipThirdCardConfirm => '跳過並完成恢復';

  @override
  String get recoveryPageBlankRecoveryCard =>
      '偵測到空白卡。目前的還原步驟需要掃描原錢包中的正常卡片，請更換卡片後再試。';

  @override
  String get recoveryPageBlankReplacementRequired => '請重新整理的空白卡片。';

  @override
  String get cardPinSheetTitle => '請輸入卡片密碼';

  @override
  String get cardPinSheetDescription => '驗證後繼續當前操作，保護錢包安全';

  @override
  String get cardPinSheetLocalVerification => '密碼僅在卡片本地驗證';

  @override
  String get cardPinSheetAttemptWarning => '連續輸錯 5 次，卡片將被臨時鎖定';

  @override
  String get cardPinSheetConfirm => '確認並繼續';

  @override
  String get selectLanguage => '語言';

  @override
  String get welcomeBrandName => 'Qwold';

  @override
  String get welcomeBrandEnglish => 'Qwold';

  @override
  String get welcomeTitle => '讓資產真正屬於你';

  @override
  String get welcomeDescription => '三卡分片 · 本地加密 · 無私鑰暴露';

  @override
  String get welcomeSecurityNote => '密鑰只在卡片中生成';

  @override
  String get welcomeCreateTitle => '創建新錢包';

  @override
  String get welcomeRecoverTitle => '恢復已有錢包';

  @override
  String get welcomeRecoverDescription => '使用兩張錢包卡恢復 App 資料';

  @override
  String get welcomeReplaceTitle => '重置錢包卡';

  @override
  String get welcomeReplaceDescription => '清除創建中斷的卡片並恢復為空白卡';

  @override
  String cardPinErrorIncorrectWithRemaining(int retries) {
    return '卡片密碼錯誤，還可嘗試 $retries 次。';
  }

  @override
  String get cardPinErrorBlocked => '此卡已凍結，請先解凍後再試。';

  @override
  String get cardNotPending => '此卡已完成更新，請掃描尚未更新的錢包卡。';

  @override
  String get recoveryWrongCardStepThree =>
      '此卡已在第 1 步掃描過。第 3 步請掃描另外兩張錢包卡中的任意一張。';

  @override
  String get recoveryWrongCardStepFour =>
      '此卡已在第 3 步完成更新。第 4 步請掃描另外兩張尚未更新的錢包卡中的任意一張。';

  @override
  String get recoveryWrongCardFinalStep => '此卡已完成更新。最後一步請掃描唯一一張尚未更新的錢包卡。';

  @override
  String get recoveryWrongCardTip => '卡片不符合目前步驟，請依提示更換';

  @override
  String get recoveryPageSuccess => '恢復成功';

  @override
  String get recoveryProtocol => '安全恢復協定';

  @override
  String get recoveryPhaseRead => '讀取卡片';

  @override
  String get recoveryPhasePassword => '設定密碼';

  @override
  String get recoveryPhaseRestore => '恢復錢包';

  @override
  String get recoveryPhaseUpdate => '更新卡片';

  @override
  String get recoveryPhaseFinish => '最後一張';

  @override
  String get recoveryReadyToScan => '等待感應卡片';

  @override
  String get recoveryKeepCardStill => '請保持卡片貼近手機';

  @override
  String get recoveryPasswordAction => '確認新密碼';

  @override
  String get recoveryFirstCardDescription => '將任意一張原錢包卡貼近手機背面。';

  @override
  String get recoverySecondCardDescription => '請感應同一錢包的另一張卡，完成恢復授權。';

  @override
  String get recoverySecurityCaption => '兩張原錢包卡共同授權，無需舊密碼。';

  @override
  String get recoveryCardUpdatedCaption => '請保持感應，直到更新完成。';

  @override
  String get recoveryCompleteTitle => '錢包已恢復';

  @override
  String recoveryNextStep(String step) {
    return '下一步：$step';
  }

  @override
  String get recoveryPasswordMismatch => '兩次輸入的密碼不一致。';

  @override
  String get recoveryRetry => '重新感應卡片';

  @override
  String get recoveryLocalPasswordNote => '新密碼將在後續感應更新時寫入卡片。';

  @override
  String get recoveryActionFailed => '未能完成此步驟，請重試。';

  @override
  String get recoveryBackgroundFailed =>
      '卡片恢復已成功，但背景錢包初始化失敗。請重試以完成錢包資料儲存，無需重新感應卡片。';

  @override
  String get recoveryBackgroundRetry => '重試初始化';

  @override
  String get creationBackgroundFailed =>
      '三張卡片建立已成功，但背景錢包初始化失敗。請重試以完成錢包資料儲存，無需重新感應卡片。';

  @override
  String get creationPasswordNote => '此密碼用於保護三張卡片，請妥善牢記。';

  @override
  String get creationPasswordAction => '儲存密碼並刷卡';

  @override
  String get creationPasswordFailed => '密碼設定失敗，請重試。';

  @override
  String get creationEyebrow => '安全建立';

  @override
  String get creationPhasePassword => '密碼';

  @override
  String creationPhaseCard(int number) {
    return '卡片 $number';
  }

  @override
  String get creationCardReady => '已完成';

  @override
  String get creationCardCurrent => '待設定';

  @override
  String get creationCardWaiting => '空白卡';

  @override
  String get creationPrepareCards => '開始前，請準備好三張空白卡片。';

  @override
  String creationScanAction(int number) {
    return '刷卡片 $number';
  }

  @override
  String get creationNextCard => '請收好已完成的卡片，換下一張空白卡。';

  @override
  String get creationFinishAction => '進入錢包';

  @override
  String get creationExitTitle => '離開建立流程？';

  @override
  String get creationExitDescription => '錢包尚未完成設定，請保留全部三張卡片，完成建立後再使用。';

  @override
  String get creationStay => '繼續建立';

  @override
  String get creationLeave => '離開建立';
}
