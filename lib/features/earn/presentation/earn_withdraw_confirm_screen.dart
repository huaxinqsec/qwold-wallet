import 'dart:async';
import 'dart:convert';

import 'package:qwold/core/crypto/single_nonce_secp256k1_signer.dart';
import 'package:qwold/core/crypto/wallet_card_mismatch_exception.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';
import 'package:qwold/features/earn/application/earn_activity_provider.dart';
import 'package:qwold/features/earn/application/earn_deposit_balance.dart';
import 'package:qwold/features/earn/application/earn_earnings_provider.dart';
import 'package:qwold/features/earn/application/earn_positions_provider.dart';
import 'package:qwold/features/earn/application/earn_withdraw_pending.dart';
import 'package:qwold/features/earn/data/earn_withdraw_client.dart';
import 'package:qwold/features/earn/domain/earn_position.dart';
import 'package:qwold/features/earn/presentation/earn_position_icon.dart';
import 'package:qwold/features/earn/presentation/earn_transaction_explorer.dart';
import 'package:qwold/features/earn/presentation/earn_withdraw_amount.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/nfc_scan_bottom_sheet.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_card_pin_sheet.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class EarnWithdrawConfirmScreen extends ConsumerStatefulWidget {
  const EarnWithdrawConfirmScreen({
    required this.walletId,
    required this.position,
    required this.amount,
    required this.withdrawAll,
    super.key,
  });
  final String walletId;
  final EarnPosition position;
  final String amount;
  final bool withdrawAll;
  @override
  ConsumerState<EarnWithdrawConfirmScreen> createState() =>
      _EarnWithdrawConfirmState();
}

