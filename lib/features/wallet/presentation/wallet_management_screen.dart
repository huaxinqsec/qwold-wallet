import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

String walletDisplayName(BuildContext context, WalletRecord wallet) =>
    wallet.name.isNotEmpty
    ? wallet.name
    : '${walletText(context, zh: '钱包', en: 'Wallet', zhTw: '錢包')} · ${wallet.id.substring(wallet.id.length > 6 ? wallet.id.length - 6 : 0)}';

Future<void> openWalletManagement(BuildContext context) async {
  await context.push(AppRoutes.wallets);
}

/// Wallet identity is always visible; balances are deliberately absent from this list.
class WalletManagementScreen extends ConsumerStatefulWidget {
  const WalletManagementScreen({super.key});
  @override
  ConsumerState<WalletManagementScreen> createState() =>
      _WalletManagementState();
}

class _WalletManagementState extends ConsumerState<WalletManagementScreen> {
  bool _busy = false;
  bool _choosingAddWallet = false;
  bool get _dark => ref.read(appThemeProvider) == AppThemeChoice.dark;
  Color get _background =>
      _dark ? const Color(0xFF0B0B0B) : const Color(0xFFF4F4F4);
  Color get _surface => _dark ? const Color(0xFF181818) : Colors.white;
  Color get _primary => _dark ? const Color(0xFFF5F5F5) : Colors.black;
  Color get _secondary =>
      _dark ? const Color(0xFFA4A4A4) : const Color(0xFF525252);
  Color get _line => _dark ? const Color(0xFF292929) : const Color(0xFFE3E3E3);
  String t(String zh, String en, String tw) =>
      walletText(context, zh: zh, en: en, zhTw: tw);

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF292929),
          content: Text(
            error is WalletSessionBusy
                ? t(
                    '请先完成当前签名、卡片操作或钱包初始化',
                    'Finish the current signing, card operation or wallet setup first.',
                    '請先完成目前簽名、卡片操作或錢包初始化',
                  )
                : t(
                    '操作未完成，请重试',
                    'Unable to complete this action. Please retry.',
                    '操作未完成，請重試',
                  ),
            style: const TextStyle(color: Color(0xFFF5F5F5)),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename(WalletRecord wallet) async {
    final controller = TextEditingController(text: wallet.name);
    final route = DialogRoute<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _surface,
        title: Text(
          t('重命名钱包', 'Rename wallet', '重新命名錢包'),
          style: TextStyle(color: _primary),
        ),
        content: TextField(
          key: const Key('walletNameField'),
          controller: controller,
          autofocus: true,
          maxLength: 24,
          style: TextStyle(color: _primary),
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            hintText: walletDisplayName(context, wallet),
            hintStyle: TextStyle(
              color: _dark ? const Color(0xFF626262) : _secondary,
            ),
            counterStyle: TextStyle(color: _secondary),
          ),
          onSubmitted: (value) {
            if (value.trim().isNotEmpty) {
              Navigator.pop(dialogContext, value.trim());
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(t('取消', 'Cancel', '取消')),
          ),
          TextButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.pop(dialogContext, controller.text.trim());
              }
            },
            child: Text(t('保存', 'Save', '儲存')),
          ),
        ],
      ),
    );
    final value = await Navigator.of(context, rootNavigator: true).push(route);
    // Wait for the route to unmount its TextField before releasing its controller.
    await route.completed;
    controller.dispose();
    if (value != null && mounted) {
      await _run(
        () => ref.read(walletSessionProvider.notifier).rename(wallet.id, value),
      );
    }
  }

  Future<void> _remove(WalletRecord wallet) async {
    var backedUp = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: _surface,
          title: Text(
            t('从本机移除钱包？', 'Remove from this device?', '從本機移除錢包？'),
            style: TextStyle(color: _primary),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  walletDisplayName(this.context, wallet),
                  style: TextStyle(
                    color: _primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  t(
                    '本机的钱包数据和签名材料将被删除。链上资产不受影响，再次使用需通过卡片恢复钱包。已广播的交易会继续处理。',
                    'Local wallet data and signing material will be deleted. On-chain assets stay intact. Restore with your cards to use this wallet again. Broadcast transactions will continue processing.',
                    '本機的錢包資料和簽名材料將被刪除。鏈上資產不受影響，再次使用需透過卡片恢復錢包。已廣播的交易會繼續處理。',
                  ),
                  style: TextStyle(color: _secondary, height: 1.6),
                ),
                const SizedBox(height: 16),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: backedUp,
                  activeColor: _primary,
                  checkColor: _background,
                  title: Text(
                    t(
                      '我已妥善保存恢复所需的卡片与密码',
                      'I have the cards and password needed to restore.',
                      '我已妥善保存恢復所需的卡片與密碼',
                    ),
                    style: TextStyle(color: _primary, fontSize: 14),
                  ),
                  onChanged: (value) =>
                      setDialogState(() => backedUp = value == true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(t('取消', 'Cancel', '取消')),
            ),
            FilledButton(
              onPressed: backedUp
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: Text(t('移除钱包', 'Remove wallet', '移除錢包')),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && mounted) {
      await _run(
        () => ref.read(walletSessionProvider.notifier).remove(wallet.id),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appThemeProvider);
    final wallets = ref.watch(walletListProvider);
    final busy = _busy || ref.watch(walletSessionProvider).changing;
    return PopScope(
      canPop: !busy,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: _dark ? Brightness.light : Brightness.dark,
          statusBarBrightness: _dark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: _background,
          systemNavigationBarIconBrightness: _dark
              ? Brightness.light
              : Brightness.dark,
        ),
        child: Scaffold(
          backgroundColor: _background,
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 24, 8),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: busy ? null : () => Navigator.pop(context),
                        icon: Icon(Icons.arrow_back, color: _secondary),
                        tooltip: MaterialLocalizations.of(context)
                            .backButtonTooltip,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          t('钱包管理', 'Wallets', '錢包管理'),
                          style: TextStyle(
                            color: _primary,
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (busy)
                        SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: _secondary,
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: wallets.when(
                    loading: () => Center(
                      child: CircularProgressIndicator(
                        color: _secondary,
                        strokeWidth: 1.5,
                      ),
                    ),
                    error: (_, _) => Center(
                      child: TextButton(
                        onPressed: () => ref.invalidate(walletListProvider),
                        child: Text(
                          t('加载失败，点击重试', 'Unable to load. Retry', '載入失敗，點擊重試'),
                        ),
                      ),
                    ),
                    data: (items) => ListView(
                      padding: const EdgeInsets.all(24),
                      children: [
                        Text(
                          'HARDWARE WALLETS / ${items.length.toString().padLeft(2, '0')}',
                          style: TextStyle(
                            color: _secondary,
                            fontSize: 10,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          t('选择要使用的钱包', 'Choose your wallet', '選擇要使用的錢包'),
                          style: TextStyle(color: _secondary, fontSize: 14),
                        ),
                        const SizedBox(height: 24),
                        if (items.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 32),
                            child: Text(
                              t('尚未添加钱包', 'No wallets added yet', '尚未新增錢包'),
                              style: TextStyle(color: _secondary),
                            ),
                          ),
                        for (final wallet in items)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Material(
                              color: _surface,
                              borderRadius: BorderRadius.circular(16),
                              child: InkWell(
                                key: ValueKey('selectWallet:${wallet.id}'),
                                borderRadius: BorderRadius.circular(16),
                                onTap: busy
                                    ? null
                                    : () {
                                        if (wallet.isCurrent) {
                                          Navigator.pop(context);
                                        } else {
                                          _run(
                                            () => ref
                                                .read(
                                                  walletSessionProvider
                                                      .notifier,
                                                )
                                                .select(wallet.id),
                                          );
                                        }
                                      },
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    20,
                                    4,
                                    20,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.memory_outlined,
                                        color: _secondary,
                                        size: 24,
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              walletDisplayName(
                                                context,
                                                wallet,
                                              ),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: _primary,
                                                fontSize: 16,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              wallet.id,
                                              style: TextStyle(
                                                color: _secondary,
                                                fontSize: 12,
                                              ),
                                            ),
                                            if (wallet.isCurrent)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 8,
                                                ),
                                                child: Row(
                                                  children: [
                                                    Icon(
                                                      Icons.check,
                                                      size: 14,
                                                      color: _primary,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Flexible(
                                                      child: Text(
                                                        t(
                                                          '当前使用',
                                                          'Active wallet',
                                                          '目前使用',
                                                        ),
                                                        style: TextStyle(
                                                          color: _primary,
                                                          fontSize: 12,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      PopupMenuButton<String>(
                                        enabled: !busy,
                                        color: _surface,
                                        iconColor: _secondary,
                                        tooltip: t(
                                          '管理钱包',
                                          'Manage wallet',
                                          '管理錢包',
                                        ),
                                        onSelected: (value) {
                                          if (value == 'rename') {
                                            _rename(wallet);
                                          } else {
                                            _remove(wallet);
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          PopupMenuItem(
                                            value: 'rename',
                                            child: Text(
                                              t('重命名', 'Rename', '重新命名'),
                                              style: TextStyle(color: _primary),
                                            ),
                                          ),
                                          PopupMenuItem(
                                            value: 'remove',
                                            child: Text(
                                              t(
                                                '从本机移除',
                                                'Remove from device',
                                                '從本機移除',
                                              ),
                                              style: TextStyle(color: _primary),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 20),
                        Divider(color: _line),
                        const SizedBox(height: 20),
                        _actionButton(
                          Icons.add,
                          t('添加钱包', 'Add wallet', '新增錢包'),
                          const Key('addWallet'),
                          busy || _choosingAddWallet ? null : _addWallet,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _addWallet() async {
    if (_choosingAddWallet) return;
    setState(() => _choosingAddWallet = true);
    try {
      final route = await showWalletBottomSheet<String>(
        context: context,
        builder: (sheetContext) => AssetFlowTheme(
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: WalletBottomSheetFrame(
                title: t('添加钱包', 'Add wallet', '新增錢包'),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _actionButton(
                      Icons.add,
                      t('创建钱包', 'Create wallet', '建立錢包'),
                      const ValueKey('addWallet:/wallet/create'),
                      () =>
                          Navigator.of(sheetContext)
                              .pop(AppRoutes.createWallet),
                    ),
                    const SizedBox(height: 12),
                    _actionButton(
                      Icons.restore,
                      t('恢复已有钱包', 'Restore existing wallet', '恢復現有錢包'),
                      const ValueKey('addWallet:/wallet/recover'),
                      () =>
                          Navigator.of(sheetContext)
                              .pop(AppRoutes.recoverWallet),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      if (!mounted || route == null) return;
      await _run(() async {
        ref.read(walletSessionProvider.notifier).ensureCanChange();
        await context.push(route);
      });
    } finally {
      if (mounted) setState(() => _choosingAddWallet = false);
    }
  }

  Widget _actionButton(
    IconData icon,
    String title,
    Key key,
    VoidCallback? onPressed,
  ) => SizedBox(
    width: double.infinity,
    child: FilledButton.icon(
      key: key,
      style: FilledButton.styleFrom(
        backgroundColor: _dark
            ? const Color(0xFF1A1A1A)
            : const Color(0xFF000000),
        foregroundColor: const Color(0xFFF5F5F5),
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      label: Text(title),
    ),
  );
}
