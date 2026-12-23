import 'dart:async';
import 'dart:convert';

import 'package:qwold/core/crypto/single_nonce_ed25519_signer.dart';
import 'package:qwold/core/crypto/wallet_card_mismatch_exception.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';
import 'package:qwold/features/earn/application/sui_staking_provider.dart';
import 'package:qwold/features/earn/data/sui_staking_client.dart';
import 'package:qwold/features/earn/domain/sui_staking.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/nfc_scan_bottom_sheet.dart';
import 'package:qwold/shared/widgets/wallet_card_pin_sheet.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SuiStakingActionScreen extends ConsumerStatefulWidget {
  const SuiStakingActionScreen({
    required this.wallet,
    required this.snapshot,
    required this.action,
    this.position,
    super.key,
  });
  final SuiStakingWallet wallet;
  final SuiStakingSnapshot? snapshot;
  final String action;
  final SuiStakePosition? position;
  @override
  ConsumerState<SuiStakingActionScreen> createState() =>
      _SuiStakingActionState();
}

class _SuiStakingActionState extends WalletBoundState<SuiStakingActionScreen>
    with WidgetsBindingObserver {
  @override
  bool get locksWalletSession => true;

  final _amount = TextEditingController();
  SuiStakeValidator? _validator;
  Map<String, Object?>? _prepared, _verified, _pending;
  String? _error;
  bool _loading = true, _busy = false, _checking = false;
  Timer? _timer;
  String t(String zh, String en, String tw) =>
      walletText(context, zh: zh, en: en, zhTw: tw);
  String get _action => _pending?['action']?.toString() ?? widget.action;
  String get _status => _pending?['status']?.toString() ?? 'pending';
  bool get _finished => ['confirmed', 'reverted', 'expired'].contains(_status);
  String get _label => _action == 'stake'
      ? t('质押 SUI', 'Stake SUI', '質押 SUI')
      : t('赎回 SUI', 'Redeem SUI', '贖回 SUI');
  Map<String, Object?> get _intent => {
    'purpose': 'suiStake',
    'code': 'SUI',
    'network': widget.wallet.network,
    'senderAddr': widget.wallet.owner,
    'action': widget.action,
    if (widget.action == 'stake') ...{
      'amount': _amount.text.trim(),
      'validatorAddress': _validator?.address,
    } else ...{
      'stakeObjectId': widget.position?.objectId,
      'principalMist': widget.position?.principalMist,
    },
  };
  BigInt get _maximum {
    final n =
        BigInt.parse(widget.snapshot?.balanceMist ?? '0') -
        BigInt.from(50000000);
    return n.isNegative ? BigInt.zero : n;
  }

  bool get _valid {
    if (widget.action != 'stake') {
      return widget.position != null &&
          BigInt.parse(widget.snapshot?.balanceMist ?? '0') >=
              BigInt.from(50000000);
    }
    try {
      final amount = suiToMist(_amount.text.trim());
      const minimum = '1000000000';
      return _validator != null &&
          amount >= BigInt.parse(minimum) &&
          amount <= _maximum;
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _amount.addListener(_changed);
    unawaited(_restore());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _assertWallet() async {
    walletSession.check();
    final current = await walletSession.wallet;
    walletSession.check();
    if (current?.id != widget.wallet.walletId ||
        ref.read(walletNetworkProvider).name != widget.wallet.network) {
      throw StateError('Wallet or network changed');
    }
  }

  Future<void> _restore() async {
    try {
      final value = await (await ref.read(cacheRepositoryProvider.future))
          .get(widget.wallet.pendingKey);
      if (value is Map) {
        final pending = Map<String, Object?>.from(value);
        if (pending['senderAddr'] != widget.wallet.owner ||
            pending['network'] != widget.wallet.network) {
          throw const FormatException('Pending wallet mismatch');
        }
        _pending = pending;
      }
    } catch (_) {
      _error = t(
        '无法读取交易恢复记录，请返回重试。',
        'Unable to read transaction recovery data. Go back and retry.',
        '無法讀取交易恢復紀錄，請返回重試。',
      );
    }
    if (!mounted) return;
    setState(() => _loading = false);
    if (_pending != null && !_finished) unawaited(_checkStatus());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pending != null && !_finished) {
      unawaited(_checkStatus());
    } else if (state != AppLifecycleState.resumed) {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _amount.removeListener(_changed);
    _amount.dispose();
    super.dispose();
  }

  Future<Map<String, Object?>> _secrets() async {
    final bytes = await ref
        .read(secureStorageProvider)
        .read('wallet-secrets-v1:${widget.wallet.walletId}');
    if (bytes == null) {
      throw StateError('Wallet signing material is unavailable');
    }
    return Map<String, Object?>.from(
      jsonDecode(String.fromCharCodes(bytes)) as Map,
    );
  }

  Future<Map<String, Object?>> _verify(
    Map<String, Object?> response,
    String publicKey, {
    String? maximumFee,
  }) async {
    return ref.read(blockchainSdkApiProvider).call(
      'verifyCommonServerTransaction',
      {
        'intent': {
          ..._intent,
          'publicKey': publicKey,
          'maximumFee': maximumFee ?? response['transactionFee'],
          'expirationEpoch': response['expirationEpoch'],
        },
        'response': response,
      },
    );
  }

  Future<void> _review() async {
    FocusScope.of(context).unfocus();
    if (_busy || !_valid || _pending != null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _assertWallet();
      final existing = await (await ref.read(cacheRepositoryProvider.future))
          .get(widget.wallet.pendingKey);
      if (existing != null) {
        throw StateError(
          'An existing staking transaction must be resolved first',
        );
      }
      final response = await ref.read(suiStakingClientProvider).request({
        ..._intent,
        'operation': 'prepare',
      });
      final secret = await _secrets();
      final verified = await _verify(
        response,
        secret['publicKeyHex'].toString(),
      );
      if (!mounted) return;
      _prepared = response;
      _verified = verified;
    } catch (_) {
      _error = widget.action == 'withdraw'
          ? t(
              '暂时无法赎回。请确认持仓有效，并保留至少 0.05 SUI 作为 Gas 预算；未签名或扣款。',
              'Redemption unavailable. Check the position and keep at least 0.05 SUI for gas. Nothing was signed.',
              '暫時無法贖回。請確認持倉有效，並保留至少 0.05 SUI 作為 Gas 預算；未簽名或扣款。',
            )
          : t(
              '准备未完成。请检查余额、最低质押额和当前持仓后重试；未签名或扣款。',
              'Preparation failed. Check your balance, minimum stake and position, then retry. Nothing was signed.',
              '準備未完成。請檢查餘額、最低質押額與目前持倉後重試；未簽名或扣款。',
            );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sign() async {
    if (_busy || _prepared == null || _verified == null || _pending != null) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _assertWallet();
      if (await (await ref.read(cacheRepositoryProvider.future))
              .get(widget.wallet.pendingKey) !=
          null) {
        throw StateError('Existing staking transaction');
      }
      if (!mounted) return;
      final pin = await showWalletCardPinSheet(context);
      if (!mounted || pin == null) return;
      await _assertWallet();
      final response = await ref.read(suiStakingClientProvider).request({
        ..._intent,
        'operation': 'prepare',
      });
      if (!mounted) return;
      // Re-simulate with a fresh blockhash after PIN entry; changed costs require review.
      if (response['networkFee'] != _prepared!['networkFee'] ||
          response['expectedAmount'] != _prepared!['expectedAmount'] ||
          response['totalDebit'] != _prepared!['totalDebit'] ||
          response['stakeObjectId'] != _prepared!['stakeObjectId']) {
        _prepared = null;
        _verified = null;
        _error = t(
          '费用或持仓已变化，请重新查看确认信息。',
          'Fees or position changed. Review again.',
          '費用或持倉已變化，請重新查看確認資訊。',
        );
        return;
      }
      final secret = await _secrets();
      final verified = await _verify(
        response,
        secret['publicKeyHex'].toString(),
        maximumFee: _prepared!['transactionFee'].toString(),
      );
      if (!mounted) return;
      Uint8List? signature;
      var completed = false;
      await showNfcScanBottomSheet(
        context: context,
        title: _label,
        hint: t(
          '将本钱包的任意一张卡片贴近手机，保持不动直至签名完成。',
          'Hold any card from this wallet against the phone until signing completes.',
          '將本錢包的任意一張卡片貼近手機，保持不動直至簽名完成。',
        ),
        cancelLabel: t('取消', 'Cancel', '取消'),
        showIosProcessingOverlay: true,
        operation: (onCardDetected) async {
          final client = SingleNonceCardClient(
            ref.read(walletNfcPlatformProvider),
          );
          String? failure;
          try {
            await client.connectAndSelect(onCardDetected: onCardDetected);
            await client.verifyPin(pin);
            signature = await SingleNonceEd25519Signer.coSign(
              client: client,
              publicKeyHex: secret['publicKeyHex'].toString(),
              appSharesLeHex: (secret['appSharesLeHex'] as Map).map(
                (k, v) => MapEntry(int.parse(k.toString()), v.toString()),
              ),
              message: hexToBytes(verified['signDataHex'].toString()),
            );
            completed = true;
          } on WalletCardMismatchException {
            failure = 'wrongWallet';
            rethrow;
          } finally {
            await client.close(
              failureReason: failure,
              successful: completed,
              successMessage: NfcSuccessMessage.read,
            );
          }
        },
      );
      if (signature == null) return;
      final assembled = await ref.read(blockchainSdkApiProvider).call(
        'buildCommonSignedTx',
        {
          'code': 'SUI',
          'network': widget.wallet.network,
          'rawTx': verified['rawTx'],
          'rawSignature': bytesToHex(signature!),
          'publicKey': secret['publicKeyHex'],
        },
      );
      final signed = Map<String, Object?>.from(assembled['data'] as Map);
      if (signed['transactionBlockBytes'] is! String ||
          signed['signature'] is! String ||
          signed['hash'] != response['txid']) {
        throw const FormatException('Invalid signed SUI transaction');
      }
      _pending = {
        ..._intent,
        'txid': signed['hash'],
        'signedTx': {...signed, 'purpose': 'suiStake'},
        'expirationEpoch': response['expirationEpoch'],
        'balanceBefore': response['balanceBefore'],
        'status': 'pending',
        'broadcastAccepted': false,
      };
      // Durable before HTTP. A timeout or page exit never starts a second signature.
      await _savePending();
      _prepared = null;
      _verified = null;
      await _broadcast();
    } catch (_) {
      _error = _pending == null
          ? t(
              '操作未完成。可重新确认；如已签名，将继续使用原交易。',
              'Operation incomplete. Retry confirmation; signed transactions are resumed.',
              '操作未完成。可重新確認；如已簽名，將繼續使用原交易。',
            )
          : t(
              '广播结果待确认，请查询状态或重试原交易，不要重复质押。',
              'Broadcast result is uncertain. Check status or resend the original transaction.',
              '廣播結果待確認，請查詢狀態或重試原交易，不要重複質押。',
            );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _schedule();
      }
    }
  }

  Future<void> _savePending() async {
    await (await ref.read(cacheRepositoryProvider.future))
        .put(widget.wallet.pendingKey, _pending!);
    ref.invalidate(suiStakingPendingProvider);
  }

  Future<void> _broadcast() async {
    await _assertWallet();
    await _savePending();
    final pending = _pending!;
    final response = await ref
        .read(walletServerBuildClientProvider)
        .broadcastSignedTransaction(
          requestId: 'sui-stake-${pending['txid'].toString().substring(0, 24)}',
          code: 'SUI',
          network: widget.wallet.network,
          signedTx: pending['signedTx']!,
          walletId: widget.wallet.walletId,
          address: widget.wallet.owner,
          assetBalanceBeforeExact: pending['balanceBefore'].toString(),
        );
    final data = response['data'] ?? response['txid'];
    final hash = data is Map ? data['txid'] ?? data['data'] : data;
    if (hash?.toString() != pending['txid']) {
      throw const FormatException('Broadcast signature mismatch');
    }
    _pending = {...pending, 'broadcastAccepted': true};
    await _savePending();
    ref.read(walletBalanceVersionProvider.notifier).notifyChanged();
  }

  void _schedule() {
    _timer?.cancel();
    if (_pending != null && !_finished) {
      _timer = Timer(
        const Duration(seconds: 4),
        () => unawaited(_checkStatus()),
      );
    }
  }

  Future<void> _checkStatus() async {
    if (_checking || _busy || _pending == null || _finished) return;
    _checking = true;
    if (mounted) setState(() {});
    try {
      final response = await ref.read(suiStakingClientProvider).request({
        'operation': 'status',
        'network': widget.wallet.network,
        'senderAddr': widget.wallet.owner,
        'txid': _pending!['txid'],
        'expirationEpoch': _pending!['expirationEpoch'],
      });
      final status = response['status'];
      if (!['confirmed', 'reverted', 'expired', 'pending'].contains(status)) {
        throw const FormatException('Unknown staking status');
      }
      _pending = {..._pending!, 'status': status};
      await _savePending();
      if (_finished) {
        ref.read(walletBalanceVersionProvider.notifier).notifyChanged();
        ref.invalidate(suiStakingSnapshotProvider);
      }
      _error = null;
    } catch (_) {
      _error = t(
        '暂时无法确认交易状态，记录已保留。',
        'Unable to confirm yet. Your transaction is saved.',
        '暫時無法確認交易狀態，紀錄已保留。',
      );
    } finally {
      _checking = false;
      if (mounted) {
        setState(() {});
        _schedule();
      }
    }
  }

  Future<void> _resend() async {
    if (_busy || _checking || _pending == null || _finished) return;
    await _checkStatus();
    if (!mounted || _finished) return;
    setState(() => _busy = true);
    try {
      await _broadcast();
      _error = null;
    } catch (_) {
      _error = t(
        '原交易仍待确认，请稍后查询。',
        'Original transaction still unconfirmed. Check again later.',
        '原交易仍待確認，請稍後查詢。',
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _schedule();
      }
    }
  }

  Future<void> _done() async {
    if (!_finished) return;
    await (await ref.read(cacheRepositoryProvider.future))
        .remove(widget.wallet.pendingKey);
    ref.invalidate(suiStakingPendingProvider);
    ref.invalidate(suiStakingSnapshotProvider);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _chooseValidator(BuildContext context) async {
    final selected = await showModalBottomSheet<SuiStakeValidator>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: assetColor(context, 0xFF181818),
      builder: (sheetContext) => SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height * .7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                t('选择验证者', 'Choose a validator', '選擇驗證者'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final validator
                      in widget.snapshot?.validators ?? <SuiStakeValidator>[])
                    ListTile(
                      leading: Icon(
                        _validator?.address == validator.address
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                      ),
                      title: Text(validator.name),
                      subtitle: Text(
                        '${shortSuiAddress(validator.address)}\n${t('佣金', 'Commission', '佣金')} ${validator.commission}% · APY ${validator.estimatedApy == null ? '—' : '${(validator.estimatedApy! * 100).toStringAsFixed(2)}%'}',
                      ),
                      onTap: () => Navigator.pop(sheetContext, validator),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (mounted && selected != null) setState(() => _validator = selected);
  }

  @override
  Widget build(BuildContext context) =>
      AssetFlowTheme(child: Builder(builder: _page));
  Widget _page(BuildContext context) {
    final secondary = assetColor(context, 0xFFA4A4A4);
    final review = _prepared != null;
    final stake = _action == 'stake';
    final showForm = !_loading && _pending == null && !review;
    return PopScope(
      canPop: !_busy,
      child: WalletPageScaffold(
        key: const Key('sui-staking-action'),
        backgroundColor: assetColor(context, 0xFF0B0B0B),
        topBar: WalletTopBar(
          title: _label,
          onBack: () {
            if (!_busy) Navigator.maybePop(context);
          },
          backgroundColor: assetColor(context, 0xFF0B0B0B),
          titleColor: assetColor(context, 0xFFF5F5F5),
          navigationIconColor: secondary,
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Row(
              children: [
                const WalletTokenIcon(primarySymbol: 'SUI', size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'SUI',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Sui · ${widget.wallet.network == "testnet" ? "Testnet" : "Mainnet"}',
                        style: TextStyle(color: secondary, fontSize: 13),
                      ),
                    ],
                  ),
                ),
                Text(
                  t('原生质押', 'NATIVE STAKING', '原生質押'),
                  style: TextStyle(color: secondary, fontSize: 11),
                ),
              ],
            ),
            const SizedBox(height: 24),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_pending != null) ...[
              Icon(
                _status == 'confirmed'
                    ? Icons.check_circle_outline
                    : Icons.hourglass_top_rounded,
                size: 48,
              ),
              const SizedBox(height: 24),
              Text(
                switch (_status) {
                  'confirmed' => t('链上交易已确认', 'Confirmed on-chain', '鏈上交易已確認'),
                  'reverted' => t('链上执行失败', 'Transaction failed', '鏈上執行失敗'),
                  'expired' => t('交易已过期', 'Transaction expired', '交易已過期'),
                  _ => t('等待链上确认', 'Waiting for confirmation', '等待鏈上確認'),
                },
                key: const Key('sui-stake-result'),
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _finished
                    ? (_status == 'confirmed'
                          ? (stake
                                ? t(
                                    '质押已提交，按链上 epoch 生效和计奖。',
                                    'Stake created. Activation and rewards follow on-chain epochs.',
                                    '質押已提交，按鏈上 epoch 生效與計獎。',
                                  )
                                : t(
                                    '本金和已结算奖励已返回当前钱包。',
                                    'Principal and settled rewards have returned to your wallet.',
                                    '本金與已結算獎勵已返回目前錢包。',
                                  ))
                          : t(
                              '本次操作未完成；链上失败可能产生网络费。',
                              'Operation did not complete. On-chain failures may incur gas fees.',
                              '本次操作未完成；鏈上失敗可能產生網路費。',
                            ))
                    : t(
                        '交易记录已保存，可以离开页面后继续查询，请勿重复签名。',
                        'Your transaction is saved. You can leave and resume later; do not sign again.',
                        '交易紀錄已儲存，可以離開頁面後繼續查詢，請勿重複簽名。',
                      ),
                style: TextStyle(color: secondary, height: 1.6),
              ),
              const SizedBox(height: 24),
              SelectableText(
                _pending!['txid'].toString(),
                style: TextStyle(color: secondary, fontSize: 12),
              ),
              const SizedBox(height: 24),
              if (_finished)
                _button(context, t('返回持仓', 'Positions', '返回持倉'), _done)
              else ...[
                _button(
                  context,
                  t('查询确认状态', 'Check status', '查詢確認狀態'),
                  _busy || _checking ? null : _checkStatus,
                ),
                if (_pending!['broadcastAccepted'] != true)
                  TextButton(
                    onPressed: _busy || _checking ? null : _resend,
                    child: Text(
                      t(
                        '重试原交易（无需签名）',
                        'Resend original transaction',
                        '重試原交易（無需簽名）',
                      ),
                    ),
                  ),
              ],
            ] else if (review) ...[
              Text(
                t('确认本次操作', 'Review this operation', '確認本次操作'),
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 24),
              _panel(
                context,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _detail(
                      context,
                      t('金额', 'Amount', '金額'),
                      '${stake ? _amount.text : suiFromMist(widget.position!.principalMist)} SUI',
                    ),
                    _detail(
                      context,
                      t('钱包地址', 'Wallet', '錢包地址'),
                      widget.wallet.owner,
                    ),
                    if (stake) ...[
                      _detail(
                        context,
                        t('验证者', 'Validator', '驗證者'),
                        _validator!.name,
                      ),
                      _detail(
                        context,
                        t('验证者地址', 'Validator address', '驗證者地址'),
                        _validator!.address,
                      ),
                    ] else ...[
                      _detail(
                        context,
                        t('质押凭证', 'Stake receipt', '質押憑證'),
                        widget.position!.objectId,
                      ),
                      _detail(
                        context,
                        t(
                          '预计赎回（含奖励，未扣 Gas）',
                          'Expected return, before gas',
                          '預計贖回（含獎勵，未扣 Gas）',
                        ),
                        '${_prepared!['expectedAmount']} SUI',
                      ),
                    ],
                    _detail(
                      context,
                      t('预计 Gas', 'Estimated gas', '預計 Gas'),
                      '${_prepared!['estimatedGas']} SUI',
                    ),
                    _detail(
                      context,
                      t('Gas 上限', 'Gas budget limit', 'Gas 上限'),
                      '${_prepared!['networkFee']} SUI',
                    ),
                    if (stake)
                      _detail(
                        context,
                        t(
                          '最多支出（金额 + Gas 上限）',
                          'Maximum wallet debit',
                          '最多支出（金額 + Gas 上限）',
                        ),
                        '${_prepared!['totalDebit']} SUI',
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                stake
                    ? t(
                        '奖励按 epoch 结算，年化浮动。提款权限属于当前钱包；每笔持仓整笔赎回。',
                        'Rewards settle by epoch; APY varies. Your wallet controls full-position redemption.',
                        '獎勵按 epoch 結算，年化浮動。提款權限屬於目前錢包；每筆持倉整筆贖回。',
                      )
                    : t(
                        '一笔交易赎回整笔本金和已结算奖励。到账以链上执行为准，Gas 从可用 SUI 支付。',
                        'One transaction redeems principal and settled rewards. Final amounts depend on execution. Gas requires available SUI.',
                        '一筆交易贖回整筆本金與已結算獎勵。到帳以鏈上執行為準，Gas 從可用 SUI 支付。',
                      ),
                style: TextStyle(color: secondary, fontSize: 13, height: 1.6),
              ),
              const SizedBox(height: 24),
              _button(
                context,
                t('确认并用卡片签名', 'Sign with card', '確認並用卡片簽名'),
                _busy ? null : _sign,
                key: const Key('sui-stake-sign'),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _prepared = null;
                        _verified = null;
                      }),
                child: Text(t('返回修改', 'Edit', '返回修改')),
              ),
            ] else if (stake) ...[
              _amountPanel(context),
              const SizedBox(height: 16),
              _validatorPanel(context),
              const SizedBox(height: 20),
              Text(
                t(
                  '最大金额预留 0.05 SUI 作为 Gas 上限，实际按链上消耗收取。质押在下个 epoch 生效，奖励按 epoch 结算。',
                  'Max reserves 0.05 SUI as a gas budget; actual gas is charged on-chain. Stake activates next epoch and rewards settle by epoch.',
                  '最大金額預留 0.05 SUI 作為 Gas 上限，實際按鏈上消耗收取。質押在下個 epoch 生效，獎勵按 epoch 結算。',
                ),
                style: TextStyle(color: secondary, fontSize: 12, height: 1.6),
              ),
            ] else if (widget.position == null) ...[
              Text(
                t(
                  '无法读取质押持仓，请返回刷新。',
                  'Position unavailable. Go back and refresh.',
                  '無法讀取質押持倉，請返回重新整理。',
                ),
              ),
            ] else ...[
              Text(
                t('赎回此笔质押', 'Redeem this position', '贖回此筆質押'),
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 24),
              _panel(
                context,
                child: Column(
                  children: [
                    _row(
                      context,
                      t('本金', 'Principal', '本金'),
                      '${suiFromMist(widget.position!.principalMist)} SUI',
                    ),
                    const SizedBox(height: 16),
                    _row(
                      context,
                      t('预计已累计奖励', 'Estimated accrued rewards', '預計已累計獎勵'),
                      widget.position!.estimatedRewardMist == null
                          ? '—'
                          : '${suiFromMist(widget.position!.estimatedRewardMist!)} SUI',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                t(
                  '整笔赎回本金和已结算奖励，无需先解除再提取。尚未生效的持仓不产生奖励。请保留可用 SUI 支付 Gas。',
                  'Redeem principal and settled rewards in one transaction. Pending stakes earn no rewards. Keep available SUI for gas.',
                  '整筆贖回本金與已結算獎勵，無需先解除再提取。尚未生效的持倉不產生獎勵。請保留可用 SUI 支付 Gas。',
                ),
                style: TextStyle(color: secondary, fontSize: 13, height: 1.6),
              ),
              if (BigInt.parse(widget.snapshot?.balanceMist ?? '0') <
                  BigInt.from(50000000))
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    t(
                      '可用余额不足 0.05 SUI Gas 预留，请补充 SUI 后刷新。',
                      'Keep at least 0.05 SUI available for gas. Add SUI and refresh.',
                      '可用餘額不足 0.05 SUI Gas 預留，請補充 SUI 後重新整理。',
                    ),
                    style: TextStyle(color: secondary, fontSize: 13),
                  ),
                ),
            ],
            if (_error != null && !showForm)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  _error!,
                  key: const Key('sui-stake-error'),
                  style: TextStyle(color: secondary, fontSize: 13),
                ),
              ),
          ],
        ),
        bottomBar: showForm
            ? Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            _error!,
                            key: const Key('sui-stake-error'),
                            style: TextStyle(color: secondary, fontSize: 12),
                          ),
                        ),
                      _button(
                        context,
                        t('核对信息', 'Review details', '核對資訊'),
                        _valid && !_busy ? _review : null,
                        key: const Key('sui-stake-review'),
                      ),
                    ],
                  ),
                ),
              )
            : null,
      ),
    );
  }

  Widget _button(
    BuildContext context,
    String label,
    VoidCallback? action, {
    Key? key,
  }) => SizedBox(
    height: 48,
    child: FilledButton(
      key: key,
      onPressed: action,
      style: FilledButton.styleFrom(
        backgroundColor: assetLight(context)
            ? const Color(0xFF000000)
            : const Color(0xFF1A1A1A),
        foregroundColor: const Color(0xFFF5F5F5),
        disabledBackgroundColor: assetColor(context, 0xFF181818),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: _busy
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(label),
    ),
  );
  Widget _panel(BuildContext context, {required Widget child, Key? key}) =>
      Material(
        key: key,
        color: assetColor(context, 0xFF181818),
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: double.infinity,
          child: Padding(padding: const EdgeInsets.all(20), child: child),
        ),
      );
  Widget _row(BuildContext context, String label, String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 12,
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(fontSize: 13),
        ),
      ),
    ],
  );
  Widget _detail(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 6),
        SelectableText(value, style: const TextStyle(fontSize: 14)),
      ],
    ),
  );
  String? get _amountIssue {
    if (_maximum < BigInt.from(1000000000)) {
      return t(
        '余额不足以支付最低 1 SUI 和 Gas 预留。',
        'Balance cannot cover 1 SUI and gas reserve.',
        '餘額不足以支付最低 1 SUI 與 Gas 預留。',
      );
    }
    if (_amount.text.isEmpty) return null;
    try {
      final n = suiToMist(_amount.text);
      if (n < BigInt.from(1000000000)) {
        return t('最低质押 1 SUI', 'Minimum stake is 1 SUI', '最低質押 1 SUI');
      }
      if (n > _maximum) {
        return t('超过可质押金额', 'Amount exceeds available balance', '超過可質押金額');
      }
    } catch (_) {
      return t(
        '请输入有效金额，最多 9 位小数。',
        'Enter a valid amount, up to 9 decimals.',
        '請輸入有效金額，最多 9 位小數。',
      );
    }
    return null;
  }

  Widget _amountPanel(BuildContext context) => _panel(
    context,
    key: const Key('sui-stake-amount-panel'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t('质押金额', 'Stake amount', '質押金額'),
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('sui-stake-amount'),
          controller: _amount,
          readOnly: _busy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.done,
          onTapOutside: (_) => FocusScope.of(context).unfocus(),
          inputFormatters: [
            TextInputFormatter.withFunction((oldValue, newValue) {
              final n = newValue.text.replaceAll(',', '.');
              return RegExp(r'^\d*\.?\d*$').hasMatch(n) && n.length <= 80
                  ? newValue.copyWith(text: n)
                  : oldValue;
            }),
          ],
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
        Text(
          'SUI',
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 16),
        Divider(
          height: 1,
          color: assetLight(context)
              ? const Color(0xFFE3E3E3)
              : const Color(0xFF292929),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                '${t('钱包余额', 'Wallet balance', '錢包餘額')}  ${suiFromMist(widget.snapshot?.balanceMist ?? '0')} SUI',
                style: TextStyle(
                  color: assetColor(context, 0xFFA4A4A4),
                  fontSize: 12,
                ),
              ),
            ),
            TextButton(
              key: const Key('sui-stake-max'),
              onPressed: _busy || _maximum <= BigInt.zero
                  ? null
                  : () {
                      final v = suiFromMist(_maximum.toString());
                      _amount.value = TextEditingValue(
                        text: v,
                        selection: TextSelection.collapsed(offset: v.length),
                      );
                    },
              child: Text(t('最大', 'Max', '最大')),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _row(
          context,
          t('最大可质押', 'Available to stake', '最大可質押'),
          '${suiFromMist(_maximum.toString())} SUI',
        ),
        const SizedBox(height: 12),
        _row(context, t('最低质押', 'Minimum stake', '最低質押'), '1 SUI'),
        if (_amountIssue != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _amountIssue!,
              key: const Key('sui-stake-amount-error'),
              style: const TextStyle(fontSize: 12, height: 1.5),
            ),
          ),
      ],
    ),
  );
  Widget _validatorPanel(BuildContext context) => _panel(
    context,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t('验证者', 'Validator', '驗證者'),
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 8),
        ListTile(
          key: const Key('sui-stake-validator'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.dns_outlined, size: 24),
          title: Text(
            _validator?.name ?? t('请选择验证者', 'Select a validator', '請選擇驗證者'),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: _busy ? null : () => _chooseValidator(context),
        ),
        if (_validator != null) ...[
          Divider(
            height: 24,
            color: assetLight(context)
                ? const Color(0xFFE3E3E3)
                : const Color(0xFF292929),
          ),
          _row(
            context,
            t(
              '历史年化 APY（已扣佣金）',
              'Historical APY, net of commission',
              '歷史年化 APY（已扣佣金）',
            ),
            _validator!.estimatedApy == null
                ? '—'
                : '${(_validator!.estimatedApy! * 100).toStringAsFixed(2)}%',
          ),
          const SizedBox(height: 12),
          _row(
            context,
            t('验证者佣金', 'Validator commission', '驗證者佣金'),
            '${_validator!.commission}%',
          ),
        ],
        const SizedBox(height: 12),
        Text(
          t(
            '基于历史质押池兑换率估算，未来收益会变化。',
            'Estimated from historical pool exchange rates. Future returns vary.',
            '基於歷史質押池兌換率估算，未來收益會變化。',
          ),
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 12,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}
