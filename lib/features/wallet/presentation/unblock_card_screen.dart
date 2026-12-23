import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/apdu.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/nfc_scan_bottom_sheet.dart';
import 'package:qwold/shared/widgets/wallet_card_pin_sheet.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:qwold/shared/widgets/wallet_top_tip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class UnblockCardScreen extends ConsumerStatefulWidget {
  const UnblockCardScreen({super.key});

  @override
  ConsumerState<UnblockCardScreen> createState() => _UnblockCardScreenState();
}

class _UnblockCardScreenState extends ConsumerState<UnblockCardScreen> {
  bool get _dark => ref.read(appThemeProvider) == AppThemeChoice.dark;
  Color get _background =>
      _dark ? const Color(0xFF0B0B0B) : const Color(0xFFF4F4F4);
  Color get _surface => _dark ? const Color(0xFF181818) : Colors.white;
  Color get _line => _dark ? const Color(0xFF292929) : const Color(0xFFE3E3E3);
  Color get _primary => _dark ? const Color(0xFFF5F5F5) : Colors.black;
  Color get _secondary =>
      _dark ? const Color(0xFFA4A4A4) : const Color(0xFF525252);
  Color get _incompleteStep => _dark ? const Color(0xFFB8B8B8) : _secondary;
  Color get _accent => _dark ? _primary : const Color(0xFF000000);
  Color get _onAccent => _dark ? _background : Colors.white;
  int _step = 1;
  UnblockChallenge? _challenge;
  Uint8List? _authorization;

