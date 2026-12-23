import 'dart:async';
import 'dart:convert';

import 'package:qwold/core/crypto/single_nonce_ed25519_signer.dart';
import 'package:qwold/core/crypto/single_nonce_secp256k1_signer.dart';
import 'package:qwold/core/crypto/wallet_card_mismatch_exception.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/core/network/zero_x_settler_registry_client.dart';
import 'package:qwold/core/network/zero_x_signed_response_verifier.dart';
import 'package:qwold/core/network/zero_x_swap_client.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/apdu.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/features/wallet/application/pending_swap_controller.dart';
import 'package:qwold/features/wallet/data/swap_settlement_repository.dart';
import 'package:qwold/features/wallet/domain/pending_swap.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/card_tap_icon.dart';
import 'package:qwold/shared/widgets/nfc_scan_bottom_sheet.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_card_pin_sheet.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:qwold/shared/widgets/wallet_top_tip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'swap_execution_policy.dart';
import 'swap_quote_confirmation.dart';
import 'swap_screen.dart';
import 'swap_theme_scope.dart';
import 'transfer_form_screen.dart';
import 'transfer_result_screen.dart';

const _solanaCrossChainNativeAddress =
    'So11111111111111111111111111111111111111111';
const _tronNativeTokenAddress = 'T9yD14Nj9j7xAB4dbGeiX9h8unkKHxuWwb';

class CrossChainSwapConfirmScreen extends ConsumerStatefulWidget {
  const CrossChainSwapConfirmScreen({
    required this.originChainId,
    required this.providerChainId,
    required this.provider,
    required this.originCrossChainId,
    required this.destinationChainId,
    required this.originChainName,
    required this.destinationChainName,
    required this.originNativeSymbol,
    required this.sellToken,
    required this.buyToken,
    required this.sellIsNative,
    required this.buyIsNative,
    required this.sellSymbol,
    required this.buySymbol,
    required this.sellDecimals,
    required this.buyDecimals,
    required this.sellAmount,
    required this.sellAmountDisplay,
    required this.previewBuyAmountDisplay,
    required this.originAddress,
    required this.destinationAddress,
    required this.sourceBalance,
    this.sellIconUrl,
    this.buyIconUrl,
    this.onSwapSubmitted,
    this.nativeMaximumBalanceLimit,
    super.key,
  });

  final int? originChainId;
  final int providerChainId;
  final String provider;
  final String originCrossChainId;
  final String destinationChainId;
  final String originChainName;
  final String destinationChainName;
  final String originNativeSymbol;
  final String sellToken;
  final String buyToken;
  final bool sellIsNative;
  final bool buyIsNative;
  final String sellSymbol;
  final String buySymbol;
  final String? sellIconUrl;
  final String? buyIconUrl;
  final int sellDecimals;
  final int buyDecimals;
  final String sellAmount;
  final String sellAmountDisplay;
  final String previewBuyAmountDisplay;
  final String originAddress;
  final String destinationAddress;
  final double sourceBalance;
  final VoidCallback? onSwapSubmitted;
  final String? nativeMaximumBalanceLimit;

  @override
  ConsumerState<CrossChainSwapConfirmScreen> createState() =>
      _CrossChainSwapConfirmScreenState();
}

