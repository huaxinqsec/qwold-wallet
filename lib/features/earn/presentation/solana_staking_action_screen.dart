import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:qwold/core/crypto/single_nonce_ed25519_signer.dart';
import 'package:qwold/core/crypto/wallet_card_mismatch_exception.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';
import 'package:qwold/features/earn/application/solana_staking_provider.dart';
import 'package:qwold/features/earn/data/solana_staking_client.dart';
import 'package:qwold/features/earn/domain/solana_staking.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/nfc_scan_bottom_sheet.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_card_pin_sheet.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SolanaStakingActionScreen extends ConsumerStatefulWidget {
  const SolanaStakingActionScreen({
    required this.wallet,
    required this.snapshot,
    required this.action,
    this.position,
    super.key,
  });
  final SolanaStakingWallet wallet;
  final SolanaStakingSnapshot? snapshot;
  final String action;
  final SolanaStakePosition? position;
  @override
  ConsumerState<SolanaStakingActionScreen> createState() =>
      _SolanaStakingActionState();
}

class _SolanaStakingActionState
    extends WalletBoundState<SolanaStakingActionScreen>
    with WidgetsBindingObserver {
  @override
  bool get locksWalletSession => true;

  final _amount = TextEditingController();
  late final String _seed =
      'stake-${List.generate(13, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
  SolanaStakeValidator? _validator;
  Map<String, Object?>? _prepared, _verified, _pending;
  String? _error;
  bool _loading = true, _busy = false, _checking = false;
  Timer? _timer;
  String t(String zh, String en, String tw) =>
      walletText(context, zh: zh, en: en, zhTw: tw);
  String get _action => _pending?['action']?.toString() ?? widget.action;
  String get _status => _pending?['status']?.toString() ?? 'pending';
  bool get _finished => ['confirmed', 'reverted', 'expired'].contains(_status);
  String get _label => switch (_action) {
    'stake' => t('质押 SOL', 'Stake SOL', '質押 SOL'),
    'deactivate' => t('解除质押', 'Unstake SOL', '解除質押'),
    _ => t('提取到钱包', 'Withdraw', '提取到錢包'),
  };
  Map<String, Object?> get _intent => {
    'purpose': 'solanaStake',
    'code': 'SOLANA',
    'network': widget.wallet.network,
    'senderAddr': widget.wallet.owner,
    'action': widget.action,
    if (widget.action == 'stake') ...{
      'amount': _amount.text.trim(),
      'seed': _seed,
      'voteAccount': _validator?.voteAccount,
    } else
      'stakeAccount': widget.position?.account,
    if (widget.action == 'withdraw')
      'withdrawLamports': widget.position?.balanceLamports,
  };
  BigInt get _maximum {
    final snapshot = widget.snapshot;
    if (snapshot?.rentLamports == null) return BigInt.zero;
    // Reserve the current fee and a little SOL for the two future exit transactions.
    final amount =
        BigInt.parse(snapshot!.balanceLamports) -
        BigInt.parse(snapshot.rentLamports!) -
        BigInt.from(20000);
    return amount.isNegative ? BigInt.zero : amount;
  }

  bool get _valid {
    if (widget.action != 'stake') return widget.position != null;
    try {
      final amount = solToLamports(_amount.text.trim());
      final minimum = widget.snapshot?.minimumLamports;
      return _validator != null &&
          minimum != null &&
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
          'rentLamports': response['rentLamports'],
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
      final response = await ref.read(solanaStakingClientProvider).request({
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
      _error = t(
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
      final response = await ref.read(solanaStakingClientProvider).request({
        ..._intent,
        'operation': 'prepare',
      });
      if (!mounted) return;
      // Re-simulate with a fresh blockhash after PIN entry; changed costs require review.
      if (response['networkFee'] != _prepared!['networkFee'] ||
          response['rentLamports'] != _prepared!['rentLamports'] ||
          response['totalDebit'] != _prepared!['totalDebit'] ||
          response['stakeAccount'] != _prepared!['stakeAccount']) {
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
          'code': 'SOLANA',
          'network': widget.wallet.network,
          'rawTx': verified['rawTx'],
          'rawSignature': bytesToHex(signature!),
          'publicKey': secret['publicKeyHex'],
        },
      );
      final signed = Map<String, Object?>.from(assembled['data'] as Map);
      if (signed['signedTx'] is! String ||
          !RegExp(r'^[1-9A-HJ-NP-Za-km-z]{80,90}$')
              .hasMatch(signed['txid'].toString())) {
        throw const FormatException('Invalid signed staking transaction');
      }
      _pending = {
        ..._intent,
        'txid': signed['txid'],
        'signedTx': signed['signedTx'],
        'lastValidBlockHeight': response['lastValidBlockHeight'],
        'balanceBefore': response['balanceBefore'],
        'stakeAccount': response['stakeAccount'],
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
    ref.invalidate(solanaStakingPendingProvider);
  }

  Future<void> _broadcast() async {
    await _assertWallet();
    await _savePending();
    final pending = _pending!;
    final response = await ref
        .read(walletServerBuildClientProvider)
        .broadcastSignedTransaction(
          requestId: 'sol-stake-${pending['txid'].toString().substring(0, 24)}',
          code: 'SOLANA',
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
      final response = await ref.read(solanaStakingClientProvider).request({
        'operation': 'status',
        'network': widget.wallet.network,
        'senderAddr': widget.wallet.owner,
        'txid': _pending!['txid'],
        'lastValidBlockHeight': _pending!['lastValidBlockHeight'],
      });
      final status = response['status'];
      if (!['confirmed', 'reverted', 'expired', 'pending'].contains(status)) {
        throw const FormatException('Unknown staking status');
      }
      _pending = {..._pending!, 'status': status};
      await _savePending();
      if (_finished) {
        ref.read(walletBalanceVersionProvider.notifier).notifyChanged();
        ref.invalidate(solanaStakingSnapshotProvider);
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
    ref.invalidate(solanaStakingPendingProvider);
    ref.invalidate(solanaStakingSnapshotProvider);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _chooseValidator() async {
    final selected = await showModalBottomSheet<SolanaStakeValidator>(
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
                      in widget.snapshot?.validators ??
                          <SolanaStakeValidator>[])
                    ListTile(
                      leading: Icon(
                        _validator?.voteAccount == validator.voteAccount
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                      ),
                      title: Text(shortSolAddress(validator.voteAccount)),
                      subtitle: Text(
                        '${t('佣金', 'Commission', '佣金')} ${validator.commission}% · APR ${validator.estimatedApr == null ? '—' : '${(validator.estimatedApr! * 100).toStringAsFixed(2)}%'}',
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
    final isStake = _action == 'stake';
    return PopScope(
      canPop: !_busy,
      child: WalletPageScaffold(
        key: const Key('solana-staking-action'),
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
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          children: [
            if (isStake && !review && _pending == null && !_loading)
              _assetHeader(context)
            else
              Text(
                widget.wallet.network == 'testnet'
                    ? 'SOLANA / DEVNET'
                    : 'SOLANA / MAINNET',
                style: TextStyle(
                  color: secondary,
                  fontSize: 11,
                  letterSpacing: 1.5,
                ),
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
                _status == 'confirmed'
                    ? t('链上交易已确认', 'Confirmed on-chain', '鏈上交易已確認')
                    : _status == 'reverted'
                    ? t('链上执行失败', 'Transaction failed on-chain', '鏈上執行失敗')
                    : _status == 'expired'
                    ? t('交易已过期', 'Transaction expired', '交易已過期')
                    : t('等待链上确认', 'Waiting for confirmation', '等待鏈上確認'),
                key: const Key('sol-stake-result'),
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _status == 'confirmed'
                    ? (_action == 'deactivate'
                          ? t(
                              '解除请求已生效。等待链上解除完成后，返回持仓提取 SOL。',
                              'Unstaking requested. Return to your position to withdraw once cooldown completes.',
                              '解除請求已生效。等待鏈上解除完成後，返回持倉提取 SOL。',
                            )
                          : _action == 'stake'
                          ? t(
                              '质押已提交，按链上周期生效和计奖。',
                              'Stake created. Activation and rewards follow on-chain epochs.',
                              '質押已提交，按鏈上週期生效與計獎。',
                            )
                          : t(
                              'SOL 已提取到当前钱包。',
                              'SOL has been withdrawn to your wallet.',
                              'SOL 已提取到目前錢包。',
                            ))
                    : _finished
                    ? t(
                        '未成功完成本次操作。失败交易可能已产生网络费。',
                        'This operation did not complete. Failed transactions may still incur network fees.',
                        '未成功完成本次操作。失敗交易可能已產生網路費。',
                      )
                    : t(
                        '可以离开页面，稍后从 SOL 质押页面继续查询。不要重复签名。',
                        'You may leave and resume from SOL staking later. Do not sign again.',
                        '可以離開頁面，稍後從 SOL 質押頁面繼續查詢。不要重複簽名。',
                      ),
                style: TextStyle(color: secondary, fontSize: 14, height: 1.7),
              ),
              const SizedBox(height: 24),
              SelectableText(
                _pending!['txid'].toString(),
                style: TextStyle(color: secondary, fontSize: 12),
              ),
              const SizedBox(height: 24),
              if (_finished)
                WalletBottomAction(
                  monochrome: true,
                  light: assetLight(context),
                  label: t('返回持仓', 'Positions', '返回持倉'),
                  onPressed: _done,
                )
              else ...[
                WalletBottomAction(
                  monochrome: true,
                  light: assetLight(context),
                  loading: _checking || _busy,
                  label: t('查询确认状态', 'Check status', '查詢確認狀態'),
                  onPressed: _checkStatus,
                ),
                if (_pending!['broadcastAccepted'] != true)
                  TextButton(
                    onPressed: _busy || _checking ? null : _resend,
                    child: Text(
                      t(
                        '重试原交易（无需签名）',
                        'Resend original transaction (no signing)',
                        '重試原交易（無需簽名）',
                      ),
                    ),
                  ),
              ],
            ] else if (review) ...[
              Text(
                t('确认本次操作', 'Review this operation', '確認本次操作'),
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 24),
              _detail(
                t('金额', 'Amount', '金額'),
                '${isStake
                    ? _amount.text
                    : widget.position == null
                    ? '—'
                    : solFromLamports(widget.position!.stakeLamports)} SOL',
              ),
              _detail(t('钱包地址', 'Wallet', '錢包地址'), widget.wallet.owner),
              _detail(
                t('质押账户', 'Stake account', '質押帳戶'),
                _prepared!['stakeAccount'].toString(),
              ),
              if (isStake)
                _detail(
                  t('验证者投票地址', 'Validator vote address', '驗證者投票地址'),
                  _validator!.voteAccount,
                ),
              if (isStake)
                _detail(
                  t('验证者佣金', 'Validator commission', '驗證者佣金'),
                  '${_validator!.commission}%',
                ),
              _detail(
                t('网络手续费', 'Network fee', '網路手續費'),
                '${_prepared!['networkFee']} SOL',
              ),
              if (isStake)
                _detail(
                  t('可退账户租金', 'Refundable account rent', '可退帳戶租金'),
                  '${solFromLamports(_prepared!['rentLamports'].toString())} SOL',
                ),
              _detail(
                _action == 'withdraw'
                    ? t('预计到账（含租金）', 'Receive, including rent', '預計到帳（含租金）')
                    : t('本次钱包支出', 'Wallet debit', '本次錢包支出'),
                '${_prepared![_action == 'withdraw' ? 'expectedAmount' : 'totalDebit']} SOL',
              ),
              const SizedBox(height: 16),
              Text(
                _action == 'deactivate'
                    ? t(
                        '本次只解除质押，不立即到账。等待结束后需另签一笔提取交易，并支付手续费。',
                        'This starts cooldown; SOL does not return immediately. Withdrawal needs a separate signature and fee.',
                        '本次只解除質押，不立即到帳。等待結束後需另簽一筆提取交易，並支付手續費。',
                      )
                    : isStake
                    ? t(
                        '提款权限属于当前钱包。奖励按周期复投，年化会变化。每笔质押按整笔解除及提取。',
                        'Your wallet controls withdrawals. Rewards compound by epoch; rates vary. Each position is unstaked and withdrawn in full.',
                        '提款權限屬於目前錢包。獎勵按週期複投，年化會變化。每筆質押按整筆解除及提取。',
                      )
                    : t(
                        '本金、已累计奖励及账户租金将返回当前钱包；手续费另从可用 SOL 支付。',
                        'Principal, accumulated rewards and rent return to this wallet. Fees are paid from available SOL.',
                        '本金、已累計獎勵與帳戶租金將返回目前錢包；手續費另從可用 SOL 支付。',
                      ),
                style: TextStyle(color: secondary, fontSize: 13, height: 1.7),
              ),
              const SizedBox(height: 24),
              WalletBottomAction(
                key: const Key('sol-stake-sign'),
                monochrome: true,
                light: assetLight(context),
                loading: _busy,
                label: t('确认并用卡片签名', 'Sign with card', '確認並用卡片簽名'),
                onPressed: _sign,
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
            ] else ...[
              if (isStake) ...[
                _amountPanel(context),
                const SizedBox(height: 16),
                _validatorPanel(context),
                const SizedBox(height: 24),
                _stakingNote(context),
              ] else ...[
                Text(
                  _label,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 24),
                _detail(
                  t('质押账户', 'Stake account', '質押帳戶'),
                  widget.position?.account ?? '—',
                ),
                _detail(
                  t('质押权益', 'Staking balance', '質押權益'),
                  '${widget.position == null ? '—' : solFromLamports(widget.position!.stakeLamports)} SOL',
                ),
                Text(
                  _action == 'deactivate'
                      ? t(
                          '整笔解除当前持仓，其他质押不受影响。解除完成后可提取，实际等待以链上状态为准。',
                          'Unstake this entire position. Other positions are unaffected. Withdrawal becomes available after on-chain cooldown.',
                          '整筆解除目前持倉，其他質押不受影響。解除完成後可提取，實際等待以鏈上狀態為準。',
                        )
                      : t(
                          '提取整笔持仓，并退回账户租金。',
                          'Withdraw the entire position and recover account rent.',
                          '提取整筆持倉，並退回帳戶租金。',
                        ),
                  style: TextStyle(color: secondary, height: 1.7),
                ),
              ],
              if (!isStake) ...[
                const SizedBox(height: 24),
                WalletBottomAction(
                  key: const Key('sol-stake-review'),
                  monochrome: true,
                  light: assetLight(context),
                  loading: _busy,
                  label: t('查看确认信息', 'Review', '查看確認資訊'),
                  onPressed: _valid && !_loading ? _review : null,
                ),
              ],
            ],
            if (_error != null &&
                !(isStake && !_loading && !review && _pending == null))
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  _error!,
                  key: const Key('sol-stake-error'),
                  style: TextStyle(color: secondary, fontSize: 13, height: 1.6),
                ),
              ),
          ],
        ),
        bottomBar: isStake && !_loading && !review && _pending == null
            ? _reviewBar(context)
            : null,
      ),
    );
  }

  Widget _assetHeader(BuildContext context) => Row(
    children: [
      const WalletTokenIcon(primarySymbol: 'SOL', size: 40),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SOL',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              widget.wallet.network == 'testnet'
                  ? 'Solana · Devnet'
                  : 'Solana · Mainnet',
              style: TextStyle(
                color: assetColor(context, 0xFFA4A4A4),
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          t('原生质押', 'NATIVE STAKING', '原生質押'),
          textAlign: TextAlign.end,
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 11,
            letterSpacing: 1.2,
          ),
        ),
      ),
    ],
  );

  Widget _panel(BuildContext context, {required Widget child, Key? key}) =>
      Container(
        key: key,
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: assetColor(context, 0xFF181818),
          borderRadius: BorderRadius.circular(16),
        ),
        child: child,
      );

  String? get _amountIssue {
    final minimum = widget.snapshot?.minimumLamports;
    if (minimum != null && _maximum < BigInt.parse(minimum)) {
      return t(
        '余额不足以支付最低质押额、账户租金和预留手续费。',
        'Balance cannot cover the minimum stake, account rent and fee reserve.',
        '餘額不足以支付最低質押額、帳戶租金與預留手續費。',
      );
    }
    if (_amount.text.isEmpty) return null;
    BigInt amount;
    try {
      amount = solToLamports(_amount.text);
    } catch (_) {
      return t(
        '请输入有效金额，最多支持 9 位小数。',
        'Enter a valid amount with up to 9 decimals.',
        '請輸入有效金額，最多支援 9 位小數。',
      );
    }
    if (minimum != null && amount < BigInt.parse(minimum)) {
      final value = solFromLamports(minimum);
      return t(
        '最低质押 $value SOL',
        'Minimum stake is $value SOL',
        '最低質押 $value SOL',
      );
    }
    if (amount > _maximum) {
      return t(
        '金额超过最大可质押额。',
        'Amount exceeds the maximum available to stake.',
        '金額超過最大可質押額。',
      );
    }
    return null;
  }

  Widget _amountPanel(BuildContext context) {
    final secondary = assetColor(context, 0xFFA4A4A4);
    final issue = _amountIssue;
    return _panel(
      context,
      key: const Key('sol-stake-amount-panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('质押金额', 'Stake amount', '質押金額'),
            style: TextStyle(color: secondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('sol-stake-amount'),
            controller: _amount,
            readOnly: _busy,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            onTapOutside: (_) => FocusScope.of(context).unfocus(),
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
          Text('SOL', style: TextStyle(color: secondary, fontSize: 13)),
          const SizedBox(height: 16),
          Divider(
            color: assetLight(context)
                ? const Color(0xFFE3E3E3)
                : const Color(0xFF292929),
            height: 1,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${t('钱包余额', 'Wallet balance', '錢包餘額')}  ${widget.snapshot == null ? '—' : solFromLamports(widget.snapshot!.balanceLamports)} SOL',
                  key: const Key('sol-stake-wallet-balance'),
                  style: TextStyle(color: secondary, fontSize: 12),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('sol-stake-max'),
                onPressed: _busy || _maximum <= BigInt.zero
                    ? null
                    : () {
                        final value = solFromLamports(_maximum.toString());
                        _amount.value = TextEditingValue(
                          text: value,
                          selection: TextSelection.collapsed(
                            offset: value.length,
                          ),
                        );
                      },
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
                  t('最大', 'Max', '最大'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _compactRow(
            context,
            t('最大可质押', 'Available to stake', '最大可質押'),
            '${solFromLamports(_maximum.toString())} SOL',
          ),
          const SizedBox(height: 12),
          _compactRow(
            context,
            t('最低质押', 'Minimum stake', '最低質押'),
            '${widget.snapshot?.minimumLamports == null ? '—' : solFromLamports(widget.snapshot!.minimumLamports!)} SOL',
          ),
          if (issue != null) ...[
            const SizedBox(height: 12),
            Text(
              issue,
              key: const Key('sol-stake-amount-error'),
              style: const TextStyle(fontSize: 12, height: 1.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _compactRow(BuildContext context, String label, String value) => Row(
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
          style: const TextStyle(
            fontSize: 12,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    ],
  );

  Widget _validatorPanel(BuildContext context) {
    final secondary = assetColor(context, 0xFFA4A4A4);
    return _panel(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('验证者', 'Validator', '驗證者'),
            style: TextStyle(color: secondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          InkWell(
            key: const Key('sol-stake-validator'),
            onTap: _busy ? null : _chooseValidator,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.dns_outlined, size: 24, color: secondary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _validator == null
                          ? t('请选择验证者', 'Select a validator', '請選擇驗證者')
                          : shortSolAddress(_validator!.voteAccount),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right_rounded, size: 22, color: secondary),
                ],
              ),
            ),
          ),
          if (_validator != null) ...[
            const SizedBox(height: 12),
            Divider(
              color: assetLight(context)
                  ? const Color(0xFFE3E3E3)
                  : const Color(0xFF292929),
              height: 1,
            ),
            const SizedBox(height: 16),
            _compactRow(
              context,
              t('预计年化 APR', 'Estimated APR', '預計年化 APR'),
              _validator!.estimatedApr == null
                  ? '—'
                  : '${(_validator!.estimatedApr! * 100).toStringAsFixed(2)}%',
            ),
            const SizedBox(height: 12),
            _compactRow(
              context,
              t('验证者佣金', 'Validator commission', '驗證者佣金'),
              '${_validator!.commission}%',
            ),
          ],
          const SizedBox(height: 12),
          Text(
            t(
              '正常投票 · 佣金不高于 10% · 年化浮动',
              'Active voting · Up to 10% commission · Variable APR',
              '正常投票 · 佣金不高於 10% · 年化浮動',
            ),
            style: TextStyle(color: secondary, fontSize: 12, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _stakingNote(BuildContext context) {
    final secondary = assetColor(context, 0xFFA4A4A4);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded, color: secondary, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            t(
              '最大金额预留账户租金和 0.00002 SOL 手续费。奖励按周期结算；赎回需先解除质押，等待链上完成后再提取。下一步核对费用，尚不签名。',
              'Max reserves account rent and 0.00002 SOL for fees. Rewards follow epochs. To withdraw, unstake and wait for on-chain cooldown first. Next, review fees before signing.',
              '最大金額預留帳戶租金與 0.00002 SOL 手續費。獎勵按週期結算；贖回需先解除質押，等待鏈上完成後再提取。下一步核對費用，尚不簽名。',
            ),
            style: TextStyle(color: secondary, fontSize: 12, height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _reviewBar(BuildContext context) {
    final light = assetLight(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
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
                  key: const Key('sol-stake-error'),
                  style: TextStyle(
                    color: assetColor(context, 0xFFA4A4A4),
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ),
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const Key('sol-stake-review'),
                onPressed: _valid && !_busy ? _review : null,
                style: FilledButton.styleFrom(
                  backgroundColor: light
                      ? const Color(0xFF000000)
                      : const Color(0xFF1A1A1A),
                  foregroundColor: const Color(0xFFF5F5F5),
                  disabledBackgroundColor: light
                      ? const Color(0xFFE3E3E3)
                      : const Color(0xFF181818),
                  disabledForegroundColor: assetColor(context, 0xFFA4A4A4),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        t('核对质押信息', 'Review stake details', '核對質押資訊'),
                        textAlign: TextAlign.center,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detail(String label, String value) => Padding(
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
        SelectableText(
          value,
          style: const TextStyle(
            fontSize: 14,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}
