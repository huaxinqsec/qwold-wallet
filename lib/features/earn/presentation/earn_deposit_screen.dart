import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:qwold/features/earn/domain/earn_token_icons.dart';
import 'package:qwold/features/earn/domain/earn_yield_estimate.dart';
import 'package:qwold/features/earn/presentation/earn_management_screen.dart';
import 'package:qwold/features/earn/presentation/earn_supplied_position_screen.dart';
import 'package:qwold/features/earn/presentation/earn_supply_confirm_screen.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/formatters/crypto_value_formatter.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Carries the exact reserve, including chain, market and underlying contract.
/// This screen prepares an amount; it never constructs or broadcasts a trade.
class EarnDepositScreen extends ConsumerStatefulWidget {
  const EarnDepositScreen({
    required this.asset,
    required this.networkName,
    super.key,
  });

  final EarnAsset asset;
  final String networkName;

  @override
  ConsumerState<EarnDepositScreen> createState() => _EarnDepositScreenState();
}

class _EarnDepositScreenState extends ConsumerState<EarnDepositScreen>
    with WidgetsBindingObserver {
  final _amount = TextEditingController();
  bool _showContracts = false;

  String t(BuildContext c, String zh, String en, String tw) =>
      walletText(c, zh: zh, en: en, zhTw: tw);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(earnDepositBalanceProvider(widget.asset));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _amount.dispose();
    super.dispose();
  }

  String? _error(BuildContext context, WalletAssetBalanceRecord? balance) {
    final value = _amount.text;
    if (value.isEmpty) return null;
    if (!isEarnDepositAmount(value)) {
      return t(
        context,
        '请输入大于 0 的金额',
        'Enter an amount greater than 0',
        '請輸入大於 0 的金額',
      );
    }
    final decimals = balance?.decimals;
    final fraction = value.contains('.') ? value.split('.').last.length : 0;
    if (decimals != null && fraction > decimals) {
      return t(
        context,
        '最多支持 $decimals 位小数',
        'Up to $decimals decimal places',
        '最多支援 $decimals 位小數',
      );
    }
    if (balance != null &&
        isEarnDecimal(balance.balance) &&
        compareEarnAmounts(value, balance.balance) > 0) {
      return t(
        context,
        '金额超过已同步余额',
        'Amount exceeds synced balance',
        '金額超過已同步餘額',
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) =>
      AssetFlowTheme(child: Builder(builder: _buildPage));

  Widget _buildPage(BuildContext context) {
    final asset = widget.asset;
    final localIcon = earnTokenIconAsset(asset.networkId, asset.address);
    final light = assetLight(context);
    final background = light
        ? const Color(0xFFF4F4F4)
        : const Color(0xFF0B0B0B);
    final surface = light ? Colors.white : const Color(0xFF181818);
    final secondary = light ? const Color(0xFF525252) : const Color(0xFFA4A4A4);
    final border = light ? const Color(0xFFE3E3E3) : const Color(0xFF292929);
    final snapshot = ref.watch(earnDepositBalanceProvider(asset));
    // Dependency reloads retain the last successful value. Only the initial
    // query replaces the balance with loading text; background updates must not
    // toggle the balance row and Max on every wallet notification.
    final balance = snapshot.hasValue ? snapshot.value : null;
    final maximum = balance != null && !snapshot.hasError
        ? truncateEarnAmount(balance.balance)
        : null;
    final error = _error(context, balance);
    // Yield is a what-if estimate; wallet balance only limits actual supply.
    final dailyYield = !asset.paused && !asset.frozen
        ? estimateEarnDailyYield(_amount.text, asset.apy)
        : null;
    final allowed =
        isEarnDepositAmount(_amount.text) &&
        error == null &&
        balance != null &&
        !snapshot.isLoading &&
        !snapshot.hasError &&
        !asset.paused &&
        !asset.frozen;
    final balanceLabel = snapshot.isLoading && !snapshot.hasValue
        ? t(context, '正在读取余额…', 'Loading balance…', '正在讀取餘額…')
        : snapshot.hasError
        ? _balanceFailure(context, snapshot.error)
        : balance == null
        ? t(
            context,
            '未找到该资产的余额记录',
            'No balance record for this asset',
            '未找到該資產的餘額紀錄',
          )
        : '${t(context, '钱包余额', 'Wallet balance', '錢包餘額')}  ${formatEarnBalance(balance.balance)} ${asset.symbol}';

    Widget panel(Widget child) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );

    return WalletPageScaffold(
      key: const Key('earn-deposit-screen'),
      backgroundColor: background,
      topBar: WalletTopBar(
        title: t(
          context,
          '存入 ${asset.symbol}',
          'Supply ${asset.symbol}',
          '存入 ${asset.symbol}',
        ),
        onBack: () => Navigator.maybePop(context),
        backgroundColor: background,
        titleColor: Theme.of(context).colorScheme.onSurface,
        navigationIconColor: secondary,
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        children: [
          Row(
            children: [
              WalletTokenIcon(
                primarySymbol: asset.symbol,
                primaryAsset: localIcon,
                primaryUrl: localIcon == null && asset.imageUrl.isNotEmpty
                    ? asset.imageUrl
                    : null,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      asset.symbol,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.networkName,
                      style: TextStyle(color: secondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
              Text(
                'AAVE V3',
                style: TextStyle(
                  fontSize: 11,
                  color: secondary,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t(context, '存入金额', 'Supply amount', '存入金額'),
                  style: TextStyle(color: secondary, fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('earn-deposit-amount'),
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    TextInputFormatter.withFunction((oldValue, newValue) {
                      final normalized = newValue.text.replaceAll(',', '.');
                      if (!RegExp(r'^\d*\.?\d*$').hasMatch(normalized) ||
                          normalized.length > 80) {
                        return oldValue;
                      }
                      return newValue.copyWith(text: normalized);
                    }),
                  ],
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  decoration: const InputDecoration(
                    hintText: '0.00',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  asset.symbol,
                  style: TextStyle(color: secondary, fontSize: 13),
                ),
                const SizedBox(height: 16),
                Divider(color: border, height: 1),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        balanceLabel,
                        key: const Key('earn-deposit-balance'),
                        style: TextStyle(color: secondary, fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const Key('earn-deposit-max'),
                      onPressed: maximum != null && isEarnDepositAmount(maximum)
                          ? () {
                              setState(() {
                                _amount.value = TextEditingValue(
                                  text: maximum,
                                  selection: TextSelection.collapsed(
                                    offset: maximum.length,
                                  ),
                                );
                              });
                            }
                          : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF1A1A1A),
                        foregroundColor: const Color(0xFFF5F5F5),
                        minimumSize: const Size(56, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(
                        t(context, '最大', 'Max', '最大'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                if (snapshot.hasError)
                  TextButton(
                    key: const Key('earn-deposit-retry'),
                    onPressed: snapshot.isLoading
                        ? null
                        : () =>
                              ref.invalidate(earnDepositBalanceProvider(asset)),
                    child: Text(t(context, '重试', 'Retry', '重試')),
                  ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    error,
                    key: const Key('earn-deposit-error'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.trending_up_rounded, size: 20, color: secondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t(
                          context,
                          '预计每日收益',
                          'Estimated daily earnings',
                          '預計每日收益',
                        ),
                        style: TextStyle(fontSize: 13, color: secondary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      dailyYield == null
                          ? '—'
                          : '≈ ${compactCryptoValue(dailyYield)}',
                      key: const Key('earn-deposit-daily-yield'),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      asset.symbol,
                      style: TextStyle(fontSize: 13, color: secondary),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      t(
                        context,
                        '当前 APY ${asset.apyLabel}',
                        'Current APY ${asset.apyLabel}',
                        '目前 APY ${asset.apyLabel}',
                      ),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      t(
                        context,
                        '· 按 365 天折算',
                        '· Based on 365 days',
                        '· 按 365 天折算',
                      ),
                      style: TextStyle(fontSize: 12, color: secondary),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  t(
                    context,
                    '按当前 APY 估算，实际收益浮动，未扣除网络费用。',
                    'Estimated at the current APY. Actual earnings vary; network fees excluded.',
                    '按目前 APY 估算，實際收益浮動，未扣除網路費用。',
                  ),
                  style: TextStyle(fontSize: 12, color: secondary, height: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            t(
              context,
              '输入金额后核对信息，下一步查询授权状态和网络费。',
              'Review the amount, then check approval status and network fees.',
              '輸入金額後核對資訊，下一步查詢授權狀態和網路費。',
            ),
            style: TextStyle(color: secondary, fontSize: 12, height: 1.5),
          ),
          const SizedBox(height: 20),
          _DetailRow(
            label: t(context, '存入网络', 'Network', '存入網路'),
            value: '${widget.networkName} · ${asset.networkId}',
          ),
          const SizedBox(height: 16),
          _DetailRow(
            label: t(context, '市场', 'Market', '市場'),
            value: asset.market,
          ),
          const SizedBox(height: 16),
          _DetailRow(
            label: t(context, '市场状态', 'Market status', '市場狀態'),
            value: asset.paused
                ? t(context, '已暂停', 'Paused', '已暫停')
                : asset.frozen
                ? t(context, '已冻结', 'Frozen', '已凍結')
                : t(context, '可存入', 'Accepting supply', '可存入'),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () => setState(() => _showContracts = !_showContracts),
            icon: Icon(
              _showContracts ? Icons.expand_less : Icons.expand_more,
              size: 20,
            ),
            label: Text(t(context, '合约信息', 'Contract details', '合約資訊')),
            style: TextButton.styleFrom(
              foregroundColor: secondary,
              alignment: Alignment.centerLeft,
              padding: EdgeInsets.zero,
            ),
          ),
          if (_showContracts)
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Contract(
                    label: t(context, '市场地址', 'Market address', '市場地址'),
                    address: asset.marketAddress,
                  ),
                  const SizedBox(height: 16),
                  _Contract(
                    label: t(context, '资产合约', 'Asset contract', '資產合約'),
                    address: asset.address,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, color: secondary, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  t(
                    context,
                    'APY 随市场变化，不保证收益。钱包余额来自服务端快照，实际存入前需重新核验余额、市场状态和网络手续费。',
                    'APY is variable and not guaranteed. Balances are server snapshots. Balance, market status and network fees must be checked again before supply.',
                    'APY 隨市場變化，不保證收益。錢包餘額來自服務端快照，實際存入前需重新核驗餘額、市場狀態和網路手續費。',
                  ),
                  style: TextStyle(color: secondary, fontSize: 12, height: 1.6),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(24, 12, 24, 16),
        child: SizedBox(
          height: 48,
          child: FilledButton(
            key: const Key('earn-deposit-review'),
            onPressed: allowed
                ? () => _review(context, _amount.text, balance)
                : null,
            style: FilledButton.styleFrom(
              backgroundColor: light
                  ? const Color(0xFF000000)
                  : const Color(0xFF1A1A1A),
              foregroundColor: const Color(0xFFF5F5F5),
              disabledBackgroundColor: light
                  ? const Color(0xFFE3E3E3)
                  : const Color(0xFF181818),
              disabledForegroundColor: secondary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              t(context, '核对存入信息', 'Review supply details', '核對存入資訊'),
            ),
          ),
        ),
      ),
    );
  }

  String _balanceFailure(BuildContext context, Object? error) {
    if (error is EarnBalanceException) {
      return switch (error.issue) {
        EarnBalanceIssue.networkMismatch => t(
          context,
          '当前市场仅支持主网，请切换网络',
          'This market requires mainnet. Switch networks.',
          '目前市場僅支援主網，請切換網路',
        ),
        EarnBalanceIssue.noWallet => t(
          context,
          '请先选择钱包',
          'Select a wallet first',
          '請先選擇錢包',
        ),
        EarnBalanceIssue.noAddress => t(
          context,
          '当前钱包尚未添加此网络地址',
          'No address for this network in your wallet',
          '目前錢包尚未新增此網路地址',
        ),
        EarnBalanceIssue.unavailable => t(
          context,
          '该资产余额暂不可用，请刷新钱包',
          'Asset balance unavailable. Refresh your wallet.',
          '該資產餘額暫不可用，請重新整理錢包',
        ),
      };
    }
    return t(
      context,
      '无法查询钱包余额，请重试',
      'Unable to query wallet balance. Retry.',
      '無法查詢錢包餘額，請重試',
    );
  }

  void _review(
    BuildContext context,
    String amount,
    WalletAssetBalanceRecord? balance,
  ) {
    FocusScope.of(context).unfocus();
    final asset = widget.asset;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: assetLight(context)
          ? Colors.white
          : const Color(0xFF181818),
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                t(context, '存入信息', 'Supply details', '存入資訊'),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                '$amount ${asset.symbol}',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              _DetailRow(
                label: t(context, '网络', 'Network', '網路'),
                value: '${widget.networkName} · ${asset.networkId}',
              ),
              const SizedBox(height: 16),
              if (balance != null) ...[
                _Contract(
                  label: t(context, '存入账户', 'Supply account', '存入帳戶'),
                  address: balance.address,
                ),
                const SizedBox(height: 16),
              ],
              _Contract(
                label: t(context, '市场地址', 'Market address', '市場地址'),
                address: asset.marketAddress,
              ),
              const SizedBox(height: 16),
              _Contract(
                label: t(context, '资产合约', 'Asset contract', '資產合約'),
                address: asset.address,
              ),
              const SizedBox(height: 24),
              Text(
                t(
                  context,
                  '下一步将核验链上余额、市场状态和网络费。需要授权时，先确认授权，再确认存入。',
                  'Next, verify on-chain balance, market status and fees. If approval is needed, confirm approval before supply.',
                  '下一步將核驗鏈上餘額、市場狀態和網路費。需要授權時，先確認授權，再確認存入。',
                ),
                style: const TextStyle(fontSize: 13, height: 1.6),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  key: const Key('earn-deposit-continue'),
                  onPressed: balance == null
                      ? null
                      : () async {
                          Navigator.pop(sheetContext);
                          final result = await Navigator.of(context)
                              .push<EarnSupplyResult>(
                                MaterialPageRoute<EarnSupplyResult>(
                                  builder: (_) => EarnSupplyConfirmScreen(
                                    asset: asset,
                                    networkName: widget.networkName,
                                    amount: amount,
                                    balance: balance,
                                  ),
                                ),
                              );
                          if (!context.mounted || result == null) return;
                          // Replace the amount form, so Back cannot repeat the
                          // completed deposit with its previous entered amount.
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute<void>(
                              builder: (_) => !result.confirmed
                                  ? const EarnManagementScreen()
                                  : EarnSuppliedPositionScreen(
                                      walletId: result.walletId,
                                      owner: result.owner,
                                      asset: asset,
                                      networkName: widget.networkName,
                                    ),
                            ),
                          );
                        },
                  child: Text(t(context, '下一步', 'Continue', '下一步')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 13,
          ),
        ),
      ),
      const SizedBox(width: 16),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.right,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
      ),
    ],
  );
}

class _Contract extends StatelessWidget {
  const _Contract({required this.label, required this.address});
  final String label;
  final String address;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 12,
        ),
      ),
      const SizedBox(height: 6),
      SelectableText(
        address,
        style: const TextStyle(fontSize: 12, height: 1.5),
      ),
    ],
  );
}