class _CrossChainSwapConfirmScreenState
    extends WalletBoundState<CrossChainSwapConfirmScreen> {
  @override
  bool get locksWalletSession => true;

  static const _slippageBps = 100;
  late String _sellAmount = widget.sellAmount;
  String get _sellAmountDisplay =>
      swapAmountFromBaseUnits(_sellAmount, widget.sellDecimals);
  bool get _useNativeMaximum =>
      widget.nativeMaximumBalanceLimit != null && widget.sellIsNative;
  bool _loading = true;
  bool _busy = false;
  Object? _error;
  _SwapPreparation? _preparation;
  _WalletSigningMaterial? _signingMaterial;
  int _loadGeneration = 0;
  String _loadStage = 'wallet';
  String _submissionStage = 'idle';
  String? _submissionId;
  SwapBalanceRequestException? _fundingRequestError;

  bool get _isTronOrigin => widget.originCrossChainId == '999999999993';
  bool get _isSolanaOrigin => widget.originCrossChainId == '999999999991';
  bool get _isCrossChain =>
      widget.originCrossChainId != widget.destinationChainId;
  bool get _isOkx => widget.provider.toLowerCase() == 'okx';
  String get _originChainCode => _isSolanaOrigin
      ? 'SOLANA'
      : _isTronOrigin
      ? 'tron'
      : 'EVM';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<_WalletSigningMaterial> _loadSigningMaterial() async {
    final database = await ref.read(walletDatabaseProvider.future);
    final wallet = await walletSession.wallet;
    if (wallet == null) throw StateError('当前钱包不存在');
    walletSession.check();
    await requireWalletAddress(
      database.database,
      wallet.id,
      ref.read(appConfigProvider).network,
      widget.originAddress,
    );
    walletSession.check();
    final bytes = await ref
        .read(secureStorageProvider)
        .read('wallet-secrets-v1:${wallet.id}');
    if (bytes == null) throw StateError('钱包签名密钥不存在');
    final decoded = jsonDecode(String.fromCharCodes(bytes));
    if (decoded is! Map ||
        decoded['secp256k1AppShares'] is! Map ||
        decoded['appSharesLeHex'] is! Map) {
      throw StateError('钱包签名密钥格式错误');
    }
    if (decoded['publicKeyHex']?.toString().toLowerCase() !=
        wallet.publicKeyHex.toLowerCase()) {
      throw const WalletCardMismatchException();
    }
    return _WalletSigningMaterial(
      walletId: wallet.id,
      secp256k1PublicKeyHex: decoded['secp256k1PublicKeyHex'].toString(),
      secp256k1Shares: (decoded['secp256k1AppShares'] as Map).map(
        (key, value) => MapEntry(
          int.parse(key.toString()),
          (value as Map).map(
            (shareKey, shareValue) =>
                MapEntry(shareKey.toString(), shareValue.toString()),
          ),
        ),
      ),
      ed25519PublicKeyHex: decoded['publicKeyHex'].toString(),
      ed25519Shares: (decoded['appSharesLeHex'] as Map).map(
        (key, value) => MapEntry(int.parse(key.toString()), value.toString()),
      ),
    );
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    _loadStage = 'wallet';
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _preparation = null;
      });
    }
    try {
      final preparation = await _prepareInitial(generation)
          .timeout(const Duration(seconds: 45));
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _preparation = preparation;
        _loading = false;
      });
    } catch (error, stackTrace) {
      AppLogger.error(
        'Swap preparation failed',
        error: error,
        stackTrace: stackTrace,
        context: {
          'stage': _loadStage,
          'failureCode': _failureCode(error),
          'crossChain': _isCrossChain,
          'provider': widget.provider,
          'chainId': widget.providerChainId,
        },
      );
      if (!mounted || generation != _loadGeneration) return;
      // Invalidate the whole attempt, including work finishing after timeout.
      _loadGeneration++;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<_SwapPreparation> _prepareInitial(int generation) async {
    void ensureActive() {
      if (!mounted || generation != _loadGeneration) {
        throw StateError('Swap preparation is no longer active');
      }
    }

    final material = await _loadSigningMaterial();
    ensureActive();
    _loadStage = 'server';
    final swap = await _prepareSwap(material, ensureActive: ensureActive);
    ensureActive();
    _VerifiedTransaction? approval;
    final spender = _allowanceSpender(swap.quote);
    if (spender != null && !_isSolanaOrigin && (!_isTronOrigin || _isOkx)) {
      _loadStage = 'approval';
      approval = await _prepareApproval(material, spender: spender);
    }
    ensureActive();
    _signingMaterial = material;
    return _SwapPreparation(swap: swap, approval: approval);
  }

  Future<_VerifiedSwap> _prepareSwap(
    _WalletSigningMaterial material, {
    void Function()? ensureActive,
    String? confirmedMinimum,
  }) async {
    final quote = await _prepareSwapCandidate(
      material,
      ensureActive: ensureActive,
      confirmedMinimum: confirmedMinimum,
    );
    if (_useNativeMaximum ||
        confirmedMinimum == null ||
        BigInt.parse(quote.minBuyAmount) >= BigInt.parse(confirmedMinimum)) {
      return quote;
    }
    final remaining = remainingSwapSlippageBps(
      buyAmount: quote.buyAmount,
      minimum: confirmedMinimum,
      maximumBps: _slippageBps,
    );
    if (remaining == null || remaining >= _slippageBps) return quote;
    // Ask the server for a new transaction using only the remaining room.
    // Never edit calldata locally or repeatedly rebase the user's floor.
    return _prepareSwapCandidate(
      material,
      ensureActive: ensureActive,
      confirmedMinimum: confirmedMinimum,
      slippageBps: remaining,
    );
  }

  Future<_VerifiedSwap> _prepareSwapCandidate(
    _WalletSigningMaterial material, {
    void Function()? ensureActive,
    String? confirmedMinimum,
    int slippageBps = _slippageBps,
  }) async {
    final client = ref.read(zeroXSwapClientProvider);
    String candidateAmount = _sellAmount;
    Map<String, Object?>? maximumExecution;
    if (_useNativeMaximum) {
      final sizing = await client.maximumNativeSwap(
        originChainId: widget.originCrossChainId,
        destinationChainId: widget.destinationChainId,
        sellToken: widget.sellToken,
        buyToken: widget.buyToken,
        sellAmount: widget.nativeMaximumBalanceLimit!,
        originAddress: widget.originAddress,
        destinationAddress: widget.destinationAddress,
        provider: widget.provider,
      );
      if (!mounted) throw StateError('Swap page closed');
      ensureActive?.call();
      final amount = BigInt.tryParse(sizing['sellAmount']?.toString() ?? '');
      if (amount == null ||
          amount <= BigInt.zero ||
          amount >= BigInt.parse(widget.nativeMaximumBalanceLimit!)) {
        throw const FormatException('Invalid executable MAX amount');
      }
      candidateAmount = amount.toString();
      maximumExecution = _map(sizing['execution'], 'MAX execution');
    }
    final response =
        maximumExecution ??
        (_isCrossChain
            ? await client.prepareCrossChainSwap(
                originChainId: widget.originCrossChainId,
                destinationChainId: widget.destinationChainId,
                sellToken: widget.sellToken,
                buyToken: widget.buyToken,
                sellAmount: candidateAmount,
                originAddress: widget.originAddress,
                destinationAddress: widget.destinationAddress,
                provider: widget.provider,
                slippageBps: slippageBps,
              )
            : _isSolanaOrigin && !_isOkx
            ? await client.prepareSolanaSwap(
                sellToken: _solanaQuoteTokenAddress(widget.sellToken),
                buyToken: _solanaQuoteTokenAddress(widget.buyToken),
                sellAmount: candidateAmount,
                taker: widget.originAddress,
                slippageBps: slippageBps,
              )
            : await client.prepareSwap(
                chainId: widget.providerChainId,
                sellToken: widget.sellToken,
                buyToken: widget.buyToken,
                sellAmount: candidateAmount,
                taker: widget.originAddress,
                provider: widget.provider,
                slippageBps: slippageBps,
              ));
    if (!mounted) throw StateError('Swap page closed');
    ensureActive?.call();
    if (_isCrossChain && !_isOkx) {
      final signedResponse = _map(response['signedResponse'], '0x 签名报价');
      await verifyZeroXSignedResponse(signedResponse);
    }
    final quote = _map(
      response['quote'],
      _isCrossChain ? '0x 跨链报价' : '${_isOkx ? 'OKX' : '0x'} 报价',
    );
    final buyAmount =
        (quote['buyAmount'] ?? quote['amount_out'])?.toString() ?? '';
    if ((BigInt.tryParse(buyAmount) ?? BigInt.zero) <= BigInt.zero) {
      throw const FormatException('0x 跨链报价缺少到账数量');
    }
    final signedMinimum =
        (quote['minBuyAmount'] ?? quote['min_amount_out'])?.toString() ??
        buyAmount;
    if ((BigInt.tryParse(signedMinimum) ?? BigInt.zero) <= BigInt.zero ||
        BigInt.parse(signedMinimum) > BigInt.parse(buyAmount)) {
      throw const FormatException('0x 跨链报价缺少最低到账数量');
    }
    final serverFee = _fee(response);
    Map<String, Object?>? registry;
    if (!_isCrossChain && !_isOkx && !_isSolanaOrigin && !_isTronOrigin) {
      _loadStage = 'registry';
      registry = await ref
          .read(zeroXSettlerRegistryClientProvider)
          .verify(
            chainId: widget.providerChainId,
            transaction: _map(response['transaction'], '0x transaction'),
          );
      if (!mounted) throw StateError('Swap page closed');
      ensureActive?.call();
    }
    _loadStage = 'verification';
    final verified = await ref.read(blockchainSdkApiProvider).call(
      _isCrossChain
          ? 'verifyZeroXCrossChainTransaction'
          : 'verifyZeroXSwapTransaction',
      {
        'intent': {
          'kind': _isCrossChain ? 'crossChainSwap' : 'swap',
          'zeroXSettlerRegistry': ?registry,
          if (_isCrossChain) 'signedResponseVerified': true,
          if (_isCrossChain) 'provider': widget.provider,
          if (_isCrossChain) 'chainId': widget.providerChainId.toString(),
          if (!_isCrossChain) 'chainCode': _originChainCode,
          if (!_isCrossChain) 'chainId': widget.providerChainId.toString(),
          if (!_isCrossChain) 'provider': widget.provider,
          'originChainId': widget.originCrossChainId,
          'destinationChainId': widget.destinationChainId.toString(),
          'originChainCode': _originChainCode,
          'senderAddr': widget.originAddress,
          'recipient': widget.destinationAddress,
          'network': 'mainnet',
          'publicKey': material.publicKeyHexFor(_originChainCode),
          'sellToken': widget.sellToken,
          'buyToken': widget.buyToken,
          'sellAmount': candidateAmount,
          // Preserve the accepted floor when this quote can satisfy it.
          // A lower floor still requires explicit consent before signing.
          'minBuyAmount':
              confirmedMinimum != null &&
                  BigInt.parse(signedMinimum) >= BigInt.parse(confirmedMinimum)
              ? confirmedMinimum
              : signedMinimum,
          'slippageBps': slippageBps.toString(),
          'maximumFee': serverFee,
        },
        'response': response,
      },
      timeout: const Duration(seconds: 15),
    );
    ensureActive?.call();
    _sellAmount = candidateAmount;
    return _VerifiedSwap(
      transaction: _verifiedTransaction(verified),
      quote: quote,
      buyAmount: buyAmount,
      minBuyAmount: signedMinimum,
    );
  }

  Future<_VerifiedTransaction> _prepareApproval(
    _WalletSigningMaterial material, {
    required String spender,
  }) async {
    if (widget.sellIsNative) {
      throw StateError('原生资产不应请求代币授权');
    }
    final response = await ref
        .read(zeroXSwapClientProvider)
        .prepareApproval(
          chainId: widget.providerChainId,
          senderAddress: widget.originAddress,
          token: widget.sellToken,
          spender: spender,
          amount: _sellAmount,
          provider: widget.provider,
        );
    final serverFee = _fee(response);
    final verified = await ref.read(blockchainSdkApiProvider).call(
      'verifyZeroXSwapTransaction',
      {
        'intent': {
          'kind': 'approval',
          'chainId': widget.providerChainId.toString(),
          'chainCode': _originChainCode,
          'provider': widget.provider,
          'senderAddr': widget.originAddress,
          'publicKey': material.secp256k1PublicKeyHex,
          'sellToken': widget.sellToken,
          'sellAmount': _sellAmount,
          'spender': spender,
          'maximumFee': serverFee,
        },
        'response': response,
      },
    );
    return _verifiedTransaction(verified);
  }

  Future<void> _confirm() async {
    final confirmed = _preparation;
    final submission = ref.read(swapSubmissionInFlightProvider.notifier);
    if (_busy || confirmed == null || !submission.acquire()) return;
    setState(() {
      _busy = true;
      _fundingRequestError = null;
    });
    _submissionId = 'swap-${DateTime.now().microsecondsSinceEpoch}';
    _submissionStage = 'refresh_quote';
    try {
      final material = _signingMaterial!;
      final acceptedSellAmount = _sellAmount;
      final fundedMaximum = _useNativeMaximum
          ? await _prepareSwap(
              material,
              confirmedMinimum: confirmed.swap.minBuyAmount,
            )
          : null;
      if (fundedMaximum != null && mounted) {
        setState(
          () => _preparation = _SwapPreparation(
            swap: fundedMaximum,
            approval: null,
          ),
        );
      }
      // Funding/settlement support must be available before any approval can
      // spend gas. Keep the post-approval check as balances can change meanwhile.
      _submissionStage = 'validate_funding_before_approval';
      await _validateFunding(
        material,
        (fundedMaximum ?? confirmed.swap).transaction.fee,
      );
      if (!mounted) return;
      final pin = await showWalletCardPinSheet(context);
      if (!mounted || pin == null) return;
      final approvalTitle = walletText(
        context,
        zh: '请贴卡授权代币兑换',
        en: 'Tap a card to approve the token',
        zhTw: '請貼卡授權代幣兌換',
      );
      final swapTitle = walletText(
        context,
        zh: _isCrossChain ? '请贴卡签署跨链兑换' : '请贴卡签署兑换',
        en: _isCrossChain
            ? 'Tap a card to sign the cross-chain swap'
            : 'Tap a card to sign the swap',
        zhTw: _isCrossChain ? '請貼卡簽署跨鏈兌換' : '請貼卡簽署兌換',
      );

      var acceptedMinimum = confirmed.swap.minBuyAmount;
      var acceptedSwapFee = confirmed.swap.transaction.fee;
      var freshSwap =
          fundedMaximum ??
          await _prepareSwap(material, confirmedMinimum: acceptedMinimum);
      final spender = _allowanceSpender(freshSwap.quote);
      if (spender != null && !_isSolanaOrigin && (!_isTronOrigin || _isOkx)) {
        if (confirmed.approval == null) {
          throw StateError('代币授权状态已变化，请返回重新确认费用');
        }
        _submissionStage = 'prepare_approval';
        final approval = await _prepareApproval(material, spender: spender);
        await _confirmUpdatedExecution(
          freshSwap,
          acceptedMinimum,
          fees: [
            SwapFeeChange(
              approval: true,
              confirmed: confirmed.approval!.fee,
              updated: approval.fee,
            ),
            SwapFeeChange(
              confirmed: acceptedSwapFee,
              updated: freshSwap.transaction.fee,
            ),
          ],
        );
        acceptedMinimum = acceptedSwapMinimum(
          acceptedMinimum,
          freshSwap.minBuyAmount,
        );
        acceptedSwapFee = freshSwap.transaction.fee;
        final approvalTxid = await _signAndBroadcast(
          material,
          approval,
          pin: pin,
          title: approvalTitle,
          monitorBalance: false,
        );
        _submissionStage = 'wait_for_approval';
        freshSwap = await _waitForApproval(
          material,
          acceptedMinimum,
          txid: approvalTxid,
          spender: spender,
        );
      }
      await _confirmUpdatedExecution(
        freshSwap,
        acceptedMinimum,
        confirmedSellAmount: acceptedSellAmount,
        fees: [
          SwapFeeChange(
            confirmed: acceptedSwapFee,
            updated: freshSwap.transaction.fee,
          ),
        ],
      );
      await _signAndBroadcast(
        material,
        freshSwap.transaction,
        pin: pin,
        title: swapTitle,
        monitorBalance: true,
        quoteId: freshSwap.quote['quoteId']?.toString() ?? '',
        bridgeId: freshSwap.quote['bridgeId']?.toString() ?? '',
      );
      widget.onSwapSubmitted?.call();
      if (!mounted) return;
      Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute<void>(
          builder: (_) => SwapThemeScope(
            preserveDarkTheme: true,
            child: TransferResultScreen(
              success: true,
              message:
                  '$_sellAmountDisplay ${widget.sellSymbol} → '
                  '${formatSwapQuoteAmount(swapAmountFromBaseUnits(freshSwap.buyAmount, widget.buyDecimals))} ${widget.buySymbol}',
            ),
          ),
        ),
      );
    } on _SwapSigningCancelled {
      return;
    } on SwapBalanceRequestException catch (error, stackTrace) {
      _logSubmissionFailure(error, stackTrace);
      if (mounted) setState(() => _fundingRequestError = error);
    } on CardStatusException catch (error, stackTrace) {
      _logSubmissionFailure(error, stackTrace);
      if (mounted && !_showCardPinError(error)) _showError(error);
    } on PlatformException catch (error, stackTrace) {
      AppLogger.error(
        'Swap card signing failed',
        context: _submissionContext,
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted && !isWalletNfcUserCancellation(error)) _showError(error);
    } catch (error, stackTrace) {
      AppLogger.error(
        'Swap submission failed',
        context: _submissionContext,
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) _showError(error);
    } finally {
      submission.release();
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, Object?> get _submissionContext => {
    'requestId': _submissionId,
    'stage': _submissionStage,
    'provider': widget.provider,
    'chainId': widget.providerChainId,
    'crossChain': _isCrossChain,
  };

  void _logSubmissionFailure(Object error, StackTrace stackTrace) {
    AppLogger.error(
      'Swap submission failed',
      error: error,
      stackTrace: stackTrace,
      context: _submissionContext,
    );
  }

  Future<_VerifiedSwap> _waitForApproval(
    _WalletSigningMaterial material,
    String confirmedMinimum, {
    required String txid,
    required String spender,
  }) async {
    for (var attempt = 0; attempt < 20; attempt++) {
      if (attempt > 0) await Future<void>.delayed(const Duration(seconds: 3));
      if (!mounted) throw const _SwapSigningCancelled();
      // EVM receipt + allowance must be visible on the simulation RPC before
      // preparing another executable quote. TRON keeps its separate flow.
      if (!_isTronOrigin && !_isSolanaOrigin) {
        final status = await ref
            .read(zeroXSwapClientProvider)
            .approvalStatus(
              chainId: widget.providerChainId,
              senderAddr: widget.originAddress,
              token: widget.sellToken,
              spender: spender,
              amount: _sellAmount,
              txid: txid,
            );
        if (!mounted) throw const _SwapSigningCancelled();
        if (status == 'reverted') {
          throw StateError('代币授权交易链上执行失败，请检查交易后重试');
        }
        if (status != 'confirmed') continue;
      }
      // Approval polling does not need a second constrained quote each time.
      final swap = await _prepareSwapCandidate(material);
      if (_allowanceSpender(swap.quote) == null) {
        if (BigInt.parse(swap.minBuyAmount) >= BigInt.parse(confirmedMinimum)) {
          return swap;
        }
        final remaining = remainingSwapSlippageBps(
          buyAmount: swap.buyAmount,
          minimum: confirmedMinimum,
          maximumBps: _slippageBps,
        );
        if (remaining == null || remaining >= _slippageBps) return swap;
        final constrained = await _prepareSwapCandidate(
          material,
          confirmedMinimum: confirmedMinimum,
          slippageBps: remaining,
        );
        // A constrained quote can choose another route/spender. Only proceed
        // once that exact route also reports no outstanding approval.
        if (_allowanceSpender(constrained.quote) == null) return constrained;
      }
    }
    throw TimeoutException('代币授权尚未生效，请稍后重新发起兑换');
  }

  Future<void> _confirmUpdatedExecution(
    _VerifiedSwap swap,
    String confirmedMinimum, {
    required List<SwapFeeChange> fees,
    String? confirmedSellAmount,
  }) async {
    if (!mounted) throw const _SwapSigningCancelled();
    _submissionStage = 'confirm_execution';
    final accepted = await confirmSwapQuote(
      context,
      confirmedMinimum: confirmedMinimum,
      updatedMinimum: swap.minBuyAmount,
      updatedBuyAmount: swap.buyAmount,
      decimals: widget.buyDecimals,
      symbol: widget.buySymbol,
      fees: fees,
      nativeSymbol: widget.originNativeSymbol,
      previousSellAmount: confirmedSellAmount == null
          ? null
          : swapAmountFromBaseUnits(confirmedSellAmount, widget.sellDecimals),
      updatedSellAmount: _sellAmountDisplay,
      sellSymbol: widget.sellSymbol,
    );
    if (!mounted || !accepted) throw const _SwapSigningCancelled();
  }

  Future<void> _validateFunding(
    _WalletSigningMaterial material,
    String fee,
  ) async {
    await (await ref.read(swapSettlementRepositoryProvider.future))
        .validateFunding(
          walletId: material.walletId,
          network: 'mainnet',
          chainCode: _isTronOrigin
              ? 'tron'
              : _isSolanaOrigin
              ? 'SOLANA'
              : 'EVM:${widget.providerChainId}',
          address: widget.originAddress,
          contract: widget.sellIsNative ? '' : widget.sellToken,
          sellAmount: _sellAmount,
          sellDecimals: widget.sellDecimals,
          fee: fee,
        );
    ref.read(walletBalanceVersionProvider.notifier).notifyChanged();
  }

  Future<String> _signAndBroadcast(
    _WalletSigningMaterial material,
    _VerifiedTransaction transaction, {
    required String pin,
    required String title,
    required bool monitorBalance,
    String quoteId = '',
    String bridgeId = '',
  }) async {
    if (monitorBalance) {
      _submissionStage = 'validate_funding_before_swap';
      await _validateFunding(material, transaction.fee);
    }
    if (!mounted) throw StateError('Swap page closed');

    _submissionStage = monitorBalance
        ? 'swap_card_signing'
        : 'approval_card_signing';
    Uint8List? signature;
    var completed = false;
    await showNfcScanBottomSheet(
      context: context,
      title: title,
      hint: walletText(
        context,
        zh: '请将本钱包的任意一张卡片贴在手机背面并保持不动，直至签名完成。',
        en: 'Hold any card from this wallet against the phone until signing completes.',
        zhTw: '請將本錢包的任意一張卡片貼在手機背面並保持不動，直至簽名完成。',
      ),
      cancelLabel: walletText(context, zh: '取消', en: 'Cancel', zhTw: '取消'),
      operation: (onCardDetected) async {
        final client = SingleNonceCardClient(
          ref.read(walletNfcPlatformProvider),
        );
        String? failureReason;
        try {
          await client.connectAndSelect(onCardDetected: onCardDetected);
          await client.verifyPin(pin);
          if (_isSolanaOrigin) {
            signature = await SingleNonceEd25519Signer.coSign(
              client: client,
              publicKeyHex: material.ed25519PublicKeyHex,
              appSharesLeHex: material.ed25519Shares,
              message: hexToBytes(transaction.signDataHex),
            );
          } else {
            signature = await SingleNonceSecp256k1Signer.coSign(
              client: client,
              publicKeyHex: material.secp256k1PublicKeyHex,
              appShares: material.secp256k1Shares,
              digest: hexToBytes(transaction.signDataHex),
              chainCode: _originChainCode,
            );
          }
          completed = true;
        } on WalletCardMismatchException {
          failureReason = 'wrongWallet';
          rethrow;
        } finally {
          await client.close(
            failureReason: failureReason,
            successful: completed,
            successMessage: NfcSuccessMessage.read,
          );
        }
      },
      showIosProcessingOverlay: true,
    );
    if (!mounted || signature == null) throw const _SwapSigningCancelled();
    _submissionStage = 'assemble_signed_transaction';
    final transactionContext = {
      ..._submissionContext,
      'transactionKind': monitorBalance ? 'swap' : 'approval',
    };
    AppLogger.info('Swap card signing completed', context: transactionContext);
    final assembled = await ref.read(blockchainSdkApiProvider).call(
      'buildCommonSignedTx',
      {
        'code': _originChainCode,
        'network': 'mainnet',
        'rawTx': transaction.rawTx,
        'rawSignature': normalizeCardBroadcastHex(
          _originChainCode,
          bytesToHex(signature!),
        ),
        'publicKey': normalizeCardBroadcastHex(
          _originChainCode,
          material.publicKeyHexFor(_originChainCode),
        ),
        if (widget.originChainId != null)
          'chainId': widget.originChainId.toString(),
      },
    );
    final signedTx = assembled['data'] ?? assembled['signedTx'];
    if (signedTx == null) throw StateError('签名交易组装结果为空');
    _submissionStage = 'broadcast';
    AppLogger.info(
      'Swap broadcast started',
      context: {...transactionContext, 'stage': _submissionStage},
    );
    PendingSwap? pendingSwap;
    if (monitorBalance) {
      final repository = await ref.read(
        swapSettlementRepositoryProvider.future,
      );
      String walletChain(String id) => id == '999999999993'
          ? 'tron'
          : id == '999999999991'
          ? 'SOLANA'
          : 'EVM:$id';
      final origin = widget.originCrossChainId == '1'
          ? 'ethereum'
          : widget.originCrossChainId == '56'
          ? 'BSC'
          : walletChain(widget.originCrossChainId);
      pendingSwap = PendingSwap(
        walletId: material.walletId,
        network: 'mainnet',
        provider: widget.provider,
        quoteId: quoteId,
        bridgeId: bridgeId,
        originChainId: widget.originCrossChainId,
        destinationChainId: widget.destinationChainId,
        chainCode: origin,
        address: widget.originAddress,
        sellContract: widget.sellIsNative ? '' : widget.sellToken,
        sellSymbol: widget.sellSymbol,
        buyChainCode: walletChain(widget.destinationChainId),
        buyAddress: widget.destinationAddress,
        buyContract: widget.buyIsNative ? '' : widget.buyToken,
        buySymbol: widget.buySymbol,
        buyIcon: widget.buyIconUrl ?? '',
        createdAt: DateTime.now().millisecondsSinceEpoch,
        frozenBalances: await repository.snapshot(material.walletId, 'mainnet'),
      );
    }
    final broadcast = await ref
        .read(walletServerBuildClientProvider)
        .broadcastSignedTransaction(
          requestId: _submissionId,
          code: _originChainCode,
          network: 'mainnet',
          signedTx: signedTx,
          chainId: widget.originChainId?.toString(),
          walletId: monitorBalance ? material.walletId : null,
          address: monitorBalance ? widget.originAddress : null,
          contractAddress: monitorBalance && !widget.sellIsNative
              ? widget.sellToken
              : null,
          assetBalanceBeforeExact: pendingSwap?.baseline(receive: false),
          crossChainMonitor:
              pendingSwap != null && pendingSwap.usesServerReceiveMonitor
              ? pendingSwap.crossChainMonitor
              : null,
          receiveAsset: monitorBalance && !_isCrossChain
              ? (widget.buyIsNative ? 'NATIVE' : widget.buyToken)
              : null,
          receiveBalanceBefore: pendingSwap != null && !_isCrossChain
              ? pendingSwap.baseline(receive: true)
              : null,
        );
    final txid = broadcast['data'] ?? broadcast['txid'];
    if (txid == null || txid.toString().isEmpty) {
      throw StateError(broadcast['err']?.toString() ?? '广播交易失败');
    }
    AppLogger.info(
      'Swap broadcast accepted',
      context: {
        ...transactionContext,
        'stage': _submissionStage,
        'txid': txid.toString(),
      },
    );
    if (pendingSwap != null) {
      await ref
          .read(pendingSwapsProvider.notifier)
          .track(pendingSwap.update(txid: txid.toString()));
    }
    return txid.toString();
  }

  @override
  Widget build(BuildContext context) =>
      SwapThemeScope(child: Builder(builder: (context) => _buildPage(context)));

  Widget _buildPage(BuildContext context) =>
      AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: recoveryLight(context)
              ? Brightness.dark
              : Brightness.light,
          statusBarBrightness: recoveryLight(context)
              ? Brightness.light
              : Brightness.dark,
          systemNavigationBarColor: recoveryColor(context, 0xFF0B0B0B),
          systemNavigationBarIconBrightness: recoveryLight(context)
              ? Brightness.dark
              : Brightness.light,
          systemNavigationBarDividerColor: Colors.transparent,
        ),
        child: Scaffold(
          backgroundColor: recoveryLight(context)
              ? const Color(0xFFF4F4F4)
              : const Color(0xFF0B0B0B),
          body: SafeArea(
            child: Column(
              children: [
                WalletTopBar(
                  backgroundColor: recoveryColor(context, 0xFF0B0B0B),
                  titleColor: recoveryColor(context, 0xFFF5F5F5),
                  navigationIconColor: recoveryColor(context, 0xFFA4A4A4),
                  title: walletText(
                    context,
                    zh: _isCrossChain ? '确认跨链兑换' : '确认兑换',
                    en: _isCrossChain
                        ? 'Confirm cross-chain swap'
                        : 'Confirm swap',
                    zhTw: _isCrossChain ? '確認跨鏈兌換' : '確認兌換',
                  ),
                  onBack: () => Navigator.of(context).pop(),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : _error != null
                        ? _errorCard(context)
                        : _details(context, _preparation!),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                  child: WalletBottomAction(
                    label: _busy
                        ? walletText(
                            context,
                            zh: '正在处理',
                            en: 'Processing',
                            zhTw: '正在處理',
                          )
                        : walletText(
                            context,
                            zh: '贴卡签名并兑换',
                            en: 'Tap card and swap',
                            zhTw: '貼卡簽名並兌換',
                          ),
                    loading: _busy,
                    subdued: true,
                    leading: CardTapIcon(
                      size: 20,
                      color: _loading || _error != null
                          ? recoveryColor(context, 0xFF626262)
                          : const Color(0xFFF5F5F5),
                    ),
                    light: recoveryLight(context),
                    onPressed: _loading || _error != null || _busy
                        ? null
                        : _confirm,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _details(BuildContext context, _SwapPreparation preparation) {
    final buyDisplay = formatSwapQuoteAmount(
      swapAmountFromBaseUnits(preparation.swap.buyAmount, widget.buyDecimals),
    );
    final approvalFee = preparation.approval?.fee;
    final minimum = formatSwapQuoteAmount(
      swapAmountFromBaseUnits(
        preparation.swap.minBuyAmount,
        widget.buyDecimals,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_fundingRequestError != null) ...[
          _card(
            context,
            children: [
              Text(
                _fundingRequestError!.missingRefreshEndpoint
                    ? walletText(
                        context,
                        zh: '兑换服务暂未就绪，请稍后重试。',
                        en: 'The swap service is not ready. Please try again later.',
                        zhTw: '兌換服務暫未就緒，請稍後重試。',
                      )
                    : walletText(
                        context,
                        zh: '暂时无法校验链上余额，请检查网络后重试。',
                        en: 'Unable to check the on-chain balance. Check your connection and retry.',
                        zhTw: '暫時無法驗證鏈上餘額，請檢查網路後重試。',
                      ),
                key: const Key('swap-funding-request-error'),
                style: TextStyle(color: recoveryColor(context, 0xFFF5F5F5)),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        _card(
          context,
          children: [
            _assetAmount(
              context,
              label: walletText(context, zh: '支付', en: 'You pay', zhTw: '支付'),
              amount: _sellAmountDisplay,
              symbol: widget.sellSymbol,
              iconUrl: widget.sellIconUrl,
              chain: widget.originChainName,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Divider(color: recoveryColor(context, 0xFF292929)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Icon(
                      Icons.south_rounded,
                      size: 20,
                      color: recoveryColor(context, 0xFFA4A4A4),
                    ),
                  ),
                  Expanded(
                    child: Divider(color: recoveryColor(context, 0xFF292929)),
                  ),
                ],
              ),
            ),
            _assetAmount(
              context,
              label: walletText(
                context,
                zh: '预计收到',
                en: 'You receive',
                zhTw: '預計收到',
              ),
              amount: '≈ $buyDisplay',
              symbol: widget.buySymbol,
              iconUrl: widget.buyIconUrl,
              chain: widget.destinationChainName,
              prominent: true,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          walletText(context, zh: '兑换详情', en: 'Swap details', zhTw: '兌換詳情'),
          style: TextStyle(
            color: recoveryColor(context, 0xFFA4A4A4),
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 8),
        _card(
          context,
          children: [
            if (approvalFee != null)
              _row(
                context,
                walletText(
                  context,
                  zh: '授权网络费',
                  en: 'Approval network fee',
                  zhTw: '授權網路費',
                ),
                '${formatNetworkFee(double.parse(approvalFee))} ${widget.originNativeSymbol}',
              ),
            _row(
              context,
              walletText(
                context,
                zh: _isCrossChain ? '跨链网络费' : '兑换网络费',
                en: _isCrossChain
                    ? 'Cross-chain network fee'
                    : 'Swap network fee',
                zhTw: _isCrossChain ? '跨鏈網路費' : '兌換網路費',
              ),
              '${formatNetworkFee(double.parse(preparation.swap.transaction.fee))} ${widget.originNativeSymbol}',
            ),
            _row(
              context,
              walletText(
                context,
                zh: '滑点保护',
                en: 'Slippage tolerance',
                zhTw: '滑點保護',
              ),
              '${_slippageBps / 100}%',
            ),
            Divider(color: recoveryColor(context, 0xFF292929), height: 16),
            _row(
              context,
              walletText(
                context,
                zh: '最低收到',
                en: 'Minimum received',
                zhTw: '最低收到',
              ),
              '$minimum ${widget.buySymbol}',
              strong: true,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.shield_outlined,
              size: 20,
              color: recoveryColor(context, 0xFFA4A4A4),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    walletText(
                      context,
                      zh: '由硬件钱包签名',
                      en: 'Signed with your hardware wallet',
                      zhTw: '由硬體錢包簽名',
                    ),
                    style: TextStyle(
                      color: recoveryColor(context, 0xFFF5F5F5),
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    walletText(
                      context,
                      zh: approvalFee != null
                          ? '需两次贴卡：授权 → 等待授权 → 兑换签名。保护范围内的报价变化自动继续。'
                          : '只需一次贴卡签名。保护范围内的报价变化自动继续。',
                      en: approvalFee != null
                          ? 'Two card taps: approve → wait → sign swap. Quote changes within your limits continue automatically.'
                          : 'One card tap to sign. Quote changes within your limits continue automatically.',
                      zhTw: approvalFee != null
                          ? '需兩次貼卡：授權 → 等待授權 → 兌換簽名。保護範圍內的報價變化自動繼續。'
                          : '只需一次貼卡簽名。保護範圍內的報價變化自動繼續。',
                    ),
                    style: TextStyle(
                      color: recoveryColor(context, 0xFFA4A4A4),
                      fontSize: 12,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _assetAmount(
    BuildContext context, {
    required String label,
    required String amount,
    required String symbol,
    required String? iconUrl,
    required String chain,
    bool prominent = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: recoveryColor(context, 0xFFA4A4A4),
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              chain,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: recoveryColor(context, 0xFFA4A4A4),
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          WalletTokenIcon(primaryUrl: iconUrl, primarySymbol: symbol, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    amount,
                    style: TextStyle(
                      color: recoveryColor(context, 0xFFF5F5F5),
                      fontSize: prominent ? 28 : 24,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.8,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    symbol,
                    style: TextStyle(
                      color: recoveryColor(context, 0xFFF5F5F5),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _errorCard(BuildContext context) => _card(
    context,
    children: [
      Text(
        walletText(
          context,
          zh: _isCrossChain
              ? '无法安全准备跨链交易，请返回检查兑换信息后重试。'
              : '无法安全准备兑换交易，请返回检查兑换信息后重试。',
          en: _isCrossChain
              ? 'The cross-chain transaction could not be prepared safely. Review the swap details and retry.'
              : 'The swap transaction could not be prepared safely. Review the swap details and retry.',
          zhTw: _isCrossChain
              ? '無法安全準備跨鏈交易，請返回檢查兌換資訊後重試。'
              : '無法安全準備兌換交易，請返回檢查兌換資訊後重試。',
        ),
        style: TextStyle(
          color: recoveryColor(context, 0xFFF5F5F5),
          height: 1.4,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _errorHint(context),
        key: const Key('swap-preparation-error-reason'),
        style: TextStyle(
          color: recoveryColor(context, 0xFFA4A4A4),
          height: 1.4,
        ),
      ),
      const SizedBox(height: 12),
      TextButton(
        onPressed: _load,
        child: Text(walletText(context, zh: '重试', en: 'Retry', zhTw: '重試')),
      ),
    ],
  );

  String _failureCode(Object error) => switch (error) {
    TimeoutException() => 'PREPARATION_TIMEOUT',
    ZeroXSettlerRegistryException(:final code) => code,
    BlockchainSdkException(:final code) => code,
    ZeroXSwapException(:final code) => code,
    _ => 'PREPARATION_FAILED',
  };

  String _errorHint(BuildContext context) {
    if (_error is ZeroXSwapException &&
        (_error as ZeroXSwapException).code == 'SWAP_SERVICE_UNAVAILABLE') {
      return walletText(
        context,
        zh: '兑换服务暂时不可用，请稍后重试。',
        en: 'The swap service is temporarily unavailable. Please retry shortly.',
        zhTw: '兌換服務暫時無法使用，請稍後重試。',
      );
    }
    if (_error is TimeoutException ||
        (_error is ZeroXSwapException &&
            (_error as ZeroXSwapException).code == 'SWAP_REQUEST_TIMEOUT')) {
      return walletText(
        context,
        zh: '准备兑换超时，请检查网络连接后重试。',
        en: 'Swap preparation timed out. Check your connection and retry.',
        zhTw: '準備兌換逾時，請檢查網路連線後重試。',
      );
    }
    if (_loadStage == 'registry') {
      return walletText(
        context,
        zh: '无法完成区块链合约验证，已阻止签名。请稍后重新获取报价。',
        en: 'The blockchain contract could not be verified. Signing is blocked. Refresh the quote shortly.',
        zhTw: '無法完成區塊鏈合約驗證，已阻止簽名。請稍後重新取得報價。',
      );
    }
    if (_loadStage == 'verification') {
      return walletText(
        context,
        zh: '无法安全验证交易，已阻止签名。请重新获取报价。',
        en: 'The transaction could not be safely verified. Refresh the quote before signing.',
        zhTw: '無法安全驗證交易，已阻止簽名。請重新取得報價。',
      );
    }
    return _loadStage == 'wallet'
        ? walletText(
            context,
            zh: '无法读取当前钱包，请返回钱包页面重试。',
            en: 'The current wallet could not be read. Return to the wallet and retry.',
            zhTw: '無法讀取目前錢包，請返回錢包頁面重試。',
          )
        : walletText(
            context,
            zh: '未能准备正式报价或网络费，请稍后重试。',
            en: 'The firm quote or network fee could not be prepared. Please retry shortly.',
            zhTw: '未能準備正式報價或網路費，請稍後重試。',
          );
  }

  Widget _card(BuildContext context, {required List<Widget> children}) =>
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: recoveryColor(context, 0xFF181818),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: recoveryLight(context)
                ? const Color(0xFFE3E3E3)
                : const Color(0xFF222222),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    bool strong = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: recoveryColor(context, 0xFFA4A4A4),
              fontSize: 13,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: recoveryColor(context, 0xFFF5F5F5),
              fontFeatures: const [FontFeature.tabularFigures()],
              fontSize: 13,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  void _showError(Object error) {
    if (error is WalletCardMismatchException) {
      WalletTopTip.showError(
        context,
        AppLocalizations.of(context).wrongWalletCard,
      );
      return;
    }
    if (error is SwapFundingException) {
      final message = switch (error.reason) {
        SwapFundingFailure.balanceUnavailable => walletText(
          context,
          zh: '无法获取最新链上余额，请稍后重试。',
          en: 'Unable to retrieve the latest on-chain balances. Please retry shortly.',
          zhTw: '無法取得最新鏈上餘額，請稍後重試。',
        ),
        SwapFundingFailure.insufficientSellAsset =>
          widget.sellIsNative
              ? walletText(
                  context,
                  zh: '${widget.sellSymbol} 余额不足以支付兑换数量及网络费用。',
                  en: 'Insufficient ${widget.sellSymbol} for the swap amount and network fee.',
                  zhTw: '${widget.sellSymbol} 餘額不足以支付兌換數量及網路費用。',
                )
              : walletText(
                  context,
                  zh: '${widget.sellSymbol} 余额不足以支付兑换数量。',
                  en: 'Insufficient ${widget.sellSymbol} balance for this swap.',
                  zhTw: '${widget.sellSymbol} 餘額不足以支付兌換數量。',
                ),
        SwapFundingFailure.insufficientNativeFee => walletText(
          context,
          zh: '${widget.originNativeSymbol} 余额不足以支付网络费用。',
          en: 'Insufficient ${widget.originNativeSymbol} to pay the network fee.',
          zhTw: '${widget.originNativeSymbol} 餘額不足以支付網路費用。',
        ),
      };
      WalletTopTip.showError(context, message);
      return;
    }
    WalletTopTip.showError(
      context,
      error.toString().replaceFirst(RegExp(r'^[^:]+:\s*'), ''),
    );
  }

  bool _showCardPinError(CardStatusException error) {
    final statusWord = error.statusWord.toUpperCase();
    final l10n = AppLocalizations.of(context);
    final String message;
    if (statusWord.startsWith('63C')) {
      final retries = int.tryParse(statusWord.substring(3), radix: 16) ?? 0;
      message = l10n.cardPinErrorIncorrectWithRemaining(retries);
    } else if (statusWord == '6983') {
      message = l10n.cardPinErrorBlocked;
    } else {
      return false;
    }
    WalletTopTip.showError(context, message);
    return true;
  }
}

_VerifiedTransaction _verifiedTransaction(Map<String, Object?> verified) {
  final rawTx = _map(verified['rawTx'] ?? verified['data'], '待签交易');
  final signDataHex =
      (verified['signDataHex'] ?? rawTx['signDataHex'])?.toString() ?? '';
  final normalized = signDataHex.replaceFirst(
    RegExp(r'^0x', caseSensitive: false),
    '',
  );
  if (normalized.isEmpty ||
      normalized.length.isOdd ||
      !RegExp(r'^[0-9a-fA-F]+$').hasMatch(normalized)) {
    throw const FormatException('待签交易摘要无效');
  }
  return _VerifiedTransaction(
    rawTx: rawTx,
    signDataHex: signDataHex,
    fee: _fee(verified),
  );
}

Map<String, Object?> _map(Object? value, String name) {
  if (value is! Map) throw FormatException('$name 格式无效');
  return value.map((key, value) => MapEntry(key.toString(), value as Object?));
}

String _fee(Map<String, Object?> value) {
  final fee = value['transactionFee']?.toString().trim() ?? '';
  final parsed = double.tryParse(fee);
  if (parsed == null || !parsed.isFinite || parsed < 0) {
    throw const FormatException('网络费格式无效');
  }
  return fee;
}

String? _allowanceSpender(Map<String, Object?> quote) {
  if (quote['provider']?.toString().toLowerCase() == 'okx') {
    final spender = quote['spender']?.toString() ?? '';
    if (spender.isEmpty) return null;
    final valid = _isTronTokenAddress(quote, spender)
        ? RegExp(r'^T[1-9A-HJ-NP-Za-km-z]{33}$').hasMatch(spender)
        : RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(spender);
    if (!valid) throw const FormatException('OKX 授权地址无效');
    return spender;
  }
  final issues = quote['issues'];
  if (issues is! Map) return null;
  final allowance = issues['allowance'];
  if (allowance == null) return null;
  if (allowance is! Map) throw const FormatException('0x 授权信息无效');
  final spender = allowance['spender']?.toString() ?? '';
  if (!RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(spender)) {
    throw const FormatException('0x 授权地址无效');
  }
  return spender;
}

bool _isTronTokenAddress(Map<String, Object?> quote, String spender) =>
    quote['chainId']?.toString() == '195' ||
    (spender.startsWith('T') && quote['provider']?.toString() == 'okx');

bool _isNativeToken(String address) =>
    address.toLowerCase() == zeroXNativeTokenAddress.toLowerCase() ||
    address == _tronNativeTokenAddress ||
    address == _solanaCrossChainNativeAddress;

String _solanaQuoteTokenAddress(String tokenAddress) =>
    _isNativeToken(tokenAddress)
    ? _solanaCrossChainNativeAddress
    : tokenAddress;

class _WalletSigningMaterial {
  const _WalletSigningMaterial({
    required this.walletId,
    required this.secp256k1PublicKeyHex,
    required this.secp256k1Shares,
    required this.ed25519PublicKeyHex,
    required this.ed25519Shares,
  });

  final String walletId;
  final String secp256k1PublicKeyHex;
  final Map<int, Map<String, String>> secp256k1Shares;
  final String ed25519PublicKeyHex;
  final Map<int, String> ed25519Shares;

  String publicKeyHexFor(String chainCode) =>
      chainCode.trim().toUpperCase() == 'SOLANA'
      ? ed25519PublicKeyHex
      : secp256k1PublicKeyHex;
}

class _VerifiedTransaction {
  const _VerifiedTransaction({
    required this.rawTx,
    required this.signDataHex,
    required this.fee,
  });

  final Map<String, Object?> rawTx;
  final String signDataHex;
  final String fee;
}

class _VerifiedSwap {
  const _VerifiedSwap({
    required this.transaction,
    required this.quote,
    required this.buyAmount,
    required this.minBuyAmount,
  });

  final _VerifiedTransaction transaction;
  final Map<String, Object?> quote;
  final String buyAmount;
  final String minBuyAmount;
}

class _SwapPreparation {
  const _SwapPreparation({required this.swap, required this.approval});

  final _VerifiedSwap swap;
  final _VerifiedTransaction? approval;
}

class _SwapSigningCancelled implements Exception {
  const _SwapSigningCancelled();
}