class _EarnWithdrawConfirmState
    extends WalletBoundState<EarnWithdrawConfirmScreen>
    with WidgetsBindingObserver {
  @override
  bool get locksWalletSession => true;

  bool _busy = true;
  String? _error;
  Map<String, Object?>? _prepared;
  Map<String, Object?>? _verified;
  Map<String, Object?>? _pending;
  Map<String, dynamic>? _secrets;
  String get _walletId => widget.walletId;
  String? _confirmedAmount;
  String? _txid;
  Timer? _poll;
  bool _polling = false;
  bool _broadcasting = false;
  bool _broadcastFailed = false;
  late bool _withdrawAllMode = widget.withdrawAll;
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  bool _confirmed = false;
  bool _reverted = false;
  String get _amount => _pending?['amount']?.toString() ?? widget.amount;
  String get _sender =>
      _pending?['senderAddr']?.toString() ?? widget.position.owner;
  int get _decimals =>
      int.parse((_pending?['decimals'] ?? widget.position.decimals).toString());
  String get _cacheKey => earnWithdrawCacheKey(_walletId, widget.position);
  bool get _withdrawAll =>
      _pending?['withdrawAll'] as bool? ?? _withdrawAllMode;
  String t(String zh, String en, String tw) =>
      walletText(context, zh: zh, en: en, zhTw: tw);
  Map<String, Object?> get _intent => {
    'chainId': widget.position.asset.networkId.toString(),
    'marketAddress': widget.position.asset.marketAddress,
    'contractAddress': widget.position.asset.address,
    'senderAddr': _sender,
    'amount': _amount,
    'decimals': _decimals,
    'withdrawAll': _withdrawAll,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _pending != null &&
        !_busy &&
        !_polling) {
      unawaited(_load());
    }
  }

  void _finish() => Navigator.of(context).pop(true);

  Future<void> _ensureWallet() async {
    if (ref.read(walletNetworkProvider) != WalletNetwork.mainnet) {
      throw StateError(t('请切换到主网', 'Switch to mainnet', '請切換至主網'));
    }
    walletSession.check();
    final wallet = await walletSession.wallet;
    walletSession.check();
    if (wallet == null || wallet.id != _walletId) {
      throw StateError(
        t('钱包已切换，请重新进入', 'Wallet changed. Reopen this page.', '錢包已切換，請重新進入'),
      );
    }
    final addresses = await ref.read(addressRepositoryProvider.future);
    final owned = await addresses.listForWallet(
      wallet.id,
      network: WalletNetwork.mainnet,
    );
    if (!earnEvmOwnerAddresses(
      owned,
      WalletNetwork.mainnet,
    ).contains(_sender.trim().toLowerCase())) {
      throw StateError('Withdrawal account is not owned by this wallet');
    }
  }

  Future<void> _load() async {
    if (_polling) return;
    _poll?.cancel();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _ensureWallet();
      final pending = await ref.read(earnWithdrawPendingLoaderProvider)(
        _cacheKey,
      );
      if (pending != null) {
        _pending = Map<String, Object?>.from(pending);
        _txid = _pending!['txid']?.toString();
        if (_pending!['withdrawAll'] is! bool) {
          throw const FormatException('Invalid withdrawal recovery data');
        }
        _withdrawAllMode = _pending!['withdrawAll']! as bool;
      }
      await _ensureWallet();
      if (_pending != null) {
        if (_pending!['broadcastAccepted'] != true ||
            _pending!['status'] == 'confirmed' ||
            _pending!['status'] == 'reverted') {
          await _checkStatus();
        }
      } else {
        await _prepare();
      }
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) {
      setState(() => _busy = false);
      if (_pending != null) _schedulePoll();
    }
  }

  Future<void> _prepare() async {
    await _ensureWallet();
    _prepared = null;
    _verified = null;
    final bytes = await ref
        .read(secureStorageProvider)
        .read('wallet-secrets-v1:$_walletId');
    if (bytes == null) {
      throw StateError('Wallet signing material is unavailable');
    }
    _secrets = Map<String, dynamic>.from(
      jsonDecode(String.fromCharCodes(bytes)) as Map,
    );
    final response = await ref.read(earnWithdrawClientProvider).request({
      ..._intent,
      'operation': 'prepare',
    });
    if (!mounted) return;
    final action = response['action']?.toString();
    if (action != 'withdraw') {
      throw const FormatException('Invalid withdrawal action');
    }
    final verified = await ref.read(blockchainSdkApiProvider).call(
      'verifyCommonServerTransaction',
      {
        'intent': {
          ..._intent,
          'code': 'EVM',
          'network': 'mainnet',
          'purpose': 'aaveWithdraw',
          'action': action,
          'receiverAddr': _sender,
          'publicKey': _secrets!['secp256k1PublicKeyHex'],
          'maximumFee': response['transactionFee'],
        },
        'response': response,
      },
    );
    final fee = response['networkFee']?.toString() ?? '';
    if (!isEarnDecimal(fee) ||
        compareEarnAmounts(fee, response['transactionFee'].toString()) < 0) {
      throw const FormatException('Invalid network fee');
    }
    final expected = response['expectedAmount']?.toString() ?? '';
    final remaining = response['remainingBalance']?.toString() ?? '';
    if (!isEarnDepositAmount(expected) ||
        !isEarnDecimal(remaining) ||
        (!_withdrawAll && compareEarnAmounts(expected, _amount) != 0) ||
        (_withdrawAll && compareEarnAmounts(remaining, '0') != 0)) {
      throw const FormatException('Invalid withdrawal estimate');
    }
    _prepared = response;
    _verified = verified;
    _reverted = false;
    _txid = null;
  }

  Future<void> _checkStatus() async {
    final cachedStatus = _pending!['status'];
    final response = cachedStatus == 'confirmed' || cachedStatus == 'reverted'
        ? <String, Object?>{
            'status': cachedStatus,
            'amount': _pending!['confirmedAmount'],
          }
        : await ref.read(earnWithdrawClientProvider).request({
            ..._intent,
            'operation': 'status',
            'txid': _pending!['txid'],
          });
    if (!mounted) return;
    final status = response['status'];
    _error = null;
    if (status == 'pending') {
      _schedulePoll();
      return;
    }
    if (!['confirmed', 'reverted'].contains(status)) {
      throw const FormatException('Invalid withdrawal transaction status');
    }
    if (status == 'confirmed') {
      final amount = response['amount']?.toString() ?? '';
      if (!isEarnDepositAmount(amount) ||
          (!_withdrawAll && compareEarnAmounts(amount, _amount) != 0)) {
        throw const FormatException('Invalid confirmed withdrawal amount');
      }
      _confirmedAmount = amount;
    }
    _poll?.cancel();
    final cache = await ref.read(cacheRepositoryProvider.future);
    await cache.remove(_cacheKey);
    ref.invalidate(earnPendingWithdrawalsProvider(_walletId));
    _pending = null;
    ref.read(walletBalanceVersionProvider.notifier).notifyChanged();
    if (status == 'reverted') {
      _reverted = true;
      _prepared = null;
      _verified = null;
      throw StateError(
        t(
          '交易执行失败，未完成提取。网络费可能已扣除，请查询后重试。',
          'Withdrawal reverted. Network fees may have been charged. Reload before retrying.',
          '交易執行失敗，未完成提取。網路費可能已扣除，請查詢後重試。',
        ),
      );
    }
    _confirmed = true;
    ref.invalidate(earnPositionsProvider(_walletId));
    ref.invalidate(earnEarningsProvider(_walletId));
    ref.invalidate(earnActivityRefreshProvider);
  }

  Future<void> _submit() async {
    final prepared = _prepared;
    final verified = _verified;
    if (_busy || prepared == null || verified == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _ensureWallet();
      // Re-simulate before card signing; a changed action/fee needs a new confirmation.
      final oldFee = prepared['networkFee'].toString();
      final oldAmount = prepared['expectedAmount'].toString();
      await _prepare();
      if (!mounted || _prepared == null) return;
      if ((_withdrawAll &&
              compareEarnAmounts(
                    _prepared!['expectedAmount'].toString(),
                    oldAmount,
                  ) <
                  0) ||
          compareEarnAmounts(_prepared!['networkFee'].toString(), oldFee) > 0) {
        _error = t(
          '网络费或预计到账金额已变化，请核对后再次确认。',
          'Fees or expected proceeds changed. Review and confirm again.',
          '網路費或預計到帳金額已變化，請核對後再次確認。',
        );
        return;
      }
      final pin = await showWalletCardPinSheet(context);
      if (!mounted || pin == null) return;
      await _ensureWallet();
      if (!mounted) return;
      final current = _verified!;
      final raw = Map<String, Object?>.from(current['rawTx'] as Map);
      final digest = (current['signDataHex'] ?? raw['signDataHex']).toString();
      final publicKey = _secrets!['secp256k1PublicKeyHex'].toString();
      final shares = (_secrets!['secp256k1AppShares'] as Map).map(
        (key, value) => MapEntry(
          int.parse(key.toString()),
          (value as Map).map((k, v) => MapEntry(k.toString(), v.toString())),
        ),
      );
      Uint8List? signature;
      await showNfcScanBottomSheet(
        context: context,
        title: t('签名提取交易', 'Sign withdrawal', '簽名提取交易'),
        hint: t(
          '请贴近本钱包卡片，保持至签名完成',
          'Hold a card from this wallet until signing completes',
          '請貼近本錢包卡片，保持至簽名完成',
        ),
        cancelLabel: t('取消', 'Cancel', '取消'),
        operation: (detected) async {
          final client = SingleNonceCardClient(
            ref.read(walletNfcPlatformProvider),
          );
          var success = false;
          String? failure;
          try {
            await client.connectAndSelect(onCardDetected: detected);
            await client.verifyPin(pin);
            signature = await SingleNonceSecp256k1Signer.coSign(
              client: client,
              publicKeyHex: publicKey,
              appShares: shares,
              digest: hexToBytes(digest),
              chainCode: 'EVM',
            );
            success = true;
          } on WalletCardMismatchException {
            failure = 'wrongWallet';
            rethrow;
          } finally {
            await client.close(
              successful: success,
              failureReason: failure,
              successMessage: NfcSuccessMessage.read,
            );
          }
        },
        showIosProcessingOverlay: true,
      );
      if (!mounted || signature == null) return;
      final assembled = await ref.read(blockchainSdkApiProvider).call(
        'buildCommonSignedTx',
        {
          'code': 'EVM',
          'network': 'mainnet',
          'chainId': widget.position.asset.networkId.toString(),
          'rawTx': raw,
          'rawSignature': '0x${bytesToHex(signature!)}',
          'publicKey': publicKey.startsWith('0x') ? publicKey : '0x$publicKey',
        },
      );
      final data = Map<String, Object?>.from(assembled['data'] as Map);
      final txid = data['txid']?.toString();
      final signedTx = data['signedTx'];
      if (txid == null ||
          !RegExp(r'^0x[0-9a-fA-F]{64}$').hasMatch(txid) ||
          signedTx is! String) {
        throw const FormatException('Invalid signed transaction');
      }
      _txid = txid;
      _pending = {
        ..._intent,
        'action': 'withdraw',
        'position': widget.position.toJson(),
        'txid': txid,
        'signedTx': signedTx,
        'assetBalanceBefore': _prepared!['assetBalanceBefore'],
      };
      // Persist before HTTP so timeouts cannot create a second withdrawal.
      await (await ref.read(cacheRepositoryProvider.future))
          .put(_cacheKey, _pending!);
      ref.invalidate(earnPendingWithdrawalsProvider(_walletId));
      _prepared = null;
      _verified = null;
      await _broadcast();
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_pending != null) _schedulePoll();
      }
    }
  }

  Future<void> _broadcast() async {
    final pending = _pending!;
    await _ensureWallet();
    await (await ref.read(cacheRepositoryProvider.future))
        .put(_cacheKey, pending);
    ref.invalidate(earnPendingWithdrawalsProvider(_walletId));
    if (mounted) setState(() => _broadcasting = true);
    try {
      final response = await ref
          .read(walletServerBuildClientProvider)
          .broadcastSignedTransaction(
            code: 'EVM',
            network: 'mainnet',
            chainId: widget.position.asset.networkId.toString(),
            signedTx: pending['signedTx']!,
            walletId: _walletId,
            address: _sender,
            contractAddress: widget.position.asset.address,
            assetBalanceBeforeExact: pending['assetBalanceBefore'].toString(),
          );
      final returnedHash =
          response['txid'] ??
          response['txId'] ??
          response['transactionId'] ??
          response['hash'];
      if (returnedHash is! String ||
          returnedHash.toLowerCase() !=
              pending['txid'].toString().toLowerCase()) {
        throw const FormatException('Broadcast transaction hash mismatch');
      }
      _pending = {...pending, 'broadcastAccepted': true};
      await (await ref.read(cacheRepositoryProvider.future))
          .put(_cacheKey, _pending!);
      ref.invalidate(earnPendingWithdrawalsProvider(_walletId));
      _broadcastFailed = false;
    } catch (_) {
      _broadcastFailed = true;
      rethrow;
    } finally {
      if (mounted) setState(() => _broadcasting = false);
    }
  }

  void _schedulePoll() {
    _poll?.cancel();
    _poll = Timer(const Duration(seconds: 4), () async {
      if (!mounted || _pending == null || _busy || _polling) {
        if (mounted && _pending != null) _schedulePoll();
        return;
      }
      setState(() => _polling = true);
      try {
        await _ensureWallet();
        await _checkStatus();
      } catch (error) {
        _error = error.toString();
        if (mounted && _pending != null) _schedulePoll();
      }
      _polling = false;
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) => AssetFlowTheme(
    child: Builder(
      builder: (context) {
        if (_confirmed ||
            (_pending?['broadcastAccepted'] == true && !_broadcasting)) {
          return _success(context);
        }
        final secondary = assetColor(context, 0xFFA4A4A4);
        final pending = _pending != null;
        final ready = _prepared != null && _verified != null;
        final headline = _reverted
            ? t('提取未完成', 'Withdrawal failed', '提取未完成')
            : pending
            ? (_broadcasting
                  ? t('正在提交交易', 'Submitting transaction', '正在提交交易')
                  : t('等待链上确认', 'Awaiting confirmation', '等待鏈上確認'))
            : t('确认提取', 'Confirm withdrawal', '確認提取');
        final amount =
            _confirmedAmount ??
            _prepared?['expectedAmount']?.toString() ??
            _amount;
        return PopScope(
          canPop: !_busy,
          child: WalletPageScaffold(
            key: const Key('earn-withdraw-confirm-screen'),
            backgroundColor: assetColor(context, 0xFF0B0B0B),
            topBar: WalletTopBar(
              title: t(
                '提取 ${widget.position.asset.symbol}',
                'Withdraw ${widget.position.asset.symbol}',
                '提取 ${widget.position.asset.symbol}',
              ),
              onBack: () {
                if (!_busy) Navigator.maybePop(context);
              },
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
              children: [
                Row(
                  children: [
                    EarnPositionIcon(position: widget.position),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.position.asset.symbol,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.position.networkName,
                            style: TextStyle(color: secondary, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      'AAVE V3',
                      style: TextStyle(
                        color: secondary,
                        fontSize: 11,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 32),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Container(
                    key: ValueKey(pending ? 'pending' : 'review'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: assetColor(context, 0xFF181818),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              _reverted
                                  ? Icons.info_outline
                                  : pending
                                  ? Icons.schedule_outlined
                                  : Icons.south_west_rounded,
                              size: 20,
                              color: secondary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                headline,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: secondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        EarnWithdrawAmount(
                          amount: amount,
                          symbol: widget.position.asset.symbol,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.position.asset.symbol,
                          style: TextStyle(fontSize: 16, color: secondary),
                        ),
                        if (_withdrawAll) ...[
                          const SizedBox(height: 20),
                          Text(
                            t(
                              '全部提取 · 包含执行时已累积的利息',
                              'Withdraw all · includes accrued interest at execution',
                              '全部提取 · 包含執行時已累積的利息',
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              color: secondary,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                _detail(
                  context,
                  t('网络', 'Network', '網路'),
                  '${widget.position.networkName} · ${widget.position.asset.networkId}',
                ),
                if (ready && !pending && !_confirmed) ...[
                  _detail(
                    context,
                    t('提取后存款', 'Remaining supplied', '提取後存款'),
                    '${_prepared!['remainingBalance']} ${widget.position.asset.symbol}',
                  ),
                  _detail(
                    context,
                    t('预计网络费上限', 'Estimated network fee limit', '預計網路費上限'),
                    '${_prepared!['networkFee']} ${_prepared!['nativeSymbol']}',
                  ),
                ],
                _detail(
                  context,
                  t('接收账户', 'Receiving account', '接收帳戶'),
                  _sender,
                ),
                if (!pending && !_confirmed)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: EdgeInsets.zero,
                    title: Text(
                      t('合约详情', 'Contract details', '合約詳情'),
                      style: TextStyle(fontSize: 13, color: secondary),
                    ),
                    children: [
                      _detail(
                        context,
                        t('市场地址', 'Market address', '市場地址'),
                        widget.position.asset.marketAddress,
                      ),
                      _detail(
                        context,
                        t('资产合约', 'Asset contract', '資產合約'),
                        widget.position.asset.address,
                      ),
                    ],
                  ),
                const SizedBox(height: 16),
                Text(
                  pending
                      ? t(
                          '签名已完成，正在自动确认提取结果，无需再次操作。确认成功后将自动显示结果，请勿重复提取。',
                          'Signed. We’re checking your withdrawal automatically. The result will appear once confirmed. Do not withdraw again.',
                          '簽名已完成，正在自動確認提取結果，無需再次操作。確認成功後將自動顯示結果，請勿重複提取。',
                        )
                      : t(
                          '提取至本钱包，网络费由链上原生币支付。预计到账以链上执行结果为准。',
                          'Withdraw to this wallet. Network fees are paid in the native asset. Final proceeds depend on on-chain execution.',
                          '提取至本錢包，網路費由鏈上原生幣支付。預計到帳以鏈上執行結果為準。',
                        ),
                  style: TextStyle(color: secondary, fontSize: 13, height: 1.6),
                ),
                if (pending) ...[
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      color: secondary,
                      backgroundColor: assetColor(context, 0xFF222222),
                    ),
                  ),
                ],
                if (_txid != null) ...[
                  const SizedBox(height: 24),
                  _detail(
                    context,
                    t('交易哈希', 'Transaction hash', '交易雜湊'),
                    _txid!,
                  ),
                  TextButton.icon(
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: _txid!)),
                    icon: const Icon(Icons.copy_outlined, size: 16),
                    label: Text(t('复制哈希', 'Copy hash', '複製雜湊')),
                  ),
                  if (pending && (_error != null || _broadcastFailed))
                    TextButton(
                      key: const Key('earn-withdraw-rebroadcast'),
                      onPressed: _busy || _polling
                          ? null
                          : () async {
                              setState(() {
                                _busy = true;
                                _error = null;
                              });
                              try {
                                await _ensureWallet();
                                await _checkStatus();
                                if (_pending != null) await _broadcast();
                              } catch (error) {
                                _error = error.toString();
                              } finally {
                                if (mounted) {
                                  setState(() => _busy = false);
                                  if (_pending != null) _schedulePoll();
                                }
                              }
                            },
                      child: Text(
                        t(
                          '重新广播同一笔交易',
                          'Rebroadcast the same transaction',
                          '重新廣播同一筆交易',
                        ),
                      ),
                    ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 24),
                  Text(
                    _error!,
                    key: const Key('earn-withdraw-error'),
                    style: TextStyle(color: secondary, height: 1.5),
                  ),
                ],
                if (_busy) ...[
                  const SizedBox(height: 16),
                  Text(
                    t('正在处理…', 'Processing…', '正在處理…'),
                    style: TextStyle(color: secondary),
                  ),
                ],
              ],
            ),
            bottomBar: SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(24, 12, 24, 16),
              child: WalletBottomAction(
                key: const Key('earn-withdraw-confirm'),
                subdued: !assetLight(context),
                light: assetLight(context),
                onPressed: _busy
                    ? null
                    : pending
                    ? () => Navigator.maybePop(context)
                    : !ready
                    ? _load
                    : _submit,
                label: _busy
                    ? t('正在处理…', 'Processing…', '正在處理…')
                    : pending
                    ? t('暂时离开', 'Leave for now', '暫時離開')
                    : !ready
                    ? t('重新查询', 'Retry', '重新查詢')
                    : t('确认并贴卡签名', 'Sign with card', '確認並貼卡簽名'),
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _success(BuildContext context) {
    final secondary = assetColor(context, 0xFFA4A4A4);
    final txid = _txid!;
    final explorer = earnTransactionExplorerUrl(
      widget.position.asset.networkId,
      txid,
    );
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _finish();
      },
      child: WalletPageScaffold(
        key: ValueKey(
          _confirmed
              ? 'earn-withdraw-success-screen'
              : 'earn-withdraw-submitted-screen',
        ),
        backgroundColor: assetColor(context, 0xFF0B0B0B),
        topBar: WalletTopBar(
          title: t('提取结果', 'Withdrawal result', '提取結果'),
          onBack: _finish,
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
          children: [
            TweenAnimationBuilder<double>(
              duration: const Duration(milliseconds: 200),
              tween: Tween(begin: 0, end: 1),
              builder: (context, value, child) =>
                  Opacity(opacity: value, child: child),
              child: Column(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 64,
                    color: assetColor(context, 0xFFF5F5F5),
                  ),
                  const SizedBox(height: 20),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _confirmed
                          ? t('提取成功', 'Withdrawal successful', '提取成功')
                          : t('提取已提交', 'Withdrawal submitted', '提取已提交'),
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _confirmed
                        ? t(
                            '资产已返回本钱包',
                            'Assets returned to your wallet',
                            '資產已返回本錢包',
                          )
                        : t(
                            '交易已发送，链上确认将在后台完成',
                            'Transaction sent. Confirmation continues in the background.',
                            '交易已發送，鏈上確認將在背景完成',
                          ),
                    style: TextStyle(color: secondary, fontSize: 14),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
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
                    _confirmed
                        ? t('实际到账', 'Amount received', '實際到帳')
                        : t('预计到账', 'Estimated amount', '預計到帳'),
                    style: TextStyle(color: secondary, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  EarnWithdrawAmount(
                    amount: _confirmedAmount ?? _amount,
                    symbol: widget.position.asset.symbol,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.position.asset.symbol,
                    style: TextStyle(color: secondary, fontSize: 18),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    _confirmed
                        ? t('已在链上确认', 'Confirmed on-chain', '已在鏈上確認')
                        : t(
                            '已提交 · 等待链上确认',
                            'Submitted · awaiting confirmation',
                            '已提交 · 等待鏈上確認',
                          ),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _confirmed
                        ? t(
                            '余额、持仓及收益正在同步，请勿重复提取。',
                            'Balances, positions and earnings are syncing. Do not withdraw again.',
                            '餘額、持倉及收益正在同步，請勿重複提取。',
                          )
                        : t(
                            '可以点击完成，无需停留等待。可在我的理财查看结果，请勿重复提取。',
                            'You can tap Done now. Track the result in My Earn. Do not withdraw again.',
                            '可以點擊完成，無需停留等待。可在我的理財查看結果，請勿重複提取。',
                          ),
                    style: TextStyle(
                      color: secondary,
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(
                t(
                  '暂未更新确认状态，交易仍在后台跟踪。',
                  'Confirmation status unavailable. Tracking continues in the background.',
                  '暫未更新確認狀態，交易仍在背景追蹤。',
                ),
                key: const Key('earn-withdraw-error'),
              ),
            ],
            const SizedBox(height: 20),
            _detail(
              context,
              t('网络', 'Network', '網路'),
              widget.position.networkName,
            ),
            ExpansionTile(
              key: const Key('earn-withdraw-transaction-details'),
              tilePadding: EdgeInsets.zero,
              title: Text(
                t('交易详情', 'Transaction details', '交易詳情'),
                style: const TextStyle(fontSize: 14),
              ),
              children: [
                _detail(
                  context,
                  t('接收账户', 'Receiving account', '接收帳戶'),
                  _sender,
                ),
                _detail(context, t('交易哈希', 'Transaction hash', '交易雜湊'), txid),
                TextButton.icon(
                  onPressed: () => Clipboard.setData(ClipboardData(text: txid)),
                  icon: const Icon(Icons.copy_outlined, size: 16),
                  label: Text(t('复制哈希', 'Copy hash', '複製雜湊')),
                ),
              ],
            ),
            if (explorer != null)
              TextButton.icon(
                key: const Key('earn-withdraw-explorer'),
                style: TextButton.styleFrom(foregroundColor: secondary),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        EarnTransactionExplorerScreen(url: explorer),
                  ),
                ),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: Text(t('查看链上交易', 'View on-chain transaction', '查看鏈上交易')),
              ),
          ],
        ),
        bottomBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(24, 12, 24, 16),
          child: WalletBottomAction(
            key: const Key('earn-withdraw-done'),
            subdued: !assetLight(context),
            light: assetLight(context),
            onPressed: _finish,
            label: t('完成', 'Done', '完成'),
          ),
        ),
      ),
    );
  }

  Widget _detail(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: assetColor(context, 0xFFA4A4A4),
          ),
        ),
        const SizedBox(height: 8),
        SelectableText(
          value,
          style: TextStyle(
            fontSize: value.startsWith('0x') ? 12 : 14,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}
