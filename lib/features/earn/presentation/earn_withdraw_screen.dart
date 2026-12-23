import 'dart:async';

import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/application/earn_withdraw_pending.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/presentation/earn_position_icon.dart';
import 'package:qwold/features/earn/presentation/earn_withdraw_amount.dart';
import 'package:qwold/features/earn/presentation/earn_withdraw_confirm_screen.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Amount entry. Construction and simulation are performed by the server on review.
class EarnWithdrawScreen extends ConsumerStatefulWidget {
  const EarnWithdrawScreen({
    required this.walletId,
    required this.initial,
    super.key,
  });
  final String walletId;
  final EarnPosition initial;
  @override
  ConsumerState<EarnWithdrawScreen> createState() => _EarnWithdrawState();
}

class _EarnWithdrawState extends ConsumerState<EarnWithdrawScreen> {
  final _amount = TextEditingController();
  final _amountFocus = FocusNode();
  bool _editing = false;
  bool _withdrawAll = false;
  String? _maxAmount;
  bool _resumePending = false;
  bool _pendingLoading = true;
  bool _pendingLoadError = false;
  @override
  void initState() {
    super.initState();
    _amountFocus.addListener(_onFocusChanged);
    unawaited(_loadPending());
  }

  void _onFocusChanged() {
    if (!_amountFocus.hasFocus && _editing) setState(() => _editing = false);
  }

