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
import 'package:qwold/features/earn/application/earn_supply_pending.dart';
import 'package:qwold/features/earn/data/earn_supply_client.dart';
import 'package:qwold/features/earn/domain/earn_catalog.dart';
import 'package:qwold/features/earn/domain/earn_token_icons.dart';
import 'package:qwold/features/earn/presentation/earn_transaction_explorer.dart';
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

/// A supply was accepted or confirmed. Approval alone never completes the flow.
class EarnSupplyResult {
  const EarnSupplyResult({
    required this.walletId,
    required this.owner,
    this.confirmed = true,
  });
  final bool confirmed;
  final String walletId, owner;
}

class EarnSupplyConfirmScreen extends ConsumerStatefulWidget {
  const EarnSupplyConfirmScreen({
    required this.asset,
    required this.networkName,
    required this.amount,
    required this.balance,
    this.walletId,
    super.key,
  });
  final EarnAsset asset;
  final String networkName;
  final String amount;
  final WalletAssetBalanceRecord balance;
  final String? walletId;
  @override
  ConsumerState<EarnSupplyConfirmScreen> createState() =>
      _EarnSupplyConfirmState();
}

class _EarnSupplyConfirmState extends WalletBoundState<EarnSupplyConfirmScreen>
    with WidgetsBindingObserver {
  @override
  bool get locksWalletSession => true;

  Timer? _poll;
  bool _polling = false;
  bool get _submitted =>
      _pending?['action'] == 'supply' && _pending?['broadcastAccepted'] == true;
  bool get _done => _confirmed || _submitted;
  bool get _waitingForConfirmation =>
      _pending != null &&
      _pending!['broadcastAccepted'] == true &&
      !_done &&
      _error == null;
  String get _resultTxid => _confirmedTxid ?? _pending!['txid'].toString();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _pending != null &&
        !_busy &&
        !_polling) {
      _schedulePoll();
    }
  }

  bool _busy = true;
  String? _error;
  Map<String, Object?>? _prepared;
  Map<String, Object?>? _verified;
  Map<String, Object?>? _pending;
  Map<String, dynamic>? _secrets;
  String? _walletId;
  bool _confirmed = false;
  String? _confirmedTxid;
  Map<String, Object?>? _activeIntent;
  List<String> _steps = [];
  bool _contractsExpanded = false;
  String _phase = 'review';
  String get _amount =>
      (_pending ?? _activeIntent)?['amount']?.toString() ?? widget.amount;
  String get _sender =>
      (_pending ?? _activeIntent)?['senderAddr']?.toString() ??
      widget.balance.address;
  int get _decimals => int.parse(
    ((_pending ?? _activeIntent)?['decimals'] ?? widget.balance.decimals)
        .toString(),
  );
  Map<String, Object?> get _recoveryContext => {
    'asset': widget.asset.toJson(),
    'networkName': widget.networkName,
    'balanceSnapshot': {
      'chainCode': widget.balance.chainCode,
      'network': widget.balance.network,
      'address': _sender,
      'assetType': widget.balance.assetType,
      'symbol': widget.balance.symbol,
      'balance': widget.balance.balance,
      'status': widget.balance.status,
      'contractAddress': widget.asset.address,
      'chainId': widget.asset.networkId.toString(),
      'decimals': _decimals,
    },
  };
  String get _cacheKey => earnSupplyCacheKey(_walletId!, widget.asset);
  String t(String zh, String en, String tw) =>
      walletText(context, zh: zh, en: en, zhTw: tw);
  Map<String, Object?> get _intent => {
    'chainId': widget.asset.networkId.toString(),
    'marketAddress': widget.asset.marketAddress,
    'contractAddress': widget.asset.address,
    'senderAddr': _sender,
    'amount': _amount,
    'decimals': _decimals,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  Future<void> _ensureWallet() async {
    if (ref.read(walletNetworkProvider) != WalletNetwork.mainnet) {
      throw StateError(t('请切换到主网', 'Switch to mainnet', '請切換至主網'));
    }
    walletSession.check();
    final wallet = await walletSession.wallet;
    walletSession.check();
    if (wallet == null ||
        (widget.walletId != null && wallet.id != widget.walletId) ||
        (_walletId != null && wallet.id != _walletId)) {
      throw StateError(
        t('钱包已切换，请重新进入', 'Wallet changed. Reopen this page.', '錢包已切換，請重新進入'),
      );
    }
    _walletId = wallet.id;
    final addresses = await ref.read(addressRepositoryProvider.future);
    final owned = await addresses.listForWallet(
      wallet.id,
      network: WalletNetwork.mainnet,
    );
    if (!earnEvmOwnerAddresses(
      owned,
      WalletNetwork.mainnet,
    ).contains(_sender.trim().toLowerCase())) {
      throw StateError('Supply account is not owned by this wallet');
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
      final cache = await ref.read(cacheRepositoryProvider.future);
      final pending = await cache.get(_cacheKey);
      if (pending is Map) {
        _pending = Map<String, Object?>.from(pending);
        // Enrich legacy records once, without replacing a concurrently resolved
        // or dismissed transaction. The signed intent remains unchanged.
        if (_pending!['asset'] == null ||
            _pending!['balanceSnapshot'] == null) {
          _pending = {..._recoveryContext, ..._pending!};
          await cache.database.update(
            'app_state',
            {
              'value': jsonEncode(_pending!),
              'updated_at_ms': DateTime.now().millisecondsSinceEpoch,
            },
            where: 'key = ? AND value = ?',
            whereArgs: [_cacheKey, jsonEncode(pending)],
          );
          ref.invalidate(earnPendingSuppliesProvider(_walletId!));
        }
        _activeIntent = _pending;
        final storedSteps = _pending!['steps'];
        if (storedSteps is List &&
            storedSteps.every(
              (s) => ['resetApproval', 'approval', 'supply'].contains(s),
            )) {
          _steps = storedSteps.cast<String>();
        }
        _plan(_pending!['action'].toString());
      }
      await _ensureWallet();
      if (_pending != null) {
        if (!_submitted ||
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
    final response = await ref.read(earnSupplyClientProvider).request({
      ..._intent,
      'operation': 'prepare',
    });
    if (!mounted) return;
    final action = response['action']?.toString();
    if (!['supply', 'approval', 'resetApproval'].contains(action)) {
      throw const FormatException('Invalid supply action');
    }
    final verified = await ref.read(blockchainSdkApiProvider).call(
      'verifyCommonServerTransaction',
      {
        'intent': {
          ..._intent,
          'code': 'EVM',
          'network': 'mainnet',
          'purpose': 'aaveSupply',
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
    _plan(action!);
    _prepared = response;
    _verified = verified;
  }

  Future<void> _checkStatus() async {
    final pending = _pending!;
    final cachedStatus = pending['status'];
    final response = cachedStatus == 'confirmed' || cachedStatus == 'reverted'
        ? <String, Object?>{'status': cachedStatus}
        : await ref.read(earnSupplyClientProvider).request({
            ..._intent,
            'operation': 'status',
            'action': pending['action'],
            'txid': pending['txid'],
          });
    if (!mounted) return;
    _error = null;
    final status = response['status'];
    if (status == 'pending') return;
    if (!['confirmed', 'reverted'].contains(status)) {
      throw const FormatException('Invalid supply transaction status');
    }
    _poll?.cancel();
    final cache = await ref.read(cacheRepositoryProvider.future);
    await cache.remove(_cacheKey);
    ref.invalidate(earnPendingSuppliesProvider(_walletId!));
    if (status == 'confirmed' && pending['action'] == 'supply') {
      _activeIntent = pending;
    }
    _pending = null;
    ref.read(walletBalanceVersionProvider.notifier).notifyChanged();
    if (status == 'reverted') {
      _prepared = null;
      _verified = null;
      throw StateError(
        t(
          '交易执行失败，未完成存入。请重新查询后重试。',
          'Transaction reverted. Supply was not completed. Reload before retrying.',
          '交易執行失敗，未完成存入。請重新查詢後重試。',
        ),
      );
    }
    if (pending['action'] == 'supply') {
      _confirmedTxid = pending['txid'].toString();
      _confirmed = true;
      ref.invalidate(earnPositionsProvider(_walletId!));
      ref.invalidate(earnEarningsProvider(_walletId!));
      ref.invalidate(earnActivityRefreshProvider);
      return;
    }
    await _prepare();
  }

  Future<void> _submit() async {
    final prepared = _prepared;
    final verified = _verified;
    if (_busy || _polling || prepared == null || verified == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _ensureWallet();
      // Re-simulate before card signing; a changed action/fee needs a new confirmation.
      final oldFee = prepared['networkFee'].toString();
      final oldAction = prepared['action'];
      await _prepare();
      if (!mounted || _prepared == null) return;
      if (_prepared!['action'] != oldAction ||
          compareEarnAmounts(_prepared!['networkFee'].toString(), oldFee) > 0) {
        _error = t(
          '网络费或授权状态已变化，请核对后再次确认。',
          'Fees or allowance changed. Review and confirm again.',
          '網路費或授權狀態已變化，請核對後再次確認。',
        );
        return;
      }
      setState(() => _phase = 'sign');
      final pin = await showWalletCardPinSheet(context);
      if (!mounted || pin == null) return;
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
        title: _actionLabel(_prepared!['action'].toString()),
        hint: t(
          _prepared!['action'] == 'supply'
              ? '本次签名用于存入资产。请贴近卡片，保持至签名完成。'
              : '本次签名仅用于授权，尚未存入资产。请贴近卡片，保持至签名完成。',
          _prepared!['action'] == 'supply'
              ? 'Sign to supply your assets. Hold the card until signing completes.'
              : 'Sign the allowance only; assets are not supplied yet. Hold the card until signing completes.',
          _prepared!['action'] == 'supply'
              ? '本次簽名用於存入資產。請貼近卡片，保持至簽名完成。'
              : '本次簽名僅用於授權，尚未存入資產。請貼近卡片，保持至簽名完成。',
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
          'chainId': widget.asset.networkId.toString(),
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
      _pending = {
        ..._intent,
        'action': _prepared!['action'],
        'steps': _steps,
        ..._recoveryContext,
        'txid': txid,
        'signedTx': signedTx,
        'assetBalanceBefore': _prepared!['assetBalanceBefore'],
      };
      // Persist before HTTP: a timeout must never enable a fresh duplicate supply.
      await (await ref.read(cacheRepositoryProvider.future))
          .put(_cacheKey, _pending!);
      ref.invalidate(earnPendingSuppliesProvider(_walletId!));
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
    if (mounted) setState(() => _phase = 'broadcast');
    final response = await ref
        .read(walletServerBuildClientProvider)
        .broadcastSignedTransaction(
          code: 'EVM',
          network: 'mainnet',
          chainId: widget.asset.networkId.toString(),
          signedTx: pending['signedTx']!,
          walletId: _walletId,
          address: _sender,
          contractAddress: pending['action'] == 'supply'
              ? widget.asset.address
              : null,
          assetBalanceBeforeExact: pending['action'] == 'supply'
              ? pending['assetBalanceBefore'].toString()
              : null,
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
    ref.invalidate(earnPendingSuppliesProvider(_walletId!));
    if (mounted) setState(() => _phase = 'confirm');
  }

  void _schedulePoll() {
    _poll?.cancel();
    _poll = Timer(const Duration(seconds: 4), () async {
      if (!mounted || _pending == null) return;
      if (_busy || _polling) {
        _schedulePoll();
        return;
      }
      _polling = true;
      try {
        await _ensureWallet();
        await _checkStatus();
      } catch (error) {
        _error = error.toString();
      } finally {
        _polling = false;
        if (mounted) {
          setState(() {});
          if (_pending != null) _schedulePoll();
        }
      }
    });
  }

  String _actionLabel(String action) => switch (action) {
    'approval' => t('确认授权', 'Confirm approval', '確認授權'),
    'resetApproval' => t('重置授权', 'Reset approval', '重設授權'),
    _ => t('确认存入', 'Confirm supply', '確認存入'),
  };

  void _plan(String action) {
    if (_steps.contains(action)) return;
    _steps = switch (action) {
      'resetApproval' => ['resetApproval', 'approval', 'supply'],
      'approval' => ['approval', 'supply'],
      _ => ['supply'],
    };
  }

  void _finish() {
    if (!_done || _walletId == null) return;
    Navigator.pop(
      context,
      EarnSupplyResult(
        walletId: _walletId!,
        owner: _sender,
        confirmed: _confirmed,
      ),
    );
  }

  Future<void> _refresh() async {
    if (_busy || _polling) return;
    _poll?.cancel();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _ensureWallet();
      // Retrying uses exactly the persisted transaction, never a fresh signature.
      if (_pending != null) {
        await _checkStatus();
        if (_pending != null && _pending!['broadcastAccepted'] != true) {
          await _broadcast();
        }
      }
    } catch (e) {
      _error = e.toString();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_pending != null) _schedulePoll();
      }
    }
  }

  @override
  Widget build(BuildContext context) =>
      AssetFlowTheme(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final secondary = assetColor(context, 0xFFA4A4A4);
    final action = (_pending?['action'] ?? _prepared?['action'])?.toString();
    final current = action == null ? 0 : _steps.indexOf(action);
    final remaining = _steps.isEmpty
        ? 0
        : _steps.length - current - (_pending != null ? 1 : 0);
    final title = _confirmed
        ? t('存入成功', 'Supply successful', '存入成功')
        : _submitted
        ? t('存入已提交', 'Supply submitted', '存入已提交')
        : _pending != null
        ? t('等待链上确认', 'Awaiting confirmation', '等待鏈上確認')
        : t('确认存入', 'Review supply', '確認存入');
    final waiting = _waitingForConfirmation;
    final button = _confirmed
        ? t('查看持仓', 'View position', '查看持倉')
        : _submitted
        ? t('查看我的理财', 'View My Earn', '查看我的理財')
        : waiting
        ? t('正在确认授权…', 'Confirming allowance…', '正在確認授權…')
        : _busy
        ? (_pending != null
              ? t('正在确认交易…', 'Confirming transaction…', '正在確認交易…')
              : _phase == 'sign'
              ? t('等待卡片签名…', 'Waiting for card…', '等待卡片簽名…')
              : t('正在核对…', 'Reviewing…', '正在核對…'))
        : _pending != null
        ? t('查询确认状态', 'Check confirmation', '查詢確認狀態')
        : action == null
        ? t('重新查询', 'Retry', '重新查詢')
        : _actionLabel(action);
    return PopScope<EarnSupplyResult>(
      canPop: !_busy && !_done,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_busy && _done) _finish();
      },
      child: WalletPageScaffold(
        key: const Key('earn-supply-screen'),
        backgroundColor: assetColor(context, 0xFF0B0B0B),
        topBar: WalletTopBar(
          title: title,
          backgroundColor: assetColor(context, 0xFF0B0B0B),
          titleColor: assetColor(context, 0xFFF5F5F5),
          navigationIconColor: secondary,
          onBack: () {
            if (_busy) return;
            if (_done) {
              _finish();
            } else {
              Navigator.maybePop(context);
            }
          },
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          children: [
            if (_done) ...[
              TweenAnimationBuilder<double>(
                key: ValueKey(
                  _confirmed ? 'earn-supply-success' : 'earn-supply-submitted',
                ),
                tween: Tween(begin: 0, end: 1),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                builder: (context, value, child) =>
                    Opacity(opacity: value, child: child),
                child: Column(
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: assetColor(context, 0xFF181818),
                        border: Border.all(
                          color: assetColor(context, 0xFF292929),
                        ),
                      ),
                      child: Icon(
                        _confirmed
                            ? Icons.check_rounded
                            : Icons.schedule_outlined,
                        size: 36,
                        color: assetColor(context, 0xFFF5F5F5),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _confirmed
                            ? t('资产已成功存入', 'Your supply is complete', '資產已成功存入')
                            : t('存入已提交', 'Supply submitted', '存入已提交'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
            ],
            Row(
              children: [
                WalletTokenIcon(
                  primaryAsset: earnTokenIconAsset(
                    widget.asset.networkId,
                    widget.asset.address,
                  ),
                  primarySymbol: widget.asset.symbol,
                  size: 36,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Aave · ${widget.networkName}',
                    style: TextStyle(color: secondary, fontSize: 14),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              t('存入金额', 'Supply amount', '存入金額'),
              style: TextStyle(color: secondary, fontSize: 13),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _amount,
                  key: const Key('earn-supply-amount'),
                  style: const TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.asset.symbol,
              style: TextStyle(color: secondary, fontSize: 18),
            ),
            const SizedBox(height: 28),
            if (_done) ...[
              _panel(
                context,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _confirmed
                          ? t(
                              '存入已在链上确认',
                              'Supply confirmed on-chain',
                              '存入已在鏈上確認',
                            )
                          : t(
                              '已提交 · 等待链上确认',
                              'Submitted · awaiting confirmation',
                              '已提交 · 等待鏈上確認',
                            ),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _confirmed
                          ? t(
                              '资产已存入 Aave。持仓数据可能稍后更新，收益随市场变化。',
                              'Your assets are supplied to Aave. Position data may update shortly. Earnings vary.',
                              '資產已存入 Aave。持倉資料可能稍後更新，收益隨市場變化。',
                            )
                          : t(
                              '交易已提交，尚未在链上确认。可前往我的理财跟踪进度，无需在此等待或重复存入。',
                              'Transaction submitted; on-chain confirmation is pending. Track progress in My Earn. You can leave this page; do not supply again.',
                              '交易已提交，尚未在鏈上確認。可前往我的理財追蹤進度，無需在此等待或重複存入。',
                            ),
                      style: TextStyle(
                        color: secondary,
                        height: 1.5,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              if (earnTransactionExplorerUrl(
                    widget.asset.networkId,
                    _resultTxid,
                  )
                  case final url?)
                TextButton.icon(
                  key: const Key('earn-supply-explorer'),
                  style: TextButton.styleFrom(
                    foregroundColor: secondary,
                    alignment: Alignment.centerLeft,
                  ),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => EarnTransactionExplorerScreen(url: url),
                    ),
                  ),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(
                    t('查看链上交易', 'View on-chain transaction', '查看鏈上交易'),
                  ),
                ),
              _hash(context, _resultTxid),
            ] else ...[
              if (_steps.isNotEmpty)
                _panel(
                  context,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _pending != null
                            ? t(
                                '签名已完成，请等待确认',
                                'Signed. Awaiting confirmation',
                                '簽名已完成，請等待確認',
                              )
                            : current > 0 && action == 'supply'
                            ? t(
                                '授权已完成，接下来确认存入',
                                'Allowance ready. Next, supply',
                                '授權已完成，接下來確認存入',
                              )
                            : t('本次操作流程', 'Your supply steps', '本次操作流程'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _pending != null
                            ? (remaining > 0
                                  ? t(
                                      '本笔确认后，还需刷卡 $remaining 次。',
                                      'After confirmation, $remaining more card signature(s).',
                                      '本筆確認後，還需刷卡 $remaining 次。',
                                    )
                                  : t(
                                      '无需再次刷卡，请勿重复存入。',
                                      'No more card signatures. Do not supply again.',
                                      '無需再次刷卡，請勿重複存入。',
                                    ))
                            : t(
                                '接下来需刷卡 $remaining 次，每笔交易分别支付网络费。',
                                '$remaining card signature(s) remaining. Each transaction has its own network fee.',
                                '接下來需刷卡 $remaining 次，每筆交易分別支付網路費。',
                              ),
                        key: const Key('earn-supply-signature-count'),
                        style: TextStyle(
                          color: secondary,
                          height: 1.5,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 20),
                      for (var i = 0; i < _steps.length; i++)
                        _step(context, i, current, _steps[i]),
                    ],
                  ),
                ),
              if (_prepared != null) ...[
                const SizedBox(height: 24),
                _detail(
                  context,
                  t('本次网络费上限', 'Network fee limit for this step', '本次網路費上限'),
                  "${_prepared!['networkFee']} ${_prepared!['nativeSymbol'] ?? ''}",
                ),
                const SizedBox(height: 12),
                Text(
                  action == 'resetApproval'
                      ? t(
                          '先将旧授权归零，再按本次金额授权，最后签名存入。每一步都需单独确认。',
                          'Reset the old allowance, approve this amount, then sign to supply. Review each step separately.',
                          '先將舊授權歸零，再按本次金額授權，最後簽名存入。每一步都需單獨確認。',
                        )
                      : action == 'approval'
                      ? t(
                          '仅授权本次存入金额。授权不会完成存入，之后还需刷卡确认存入。',
                          'Approve only this amount. Approval does not supply assets; another card signature is needed.',
                          '僅授權本次存入金額。授權不會完成存入，之後還需刷卡確認存入。',
                        )
                      : t(
                          '签名后将提交存入交易，链上确认后才算存入成功。收益随市场变化。',
                          'Signing submits your supply transaction. Supply is complete after on-chain confirmation. Earnings vary.',
                          '簽名後將提交存入交易，鏈上確認後才算存入成功。收益隨市場變化。',
                        ),
                  style: TextStyle(color: secondary, height: 1.5, fontSize: 13),
                ),
              ],
              if (_pending != null) ...[
                const SizedBox(height: 24),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _phase == 'broadcast'
                        ? t('正在提交交易…', 'Submitting transaction…', '正在提交交易…')
                        : t(
                            '正在等待链上确认',
                            'Waiting for on-chain confirmation',
                            '正在等待鏈上確認',
                          ),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  t(
                    action == 'supply'
                        ? '网络确认需要一些时间。暂未确认不代表失败，请勿重复存入。'
                        : '授权确认后会自动准备下一步，无需点击查询或再次刷卡。网络繁忙时可能需要更久；离开后可稍后返回继续。',
                    action == 'supply'
                        ? 'Confirmation can take time. A pending transaction is not a failure. Do not supply again.'
                        : 'The next step will be prepared automatically after allowance confirmation. No checks or extra signatures are needed now. If the network is slow, you can leave and return later.',
                    action == 'supply'
                        ? '網路確認需要一些時間。暫未確認不代表失敗，請勿重複存入。'
                        : '授權確認後會自動準備下一步，無需點擊查詢或再次刷卡。網路繁忙時可能需要更久；離開後可稍後返回繼續。',
                  ),
                  style: TextStyle(color: secondary, height: 1.5, fontSize: 13),
                ),
                const SizedBox(height: 16),
                _hash(context, _pending!['txid'].toString()),
                if (!_busy && _pending!['broadcastAccepted'] != true)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: secondary,
                      alignment: Alignment.centerLeft,
                    ),
                    key: const Key('earn-supply-rebroadcast'),
                    onPressed: _refresh,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(
                      t(
                        '重试提交原交易 · 无需刷卡',
                        'Retry original transaction · no card needed',
                        '重試提交原交易 · 無需刷卡',
                      ),
                    ),
                  ),
              ],
            ],
            const SizedBox(height: 24),
            _detail(
              context,
              t('存入账户', 'Supply account', '存入帳戶'),
              _short(_sender),
            ),
            TextButton.icon(
              key: const Key('earn-supply-contract-toggle'),
              style: TextButton.styleFrom(
                foregroundColor: secondary,
                alignment: Alignment.centerLeft,
                padding: EdgeInsets.zero,
              ),
              onPressed: () =>
                  setState(() => _contractsExpanded = !_contractsExpanded),
              icon: Icon(
                _contractsExpanded ? Icons.expand_less : Icons.expand_more,
                size: 20,
              ),
              label: Text(
                t('账户与合约详情', 'Account & contract details', '帳戶與合約詳情'),
              ),
            ),
            if (_contractsExpanded) ...[
              _address(context, t('存入账户', 'Supply account', '存入帳戶'), _sender),
              _address(
                context,
                t('市场地址', 'Market address', '市場地址'),
                widget.asset.marketAddress,
              ),
              _address(
                context,
                t('资产合约', 'Asset contract', '資產合約'),
                widget.asset.address,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              _panel(
                context,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _pending != null
                          ? t(
                              '暂时无法确认交易状态',
                              'Unable to confirm status',
                              '暫時無法確認交易狀態',
                            )
                          : t('本次操作未完成', 'Action not completed', '本次操作未完成'),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      key: const Key('earn-supply-error'),
                      style: TextStyle(
                        color: secondary,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        bottomBar: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(24, 12, 24, 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: FilledButton(
              key: const Key('earn-supply-confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: assetColor(context, 0xFF1A1A1A),
                foregroundColor: assetLight(context)
                    ? Colors.white
                    : const Color(0xFFF5F5F5),
                disabledBackgroundColor: assetColor(context, 0xFF111111),
                disabledForegroundColor: secondary,
                side: BorderSide(color: assetColor(context, 0xFF222222)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
              ),
              onPressed: _busy || waiting
                  ? null
                  : _done
                  ? _finish
                  : _pending != null || _prepared == null
                  ? _load
                  : _submit,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (waiting) ...[
                    SizedBox.square(
                      dimension: 18,
                      child: TickerMode(
                        enabled: !MediaQuery.disableAnimationsOf(context),
                        child: CircularProgressIndicator(
                          key: const Key('earn-supply-allowance-loading'),
                          strokeWidth: 2,
                          color: secondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Flexible(child: Text(button, textAlign: TextAlign.center)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _panel(BuildContext context, Widget child) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: assetColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );

  Widget _step(BuildContext context, int index, int current, String action) {
    final done = index < current;
    final active = index == current;
    final secondary = assetColor(context, 0xFFA4A4A4);
    final label = action == 'resetApproval'
        ? t('重置旧授权', 'Reset allowance', '重設舊授權')
        : action == 'approval'
        ? t('授权资产', 'Approve asset', '授權資產')
        : t('存入资产', 'Supply asset', '存入資產');
    final subtitle = done
        ? t('已完成', 'Completed', '已完成')
        : active && _pending != null
        ? t('已签名 · 等待链上确认', 'Signed · awaiting confirmation', '已簽名 · 等待鏈上確認')
        : active
        ? t('刷卡签名', 'Sign with your card', '刷卡簽名')
        : t('上一步确认后继续', 'After the previous confirmation', '上一步確認後繼續');
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: assetColor(
                  context,
                  active || done ? 0xFFA4A4A4 : 0xFF626262,
                ),
              ),
            ),
            child: done
                ? Icon(Icons.check, size: 16, color: secondary)
                : Text(
                    '${index + 1}',
                    style: TextStyle(fontSize: 12, color: secondary),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active ? assetColor(context, 0xFFF5F5F5) : secondary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(color: secondary, fontSize: 12, height: 1.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _short(String value) => value.length > 20
      ? '${value.substring(0, 8)}…${value.substring(value.length - 6)}'
      : value;

  Widget _detail(BuildContext context, String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(fontSize: 12, color: assetColor(context, 0xFFA4A4A4)),
      ),
      const SizedBox(height: 6),
      Text(value, style: const TextStyle(fontSize: 15, height: 1.5)),
    ],
  );

  Widget _address(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 16),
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
          style: const TextStyle(fontSize: 13, height: 1.5),
        ),
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: value));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(t('已复制', 'Copied', '已複製')),
                duration: const Duration(seconds: 2),
              ),
            );
          },
          icon: const Icon(Icons.copy_outlined, size: 16),
          label: Text(t('复制', 'Copy', '複製')),
        ),
      ],
    ),
  );

  Widget _hash(BuildContext context, String txid) => ExpansionTile(
    key: const Key('earn-supply-transaction'),
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: 12),
    iconColor: assetColor(context, 0xFFA4A4A4),
    collapsedIconColor: assetColor(context, 0xFFA4A4A4),
    title: Text(
      t('交易详情', 'Transaction details', '交易詳情'),
      style: const TextStyle(fontSize: 14),
    ),
    subtitle: Text(
      _short(txid),
      style: TextStyle(fontSize: 12, color: assetColor(context, 0xFFA4A4A4)),
    ),
    children: [_address(context, t('交易哈希', 'Transaction hash', '交易雜湊'), txid)],
  );
}