  @override
  Widget build(BuildContext context) {
    ref.watch(appThemeProvider);
    final complete = _step >= 4;
    final title = switch (_step) {
      1 => walletText(
        context,
        zh: '请先贴被冻结的卡片。',
        en: 'First, tap the blocked card.',
        zhTw: '請先貼被凍結的卡片。',
      ),
      2 => walletText(
        context,
        zh: '输入密码，然后贴同钱包的另一张正常卡。',
        en: 'Enter your password, then tap another card from this wallet.',
        zhTw: '輸入密碼，然後貼同錢包的另一張正常卡。',
      ),
      3 => walletText(
        context,
        zh: '请再次贴被冻结的卡片完成解冻。',
        en: 'Tap the blocked card again to finish unblocking.',
        zhTw: '請再次貼被凍結的卡片完成解凍。',
      ),
      _ => walletText(
        context,
        zh: '卡片已成功解冻。',
        en: 'Card unblocked successfully.',
        zhTw: '卡片已成功解凍。',
      ),
    };
    final description = switch (_step) {
      1 => walletText(
        context,
        zh: '读取冻结卡片中的安全解冻凭证。',
        en: 'Read the secure unblocking credential from the blocked card.',
        zhTw: '讀取凍結卡片中的安全解凍憑證。',
      ),
      2 => walletText(
        context,
        zh: '输入卡片密码，再扫描同一钱包的另一张正常卡，授权本次解冻。',
        en: 'Enter the card password, then scan another active card from the same wallet to authorize unblocking.',
        zhTw: '輸入卡片密碼，再掃描同一錢包的另一張正常卡，授權本次解凍。',
      ),
      3 => walletText(
        context,
        zh: '再次扫描冻结卡片，写入授权并恢复卡片使用。',
        en: 'Scan the blocked card again to write the authorization and restore it.',
        zhTw: '再次掃描凍結卡片，寫入授權並恢復卡片使用。',
      ),
      _ => walletText(
        context,
        zh: '此卡已恢复，可继续用于安全钱包操作。',
        en: 'This card is restored and ready for secure wallet operations.',
        zhTw: '此卡已恢復，可繼續用於安全錢包操作。',
      ),
    };
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (_dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: _background,
            systemNavigationBarIconBrightness: _dark
                ? Brightness.light
                : Brightness.dark,
          ),
      child: WalletPageScaffold(
        topBar: WalletTopBar(
          title: AppLocalizations.of(context).settingsUnblockCardPin,
          onBack: () => Navigator.of(context).pop(),
          backgroundColor: _background,
          titleColor: _primary,
          navigationIconColor: _secondary,
        ),
        backgroundColor: _background,
        bottomBar: SafeArea(
          minimum: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: _actionButton(
            key: const Key('unblockCardActionButton'),
            label: switch (_step) {
              1 => walletText(
                context,
                zh: '扫描冻结卡片',
                en: 'Scan blocked card',
                zhTw: '掃描凍結卡片',
              ),
              2 => walletText(
                context,
                zh: '输入密码并授权',
                en: 'Enter password and authorize',
                zhTw: '輸入密碼並授權',
              ),
              3 => walletText(
                context,
                zh: '再次扫描冻结卡片',
                en: 'Scan blocked card again',
                zhTw: '再次掃描凍結卡片',
              ),
              _ => MaterialLocalizations.of(context).okButtonLabel,
            },
            onPressed: complete ? () => Navigator.of(context).pop() : _continue,
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: Column(
            children: [
              _progress(context, complete),
              const SizedBox(height: 42),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.94, end: 1),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                builder: (context, value, child) =>
                    Transform.scale(scale: value, child: child),
                child: _hero(complete),
              ),
              const SizedBox(height: 28),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _primary,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                description,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _secondary,
                  fontSize: 14,
                  height: 20 / 14,
                ),
              ),
              const SizedBox(height: 30),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: _surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: _accent,
                      radius: 19,
                      child: Icon(
                        complete ? Icons.check : Icons.security,
                        color: _onAccent,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        complete
                            ? walletText(
                                context,
                                zh: '卡片冻结状态已安全清除。',
                                en: 'The card blocked state has been cleared securely.',
                                zhTw: '卡片凍結狀態已安全清除。',
                              )
                            : walletText(
                                context,
                                zh: '密码和解冻授权仅在钱包卡片本地验证。',
                                en: 'The password and unblocking authorization are verified locally on wallet cards.',
                                zhTw: '密碼和解凍授權僅在錢包卡片本地驗證。',
                              ),
                        style: TextStyle(
                          color: _secondary,
                          fontSize: 13,
                          height: 18 / 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progress(BuildContext context, bool complete) => Column(
    children: [
      Row(
        children: [
          Text(
            complete
                ? walletText(
                    context,
                    zh: '解冻完成',
                    en: 'Unblocking complete',
                    zhTw: '解凍完成',
                  )
                : walletText(
                    context,
                    zh: '第 $_step/3 步',
                    en: 'Step $_step of 3',
                    zhTw: '第 $_step/3 步',
                  ),
            style: TextStyle(
              color: _primary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          Text(
            walletText(
              context,
              zh: '共 3 次贴卡',
              en: '3 card taps',
              zhTw: '共 3 次貼卡',
            ),
            style: TextStyle(color: _secondary, fontSize: 12),
          ),
        ],
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          for (var i = 1; i <= 3; i++) ...[
            CircleAvatar(
              radius: 17,
              backgroundColor: complete || i <= _step ? _accent : _surface,
              child: complete || i < _step
                  ? Icon(Icons.check, color: _onAccent, size: 19)
                  : Text(
                      '$i',
                      style: TextStyle(
                        color: i <= _step ? _onAccent : _incompleteStep,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
            if (i < 3)
              Expanded(
                child: Container(
                  height: 3,
                  color: complete || i < _step ? _accent : _line,
                ),
              ),
          ],
        ],
      ),
    ],
  );

  Widget _actionButton({
    Key? key,
    required String label,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton(
        key: key,
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: _dark ? _surface : _accent,
          foregroundColor: _dark ? _primary : Colors.white,
          side: BorderSide(color: _line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _hero(bool complete) => SizedBox(
    width: 132,
    height: 132,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 132,
          height: 132,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _surface,
            border: Border.all(color: complete ? _primary : _line, width: 2),
          ),
        ),
        Icon(Icons.security, size: 82, color: complete ? _primary : _secondary),
        Icon(
          complete ? Icons.check : Icons.lock,
          size: 36,
          color: complete ? _background : _primary,
        ),
      ],
    ),
  );

  Future<void> _continue() async {
    if (_step == 1) {
      final result = await _scan(
        hint: walletText(
          context,
          zh: '请将被冻结的卡片贴在手机背面。',
          en: 'Hold the blocked card against the back of the phone.',
          zhTw: '請將被凍結的卡片貼在手機背面。',
        ),
        operation: (client) async =>
            _challenge = await client.getUnblockChallenge(),
      );
      if (result) setState(() => _step = 2);
    } else if (_step == 2) {
      final pin = await showWalletCardPinSheet(context);
      if (pin == null || !mounted) return;
      final result = await _scan(
        hint: walletText(
          context,
          zh: '请将同钱包的另一张正常卡贴在手机背面。',
          en: 'Hold another active card from this wallet against the back of the phone.',
          zhTw: '請將同錢包的另一張正常卡貼在手機背面。',
        ),
        operation: (client) async {
          await client.verifyPin(pin);
          _authorization = await client.authorizeUnblock(_challenge!);
        },
      );
      if (result) setState(() => _step = 3);
    } else if (_step == 3) {
      final result = await _scan(
        hint: walletText(
          context,
          zh: '请再次贴被冻结的卡片。',
          en: 'Hold the blocked card against the phone again.',
          zhTw: '請再次貼被凍結的卡片。',
        ),
        operation: (client) async {
          await client.unblockPin(_challenge!, _authorization!);
        },
      );
      if (result) setState(() => _step = 4);
    }
  }

  Future<bool> _scan({
    required String hint,
    required Future<void> Function(SingleNonceCardClient) operation,
  }) async {
    Object? failure;
    var cancelled = false;
    SingleNonceCardClient? active;
    final scanStarted = await showNfcScanBottomSheet(
      context: context,
      title: AppLocalizations.of(context).settingsUnblockCardPin,
      hint: hint,
      cancelLabel: walletText(context, zh: '取消', en: 'Cancel', zhTw: '取消'),
      operationSucceeded: () => failure == null && !cancelled,
      onCancel: () async {
        cancelled = true;
        await active?.close();
      },
      operation: (detected) async {
        if (cancelled) return;
        final client = SingleNonceCardClient(
          ref.read(walletNfcPlatformProvider),
        );
        active = client;
        try {
          await client.connectAndSelect(onCardDetected: detected);
          await operation(client);
        } catch (error) {
          failure = error;
        } finally {
          await client.close();
          active = null;
        }
      },
    );
    if (!scanStarted || !mounted || cancelled) return false;
    if (failure == null) return true;
    if (isUnblockCardScanDismissal(failure)) {
      return false;
    }
    var message = walletText(
      context,
      zh: '解冻操作失败，请重试。',
      en: 'Failed to unblock the card. Please try again.',
      zhTw: '解凍操作失敗，請重試。',
    );
    if (failure is CardStatusException) {
      final status = (failure! as CardStatusException).statusWord;
      final l10n = AppLocalizations.of(context);
      if (status.startsWith('63C')) {
        final retries = int.tryParse(status.substring(3), radix: 16) ?? 0;
        message = l10n.cardPinErrorIncorrectWithRemaining(retries);
      } else if (status == '6983') {
        message = l10n.cardPinErrorBlocked;
      } else if (status == '6A82') {
        message = walletText(
          context,
          zh: '检测到空白卡，卡片中没有钱包应用。请扫描被冻结的钱包卡。',
          en: 'Blank card detected. Scan the blocked wallet card.',
          zhTw: '偵測到空白卡，卡片中沒有錢包應用程式。請掃描被凍結的錢包卡。',
        );
      } else if (status == '6986') {
        message = walletText(
          context,
          zh: '此卡未被冻结或当前状态不支持解冻，请扫描被冻结的钱包卡。',
          en: 'This card is not blocked or cannot be unblocked. Scan the blocked wallet card.',
          zhTw: '此卡未被凍結或目前狀態不支援解凍，請掃描被凍結的錢包卡。',
        );
      } else if (status == '6989' || (_step == 3 && status == '6982')) {
        message = walletText(
          context,
          zh: '卡片的解冻授权数据不一致，请先通过钱包恢复或补卡流程重新配置卡片。',
          en: 'The unblocking authorization does not match. Reconfigure the card through wallet recovery or replacement.',
          zhTw: '卡片的解凍授權資料不一致，請先透過錢包還原或補卡流程重新設定卡片。',
        );
      } else {
        message = failure.toString();
      }
    }
    WalletTopTip.showError(
      context,
      message,
      duration: const Duration(seconds: 3),
    );
    return false;
  }

  @override
  void dispose() {
    _authorization?.fillRange(0, _authorization!.length, 0);
    super.dispose();
  }
}

bool isUnblockCardScanDismissal(Object? failure) =>
    isWalletNfcUserCancellation(failure) ||
    failure is PlatformException && failure.code == 'NFC_TIMEOUT';
