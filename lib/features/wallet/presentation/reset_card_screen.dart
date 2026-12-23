import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:qwold/features/wallet/presentation/reset_card_success_screen.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/nfc_scan_bottom_sheet.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:qwold/shared/widgets/wallet_card_pin_sheet.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ResetCardScreen extends ConsumerStatefulWidget {
  const ResetCardScreen({super.key, this.cardClientFactory});

  final SingleNonceCardClientFactory? cardClientFactory;

  @override
  ConsumerState<ResetCardScreen> createState() => _ResetCardScreenState();
}

class _ResetCardScreenState extends ConsumerState<ResetCardScreen> {
  @override
  Widget build(BuildContext context) => CardFlowThemeScope(
    child: Builder(builder: (context) => _buildPage(context)),
  );

  Widget _buildPage(
    BuildContext context,
  ) => AnnotatedRegion<SystemUiOverlayStyle>(
    value:
        (recoveryLight(context)
                ? SystemUiOverlayStyle.dark
                : SystemUiOverlayStyle.light)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: recoveryColor(context, 0xFF0B0B0B),
              systemNavigationBarIconBrightness: recoveryLight(context)
                  ? Brightness.dark
                  : Brightness.light,
            ),
    child: WalletPageScaffold(
      topBar: WalletTopBar(
        backgroundColor: recoveryColor(context, 0xFF0B0B0B),
        titleColor: recoveryColor(context, 0xFFF5F5F5),
        navigationIconColor: recoveryColor(context, 0xFFA4A4A4),
        title: walletText(
          context,
          zh: '重置钱包卡',
          en: 'Reset Wallet Card',
          zhTw: '重置錢包卡',
        ),
        onBack: () => Navigator.of(context).pop(),
      ),
      backgroundColor: recoveryColor(context, 0xFF0B0B0B),
      bottomBar: SafeArea(
        minimum: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: _actionButton(
          context,
          key: const Key('resetCardActionButton'),
          onPressed: () => _showConfirmDialog(context),
          label: walletText(
            context,
            zh: '重置为未创建状态',
            en: 'Reset card to blank',
            zhTw: '重置為未創建狀態',
          ),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Column(
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: recoveryColor(context, 0xFF181818),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.security,
                color: recoveryColor(context, 0xFFF5F5F5),
                size: 36,
              ),
            ),
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
              decoration: BoxDecoration(
                color: recoveryColor(context, 0xFF181818),
                border: Border.all(color: recoveryColor(context, 0xFF292929)),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                children: [
                  Text(
                    walletText(
                      context,
                      zh: '清除卡片数据，恢复为空白卡。',
                      en: 'Clear card data and restore it to blank.',
                      zhTw: '清除卡片資料，恢復為空白卡。',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: recoveryColor(context, 0xFFF5F5F5),
                      fontSize: 16,
                      height: 24 / 16,
                      fontWeight: FontWeight.w600,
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

  Widget _actionButton(
    BuildContext context, {
    Key? key,
    required String label,
    required VoidCallback onPressed,
  }) => SizedBox(
    width: double.infinity,
    height: 52,
    child: FilledButton(
      key: key,
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: recoveryLight(context)
            ? const Color(0xFF000000)
            : recoveryColor(context, 0xFF181818),
        foregroundColor: recoveryLight(context)
            ? Colors.white
            : recoveryColor(context, 0xFFF5F5F5),
        side: BorderSide(color: recoveryColor(context, 0xFF292929)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
  );

  Future<void> _showConfirmDialog(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => recoveryModalTheme(
        context,
        Builder(
          builder: (context) => AlertDialog(
            backgroundColor: recoveryColor(context, 0xFF181818),
            surfaceTintColor: Colors.transparent,
            titleTextStyle: TextStyle(
              color: recoveryColor(context, 0xFFF5F5F5),
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
            contentTextStyle: TextStyle(
              color: recoveryColor(context, 0xFFA4A4A4),
              fontSize: 14,
              height: 1.5,
            ),
            title: Text(
              walletText(
                context,
                zh: '确认重置这张钱包卡？',
                en: 'Reset this wallet card?',
                zhTw: '確認重置這張錢包卡？',
              ),
            ),
            content: Text(
              walletText(
                context,
                zh: '卡片中的所有钱包数据都会被永久擦除，且无法撤销。',
                en: 'All wallet data on the scanned card will be permanently erased. This cannot be undone.',
                zhTw: '卡片中的所有錢包資料都會被永久擦除，且無法撤銷。',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                style: recoveryLight(context)
                    ? TextButton.styleFrom(
                        foregroundColor: const Color(0xFF525252),
                      )
                    : null,
                child: Text(
                  MaterialLocalizations.of(context).cancelButtonLabel,
                ),
              ),
              TextButton(
                key: const Key('resetCardConfirmButton'),
                onPressed: () => Navigator.pop(context, true),
                style: TextButton.styleFrom(
                  foregroundColor: recoveryLight(context)
                      ? const Color(0xFF000000)
                      : recoveryColor(context, 0xFFA4A4A4),
                ),
                child: Text(
                  walletText(context, zh: '确认', en: 'Confirm', zhTw: '確認'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await _startReset(context);
  }

  Future<void> _startReset(BuildContext context) async {
    var requiresPin = false;
    var alreadyEmpty = false;
    var cancelled = false;
    SingleNonceCardClient? activeClient;
    Future<void>? activeClose;
    Object? failure;
    var operationSucceeded = false;
    final scanStarted = await showNfcScanBottomSheet(
      context: context,
      title: walletText(
        context,
        zh: '重置钱包卡',
        en: 'Reset Wallet Card',
        zhTw: '重置錢包卡',
      ),
      hint: walletText(
        context,
        zh: '请将钱包卡贴近手机，读取状态并执行重置。',
        en: 'Hold the wallet card against the phone to inspect and reset it.',
        zhTw: '請將錢包卡貼近手機，讀取狀態並執行重置。',
      ),
      cancelLabel: walletText(context, zh: '取消', en: 'Cancel', zhTw: '取消'),
      operationSucceeded: () => operationSucceeded && !cancelled,
      onCancel: () async {
        cancelled = true;
        final client = activeClient;
        if (client != null) activeClose ??= client.close();
      },
      operation: (onCardDetected) async {
        if (cancelled) return;
        final platform = ref.read(walletNfcPlatformProvider);
        final client =
            widget.cardClientFactory?.call(platform) ??
            SingleNonceCardClient(platform);
        activeClient = client;
        try {
          await client.connectAndSelect(onCardDetected: onCardDetected);
          final status = await client.getStatus();
          if (status.walletState == SingleNonceWalletState.empty) {
            alreadyEmpty = true;
          } else if (status.walletState == SingleNonceWalletState.ready) {
            requiresPin = true;
          } else {
            await client.resetCard();
          }
          operationSucceeded = true;
        } catch (error) {
          failure = error;
        } finally {
          activeClose ??= client.close(successful: operationSucceeded);
          await activeClose;
          activeClient = null;
        }
      },
    );
    if (!scanStarted || !context.mounted) return;
    if (cancelled) return;
    if (failure != null) {
      if (_isNfcDismissal(failure)) return;
      _showFailureSnackBar(context, failure);
      return;
    }
    if (alreadyEmpty) {
      await _showAlreadyEmptyDialog(context);
      return;
    }
    if (requiresPin) {
      await _resetReadyCard(context);
      return;
    }
    await _showSuccessScreen(context);
  }

  Future<void> _resetReadyCard(BuildContext context) async {
    final pin = await showWalletCardPinSheet(context);
    if (pin == null || !context.mounted) return;
    var cancelled = false;
    SingleNonceCardClient? activeClient;
    Future<void>? activeClose;
    Object? failure;
    var resetSucceeded = false;
    final scanStarted = await showNfcScanBottomSheet(
      context: context,
      title: walletText(
        context,
        zh: '重置钱包卡',
        en: 'Reset Wallet Card',
        zhTw: '重置錢包卡',
      ),
      hint: walletText(
        context,
        zh: '请再次将已完成的钱包卡贴近手机以执行重置。',
        en: 'Hold the completed wallet card against the phone again to reset it.',
        zhTw: '請再次將已完成的錢包卡貼近手機以執行重置。',
      ),
      cancelLabel: walletText(context, zh: '取消', en: 'Cancel', zhTw: '取消'),
      operationSucceeded: () => resetSucceeded && !cancelled,
      onCancel: () async {
        cancelled = true;
        final client = activeClient;
        if (client != null) activeClose ??= client.close();
      },
      operation: (onCardDetected) async {
        if (cancelled) return;
        final platform = ref.read(walletNfcPlatformProvider);
        final client =
            widget.cardClientFactory?.call(platform) ??
            SingleNonceCardClient(platform);
        activeClient = client;
        try {
          await client.connectAndSelect(onCardDetected: onCardDetected);
          await client.verifyPin(pin);
          await client.resetCard();
          resetSucceeded = true;
        } catch (error) {
          failure = error;
        } finally {
          activeClose ??= client.close(successful: resetSucceeded);
          await activeClose;
          activeClient = null;
        }
      },
    );
    if (!scanStarted || !context.mounted) return;
    if (cancelled) return;
    if (failure != null) {
      if (_isNfcDismissal(failure)) return;
      _showFailureSnackBar(context, failure);
      return;
    }
    await _showSuccessScreen(context);
  }

  Future<void> _showSuccessScreen(BuildContext context) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ResetCardSuccessScreen(
          onBackToSettings: () {
            Navigator.of(context).pop();
            Navigator.of(context).pop();
          },
        ),
      ),
    );
  }

  Future<void> _showAlreadyEmptyDialog(BuildContext context) =>
      showDialog<void>(
        context: context,
        builder: (context) => recoveryModalTheme(
          context,
          Builder(
            builder: (context) => AlertDialog(
              backgroundColor: recoveryColor(context, 0xFF181818),
              surfaceTintColor: Colors.transparent,
              titleTextStyle: TextStyle(
                color: recoveryColor(context, 0xFFF5F5F5),
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
              contentTextStyle: TextStyle(
                color: recoveryColor(context, 0xFFA4A4A4),
                fontSize: 14,
                height: 1.5,
              ),
              title: Text(
                walletText(
                  context,
                  zh: '卡片已经是空白状态',
                  en: 'Card is already blank',
                  zhTw: '卡片已經是空白狀態',
                ),
              ),
              content: Text(
                walletText(
                  context,
                  zh: '这张卡是新卡或已经重置过，无需再次操作。',
                  en: 'This card is new or has already been reset. No further action is needed.',
                  zhTw: '這張卡是新卡或已經重置過，無需再次操作。',
                ),
              ),
              actions: [
                TextButton(
                  key: const Key('resetCardAlreadyEmptyConfirm'),
                  style: recoveryLight(context)
                      ? TextButton.styleFrom(
                          foregroundColor: const Color(0xFF000000),
                        )
                      : null,
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    walletText(context, zh: '确认', en: 'Confirm', zhTw: '確認'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  void _showFailureSnackBar(BuildContext context, Object? error) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            walletText(
              context,
              zh: '卡片重置失败，请重试。',
              en: 'Failed to reset the card. Please try again.',
              zhTw: '卡片重置失敗，請重試。',
            ),
          ),
        ),
      );
  }
}

bool _isNfcDismissal(Object? error) =>
    isWalletNfcUserCancellation(error) ||
    error is PlatformException && error.code == 'NFC_TIMEOUT';