  void _editAmount() {
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing) _amountFocus.requestFocus();
    });
  }

  Future<void> _loadPending() async {
    try {
      final pending = await ref.read(earnWithdrawPendingLoaderProvider)(
        earnWithdrawCacheKey(widget.walletId, widget.initial),
      );
      if (mounted) {
        setState(() {
          _resumePending = pending != null;
          _pendingLoadError = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _pendingLoadError = true);
    } finally {
      if (mounted) setState(() => _pendingLoading = false);
    }
  }

  @override
  void dispose() {
    _amountFocus.removeListener(_onFocusChanged);
    _amountFocus.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AssetFlowTheme(child: Builder(builder: _page));
  Widget _page(BuildContext context) {
    String t(String zh, String en, String tw) =>
        walletText(context, zh: zh, en: en, zhTw: tw);
    final snapshot = ref.watch(earnPositionsProvider(widget.walletId));
    final data = snapshot.hasValue ? snapshot.value : null;
    final current = data?.positions
        .where((p) => p.id.toLowerCase() == widget.initial.id.toLowerCase())
        .firstOrNull;
    final closed =
        data != null && !data.partial && !snapshot.hasError && current == null;
    final position = current ?? widget.initial;
    final balance = closed ? '0' : position.balance;
    final amount = _withdrawAll ? _maxAmount! : _amount.text.trim();
    final decimalPlaces = amount.contains('.')
        ? amount.split('.').last.length
        : 0;
    final valid =
        isEarnDepositAmount(amount) && decimalPlaces <= position.decimals;
    final over = valid && compareEarnAmounts(amount, balance) > 0;
    final remaining = valid && !over
        ? _withdrawAll
              ? '0'
              : subtractEarnAmounts(balance, amount)
        : null;
    final stale =
        snapshot.hasError || data == null || data.unavailable(position);
    final max = normalizeEarnAmount(balance);
    final secondary = assetColor(context, 0xFFA4A4A4);
    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: secondary),
            ),
          ),
          const SizedBox(width: 16),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 14),
            ),
          ),
        ],
      ),
    );
    return WalletPageScaffold(
      key: const Key('earn-withdraw-screen'),
      backgroundColor: assetColor(context, 0xFF0B0B0B),
      topBar: WalletTopBar(
        title: t(
          '提取 ${position.asset.symbol}',
          'Withdraw ${position.asset.symbol}',
          '提取 ${position.asset.symbol}',
        ),
        onBack: () => Navigator.maybePop(context),
        backgroundColor: assetColor(context, 0xFF0B0B0B),
        titleColor: assetColor(context, 0xFFF5F5F5),
        navigationIconColor: secondary,
      ),
      body: ListView(
        key: const Key('earn-withdraw-list'),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        children: [
          Row(
            children: [
              EarnPositionIcon(position: position),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      position.asset.symbol,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      position.networkName,
                      style: TextStyle(color: secondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
              Text(
                'AAVE V3',
                style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 1.5,
                  color: secondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (_withdrawAll)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                t(
                  '全部提取 · 包含执行时已累积的利息',
                  'Withdraw all · includes accrued interest at execution',
                  '全部提取 · 包含執行時已累積的利息',
                ),
                style: TextStyle(color: secondary, fontSize: 12),
              ),
            ),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: assetColor(context, 0xFF181818),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('提取金额', 'Withdrawal amount', '提取金額'),
                  style: TextStyle(color: secondary, fontSize: 13),
                ),
                const SizedBox(height: 16),
                if (!_editing && isEarnDecimal(amount))
                  EarnWithdrawAmount(
                    amount: amount,
                    symbol: position.asset.symbol,
                    onEdit: _editAmount,
                  )
                else
                  TextField(
                    key: const Key('earn-withdraw-amount'),
                    controller: _amount,
                    focusNode: _amountFocus,
                    onTap: () => _editing = true,
                    onTapOutside: (_) => _amountFocus.unfocus(),
                    keyboardAppearance: assetLight(context)
                        ? Brightness.light
                        : Brightness.dark,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      LengthLimitingTextInputFormatter(80),
                    ],
                    onChanged: (value) => setState(() {
                      _editing = true;
                      if (value != _maxAmount) _withdrawAll = false;
                    }),
                    style: const TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: const InputDecoration(
                      hintText: '0.00',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                    ),
                  ),
                Text(
                  position.asset.symbol,
                  style: TextStyle(color: secondary, fontSize: 14),
                ),
                const SizedBox(height: 16),
                Divider(color: assetColor(context, 0xFF292929)),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        key: const Key('earn-withdraw-balance'),
                        onTap: () => showExactWithdrawAmount(
                          context,
                          balance,
                          position.asset.symbol,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            '${t('存款余额', 'Supplied balance', '存款餘額')}  ${withdrawAmountLabel(balance)} ${position.asset.symbol}',
                            style: TextStyle(fontSize: 12, color: secondary),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      key: const Key('earn-withdraw-max'),
                      onPressed: compareEarnAmounts(max, '0') <= 0
                          ? null
                          : () {
                              _amountFocus.unfocus();
                              setState(() {
                                _editing = false;
                                _withdrawAll = true;
                                _maxAmount = max;
                                _amount.text = max;
                                _amount.selection = TextSelection.collapsed(
                                  offset: max.length,
                                );
                              });
                            },
                      child: const Text('Max'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (over || (amount.isNotEmpty && !valid))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                over
                    ? t(
                        '提取金额超过当前存款余额',
                        'Amount exceeds your supplied balance',
                        '提取金額超過目前存款餘額',
                      )
                    : t(
                        '请输入有效金额，且不超过币种精度',
                        'Enter a valid amount within token precision',
                        '請輸入有效金額，且不超過幣種精度',
                      ),
                key: const Key('earn-withdraw-error'),
                style: TextStyle(color: secondary, fontSize: 12),
              ),
            ),
          const SizedBox(height: 24),
          Text(
            t('提取详情', 'Withdrawal details', '提取詳情'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          line(
            t('预计收到', 'Estimated received', '預計收到'),
            remaining == null
                ? '—'
                : '${withdrawAmountLabel(amount)} ${position.asset.symbol}',
          ),
          line(
            t('提取后存款余额', 'Remaining supplied', '提取後存款餘額'),
            remaining == null
                ? '—'
                : '${withdrawAmountLabel(remaining)} ${position.asset.symbol}',
          ),
          line(
            t('当前存款 APY', 'Current supply APY', '目前存款 APY'),
            position.asset.apyLabel,
          ),
          line(
            t('网络', 'Network', '網路'),
            '${position.networkName} · ${position.asset.networkId}',
          ),
          line(
            t('网络费用', 'Network fee', '網路費用'),
            t('下一步实时估算', 'Estimated on review', '下一步即時估算'),
          ),
          const SizedBox(height: 16),
          Text(
            t('接收账户', 'Receiving account', '接收帳戶'),
            style: TextStyle(color: secondary, fontSize: 12),
          ),
          const SizedBox(height: 8),
          SelectableText(
            position.owner,
            style: const TextStyle(fontSize: 12, height: 1.5),
          ),
          const SizedBox(height: 24),
          if (_pendingLoadError)
            TextButton(
              onPressed: _loadPending,
              child: Text(
                t(
                  '待确认交易读取失败，点击重试',
                  'Pending withdrawal unavailable. Tap to retry.',
                  '待確認交易讀取失敗，點擊重試',
                ),
              ),
            ),
          if (stale)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                t(
                  '持仓未能更新，当前仅展示上次余额。',
                  'Position could not be refreshed. Showing the last balance.',
                  '持倉未能更新，目前僅顯示上次餘額。',
                ),
                style: TextStyle(color: secondary, fontSize: 12),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, color: secondary, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  t(
                    '资产将提取至本钱包。下一步将实时校验可提取金额和网络费，确认后使用卡片签名。',
                    'Assets return to this wallet. Review live availability and network fees on the next step, then sign with your card.',
                    '資產將提取至本錢包。下一步將即時校驗可提取金額和網路費，確認後使用卡片簽名。',
                  ),
                  style: TextStyle(color: secondary, fontSize: 12, height: 1.6),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
      bottomBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(24, 12, 24, 16),
        child: WalletBottomAction(
          key: const Key('earn-withdraw-review'),
          label: _resumePending
              ? t('查看待确认提取', 'View pending withdrawal', '查看待確認提取')
              : t('继续', 'Continue', '繼續'),
          subdued: !assetLight(context),
          light: assetLight(context),
          onPressed:
              _pendingLoading ||
                  _pendingLoadError ||
                  (!_resumePending && (!valid || over || closed || stale))
              ? null
              : () async {
                  FocusScope.of(context).unfocus();
                  final completed = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EarnWithdrawConfirmScreen(
                        walletId: widget.walletId,
                        position: position,
                        amount: valid ? amount : widget.initial.balance,
                        withdrawAll: _withdrawAll,
                      ),
                    ),
                  );
                  if (!mounted || !context.mounted) return;
                  if (completed == true) {
                    Navigator.pop(context);
                    return;
                  }
                  await _loadPending();
                },
        ),
      ),
    );
  }
}
