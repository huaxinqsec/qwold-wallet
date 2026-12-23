import 'dart:async';
import 'dart:convert';

import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/core/crypto/single_nonce_ed25519_signer.dart';
import 'package:qwold/core/crypto/single_nonce_secp256k1_signer.dart';
import 'package:qwold/core/crypto/wallet_card_mismatch_exception.dart';
import 'package:qwold/core/data/database/wallet_database.dart';
import 'package:qwold/core/data/repositories/wallet_repositories.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/core/network/wallet_server_build_client.dart';
import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/apdu.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/secure_storage/secure_storage.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/nfc_scan_bottom_sheet.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_card_pin_sheet.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:qwold/shared/widgets/wallet_top_tip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import 'solana_transfer_error.dart';
import 'transfer_form_screen.dart';
import 'transfer_result_screen.dart';

void validateTokenContractAddress(TransferFormAsset asset) {
  if (asset.isToken && (asset.contractAddress?.trim().isEmpty ?? true)) {
    throw StateError('Token contract address is missing');
  }
}

class TransferConfirmScreen extends StatelessWidget {
  const TransferConfirmScreen({
    required this.asset,
    required this.recipient,
    required this.amount,
    required this.networkFee,
    this.isMaximum = false,
    super.key,
  });
  final TransferFormAsset asset;
  final String recipient;
  final double amount;
  final double networkFee;
  final bool isMaximum;
  @override
  Widget build(BuildContext context) => AssetFlowTheme(
    child: _TransferConfirmScreenContent(
      asset: asset,
      recipient: recipient,
      amount: amount,
      networkFee: networkFee,
      isMaximum: isMaximum,
    ),
  );
}

class _TransferConfirmScreenContent extends ConsumerStatefulWidget {
  const _TransferConfirmScreenContent({
    required this.asset,
    required this.recipient,
    required this.amount,
    required this.networkFee,
    this.isMaximum = false,
  });
  final TransferFormAsset asset;
  final String recipient;
  final double amount;
  final double networkFee;
  final bool isMaximum;

  @override
  ConsumerState<_TransferConfirmScreenContent> createState() =>
      _TransferConfirmScreenState();
}

String transactionVerificationMaximumFee({
  required String chainCode,
  required double confirmedFee,
  required String serverFee,
}) => chainCode.trim().toUpperCase() == 'XRP'
    ? confirmedFee.toString()
    : serverFee;

/// Returns the human-readable chain name used only by the confirmation page.
///
/// `networkSymbol` is intentionally kept for fee units (for example, TRX),
/// while the two network labels on this page should identify the chain
/// (Tron).  Prefer the chain code so token symbols cannot leak into the label.
String transferConfirmNetworkName(TransferFormAsset asset) {
  final code = asset.chainCode.trim().toUpperCase();
  final mapped = switch (code) {
    'TRX' || 'TRON' => 'Tron',
    'ETH' || 'ETHEREUM' || 'EVM:1' => 'Ethereum',
    'SOL' || 'SOLANA' => 'Solana',
    'BTC' || 'BITCOIN' => 'Bitcoin',
    'BSC' || 'BNB' || 'BNB CHAIN' => 'BNB Chain',
    'APT' || 'APTOS' => 'Aptos',
    'SUI' => 'Sui',
    'XRP' || 'RIPPLE' => 'Ripple',
    'XLM' || 'STELLAR' => 'Stellar',
    'ADA' || 'CARDANO' => 'Cardano',
    'TON' => 'TON',
    'DOGE' || 'DOGECOIN' => 'Dogecoin',
    'LTC' || 'LITECOIN' => 'Litecoin',
    'NEAR' || 'NEAR PROTOCOL' => 'Near',
    _ => null,
  };
  if (mapped != null) return mapped;

  final networkName = asset.networkName.trim();
  if (networkName.isNotEmpty) return networkName;
  return asset.networkSymbol.trim();
}

class _TransferConfirmScreenState
    extends WalletBoundState<_TransferConfirmScreenContent> {
  @override
  bool get locksWalletSession => true;

  bool _busy = false;
  bool _preparingTransaction = false;
  Object? _preparationError;
  late double _networkFee;
  Future<_Secp256k1PreparationResult>? _secp256k1Preparation;
  late final Future<WalletDatabase> _walletDatabaseFuture;
  late final SecureStorage _secureStorage;
  late final WalletServerBuildClient _walletServerBuildClient;
  late final BlockchainSdkApi _blockchainSdkApi;
  late final WalletNfcPlatform _walletNfcPlatform;
  bool _disposed = false;

  bool get _usesSecp256k1 =>
      usesSecp256k1CardSigning(widget.asset.chainCode, widget.asset.symbol);

  @override
  void initState() {
    super.initState();
    _walletDatabaseFuture = ref.read(walletDatabaseProvider.future);
    _secureStorage = ref.read(secureStorageProvider);
    _walletServerBuildClient = ref.read(walletServerBuildClientProvider);
    _blockchainSdkApi = ref.read(blockchainSdkApiProvider);
    _walletNfcPlatform = ref.read(walletNfcPlatformProvider);
    _networkFee = widget.networkFee;
    if (_usesSecp256k1) {
      _preparingTransaction = true;
      unawaited(_ensureSecp256k1Preparation());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _throwIfDisposed() {
    if (_disposed || !walletSession.isActive) {
      throw const _TransactionPreparationCancelled();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: assetColor(context, 0xFF0B0B0B),
    appBar: _ConfirmSendTopBar(onBack: () => Navigator.of(context).pop()),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                children: [
                  _ConfirmIntro(
                    asset: widget.asset,
                    preparing: _preparingTransaction,
                  ),
                  const SizedBox(height: 14),
                  _transferCard(),
                  const SizedBox(height: 10),
                  _detailCard(),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.shield_outlined,
                        color: assetColor(context, 0xFFA4A4A4),
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          walletText(
                            context,
                            zh: '签名之前请核对收款地址和网络费',
                            en: 'Verify recipient and fee before signing',
                            zhTw: '簽名之前請核對收款地址和網路費',
                          ),
                          style: TextStyle(
                            color: assetColor(context, 0xFFA4A4A4),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          _confirmButton(),
        ],
      ),
    ),
  );

  Widget _transferCard() => Column(
    children: [
      Text(
        walletText(context, zh: '发送', en: 'SEND', zhTw: '發送'),
        style: TextStyle(
          color: assetColor(context, 0xFFA4A4A4),
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 2,
        ),
      ),
      const SizedBox(height: 8),
      WalletTokenIcon(
        primaryAsset: widget.asset.displayPrimaryAsset,
        primaryUrl: widget.asset.displayPrimaryUrl,
        secondaryAsset: widget.asset.isToken
            ? widget.asset.secondaryAsset
            : null,
        secondaryUrl: widget.asset.isToken ? widget.asset.secondaryUrl : null,
        primarySymbol: widget.asset.displaySymbol,
        secondarySymbol: widget.asset.isToken
            ? widget.asset.networkSymbol
            : null,
        size: 64,
      ),
      const SizedBox(height: 6),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '${_plainNumber(widget.amount)} ${widget.asset.displaySymbol}',
          style: TextStyle(
            color: assetColor(context, 0xFFF5F5F5),
            fontSize: 30,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      const SizedBox(height: 4),
      Text(
        '≈ \$${_plainNumber(widget.amount * widget.asset.usd)}',
        style: TextStyle(color: assetColor(context, 0xFFA4A4A4), fontSize: 16),
      ),
      const SizedBox(height: 12),
      _ConfirmCard(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                walletText(context, zh: '至', en: 'TO', zhTw: '至'),
                style: TextStyle(
                  color: assetColor(context, 0xFFA4A4A4),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: assetColor(context, 0xFF202020),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.grid_view_rounded,
                      color: assetColor(context, 0xFFF5F5F5),
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.recipient,
                      style: TextStyle(
                        color: assetColor(context, 0xFFF5F5F5),
                        fontSize: 14,
                        height: 1.25,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  _CopyAddressButton(
                    onPressed: () => _copyAddress(widget.recipient),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _detailCard() => _ConfirmCard(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Column(
        children: [
          _ConfirmDetailRow(
            icon: Icons.person,
            label: walletText(context, zh: '从', en: 'From', zhTw: '從'),
            value: _formatAddress(widget.asset.senderAddress),
            onCopy: () => _copyAddress(widget.asset.senderAddress),
          ),
          _ConfirmDetailRow(
            icon: Icons.hub_outlined,
            label: walletText(context, zh: '网络', en: 'Network', zhTw: '網路'),
            value: transferConfirmNetworkName(widget.asset),
          ),
          _ConfirmDetailRow(
            icon: Icons.local_fire_department_outlined,
            label: walletText(
              context,
              zh: '预估网络费',
              en: 'Estimated network fee',
              zhTw: '預估網路費',
            ),
            value:
                '${formatNetworkFee(_networkFee)} ${widget.asset.displayFeeSymbol}',
            subValue: '≈ \$${_plainNumber(_networkFee * widget.asset.usd)}',
          ),
        ],
      ),
    ),
  );

  Widget _confirmButton() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        WalletBottomAction(
          onPressed: _busy || _preparingTransaction || _preparationError != null
              ? null
              : _signAndBroadcast,
          loading: _busy || _preparingTransaction,
          monochrome: true,
          label: walletText(
            context,
            zh: '确认并签名',
            en: 'Confirm & sign',
            zhTw: '確認並簽名',
          ),
        ),
        const SizedBox(height: 5),
        Text(
          walletText(
            context,
            zh: '将在硬件钱包上再次确认',
            en: 'You will review this on your hardware wallet',
            zhTw: '將在硬體錢包上再次確認',
          ),
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 11,
          ),
        ),
      ],
    ),
  );

  Future<void> _copyAddress(String address) async {
    await Clipboard.setData(ClipboardData(text: address));
    if (!mounted) return;
    WalletTopTip.showSuccess(
      context,
      walletText(context, zh: '地址已复制', en: 'Address copied', zhTw: '地址已複製'),
    );
  }

  Future<void> _signAndBroadcast() async {
    if (!mounted) return;
    if (_usesSecp256k1) {
      await _signSecp256k1();
    } else {
      await _signEd25519();
    }
  }

  Future<_Secp256k1PreparationResult> _ensureSecp256k1Preparation() {
    final existing = _secp256k1Preparation;
    if (existing != null) return existing;
    if (mounted) setState(() => _preparingTransaction = true);
    final preparation = _prepareSecp256k1Transaction();
    _secp256k1Preparation = preparation;
    preparation.then((result) {
      if (!mounted) return;
      setState(() {
        _preparingTransaction = false;
        _preparationError = result.error;
      });
    });
    return preparation;
  }

  Future<_Secp256k1PreparationResult> _prepareSecp256k1Transaction() async {
    final stopwatch = Stopwatch()..start();
    final chainCode = sdkChainCode(widget.asset.chainCode, widget.asset.symbol);
    final normalizedChainCode = chainCode.toLowerCase();
    final buildChainCode =
        normalizedChainCode == 'tron' || normalizedChainCode == 'trx'
        ? 'tron'
        : chainCode;
    debugPrint('[TransferPerf] transaction prebuild started chain=$chainCode');
    try {
      validateTokenContractAddress(widget.asset);
      final database = await _walletDatabaseFuture;
      _throwIfDisposed();
      final wallet = await walletSession.wallet;
      _throwIfDisposed();
      if (wallet == null) throw StateError('当前钱包不存在');
      walletSession.check();
      await requireWalletAddress(
        database.database,
        wallet.id,
        widget.asset.network,
        widget.asset.senderAddress,
      );
      walletSession.check();
      final bytes = await _secureStorage.read('wallet-secrets-v1:${wallet.id}');
      _throwIfDisposed();
      if (bytes == null) throw StateError('钱包签名密钥不存在');
      final json = jsonDecode(String.fromCharCodes(bytes));
      if (json['publicKeyHex']?.toString().toLowerCase() !=
          wallet.publicKeyHex.toLowerCase()) {
        throw const WalletCardMismatchException();
      }
      final publicKeyHex = json['secp256k1PublicKeyHex'].toString();
      final shares = (json['secp256k1AppShares'] as Map).map(
        (key, value) => MapEntry(
          int.parse(key.toString()),
          (value as Map).map(
            (shareKey, shareValue) =>
                MapEntry(shareKey.toString(), shareValue.toString()),
          ),
        ),
      );
      final request = <String, Object?>{
        'code': buildChainCode,
        'senderAddr': widget.asset.senderAddress,
        'receiverAddr': widget.recipient,
        'network': widget.asset.network,
        'amount': widget.amount,
        'isMax': widget.isMaximum ? 1 : 0,
        'maxReserveAmount': widget.asset.maximumReserveAmount,
        'rpcUrl': widget.asset.rpcUrl,
        'chainId': sdkChainId(
          widget.asset.chainCode,
          widget.asset.symbol,
          widget.asset.chainId,
          network: widget.asset.network,
        ),
        'feePerB': null,
        'contractAddress': widget.asset.contractAddress,
        'publicKey': publicKeyHex,
      };
      final buildResponse = await _buildVerifiedTransaction(request);
      _throwIfDisposed();
      final verifiedFee = _transactionFee(buildResponse);
      if (mounted) setState(() => _networkFee = verifiedFee);
      final rawTx = _mapValue(buildResponse['rawTx'] ?? buildResponse['data']);
      final messageHex =
          (buildResponse['signDataHex'] ??
                  buildResponse['rawDataHex'] ??
                  rawTx['signDataHex'] ??
                  rawTx['rawDataHex'])
              ?.toString();
      if (messageHex == null || messageHex.isEmpty) {
        throw StateError('原始交易缺少签名数据');
      }
      final signingPayloads = _signingPayloads(rawTx, messageHex);
      debugPrint(
        '[TransferPerf] transaction prebuild completed '
        'chain=$chainCode elapsedMs=${stopwatch.elapsedMilliseconds}',
      );
      return _Secp256k1PreparationResult.success(
        _Secp256k1Preparation(
          database: database.database,
          walletId: wallet.id,
          publicKeyHex: publicKeyHex,
          shares: shares,
          rawTx: rawTx,
          signingPayloads: signingPayloads,
          submittedAmount: _submittedAmount(buildResponse, rawTx),
        ),
      );
    } catch (error, stackTrace) {
      if (_disposed || error is _TransactionPreparationCancelled) {
        debugPrint(
          '[TransferPerf] transaction prebuild cancelled chain=$chainCode',
        );
        return _Secp256k1PreparationResult.failure(error, stackTrace);
      }
      debugPrint(
        '[TransferPerf] transaction prebuild failed '
        'chain=$chainCode elapsedMs=${stopwatch.elapsedMilliseconds} '
        'error=${error.runtimeType} details=$error',
      );
      AppLogger.error(
        'Transaction prebuild failed',
        error: error,
        stackTrace: stackTrace,
        context: {'chainCode': chainCode},
      );
      return _Secp256k1PreparationResult.failure(error, stackTrace);
    }
  }

  Future<Map<String, Object?>> _buildVerifiedTransaction(
    Map<String, Object?> request,
  ) {
    _throwIfDisposed();
    final amount = widget.amount;
    final balance = widget.asset.balance;
    final decimals = widget.asset.decimals;
    final confirmedFee = widget.networkFee;
    final chainCode = request['code']?.toString() ?? '';
    return retryOnceOnBlockchainSdkHandlerError(
      () async {
        _throwIfDisposed();
        final response = await _walletServerBuildClient.prepareForSigning(
          request,
        );
        _throwIfDisposed();
        final serverFee = request['code']?.toString().toUpperCase() == 'SUI'
            ? _suiGasBudgetFeeText(response)
            : _transactionFeeText(response);
        final parsedServerFee = double.tryParse(serverFee);
        if (parsedServerFee == null ||
            !parsedServerFee.isFinite ||
            parsedServerFee < 0) {
          throw const FormatException('Invalid transaction fee response');
        }
        if (exceedsSpendableBalance(amount: amount, balance: balance)) {
          throw StateError('转账额超过可用余额');
        }
        final maximumFee = transactionVerificationMaximumFee(
          chainCode: request['code']?.toString() ?? '',
          confirmedFee: confirmedFee,
          serverFee: serverFee,
        );
        if (usesServerBuiltSigningPayload(request['code']?.toString() ?? '')) {
          final rawTx = response['rawTx'];
          if (rawTx is! Map || rawTx.isEmpty) {
            throw const FormatException('Server signing payload is missing');
          }
          return {...response, 'transactionFee': maximumFee};
        }
        final verified = await _blockchainSdkApi.call(
          'verifyCommonServerTransaction',
          {
            'intent': {
              ...request,
              'decimals': decimals,
              'maximumFee': maximumFee,
            },
            'response': response,
          },
        );
        _throwIfDisposed();
        return verified;
      },
      onRetry: (error) {
        debugPrint(
          '[TransferPerf] transaction verification failed; rebuilding once '
          'chain=$chainCode message=${error.message}',
        );
      },
    );
  }

  Future<void> _signEd25519() async {
    setState(() => _busy = true);
    var cardSigningStarted = false;
    var cardSigningCompleted = false;
    try {
      validateTokenContractAddress(widget.asset);
      final database = await _walletDatabaseFuture;
      final wallet = await walletSession.wallet;
      if (wallet == null) throw StateError('当前钱包不存在');
      walletSession.check();
      await requireWalletAddress(
        database.database,
        wallet.id,
        widget.asset.network,
        widget.asset.senderAddress,
      );
      walletSession.check();
      final secretsBytes = await _secureStorage.read(
        'wallet-secrets-v1:${wallet.id}',
      );
      if (secretsBytes == null) throw StateError('钱包签名密钥不存在');
      final secretJson = jsonDecode(String.fromCharCodes(secretsBytes));
      if (secretJson['publicKeyHex']?.toString().toLowerCase() !=
          wallet.publicKeyHex.toLowerCase()) {
        throw const WalletCardMismatchException();
      }
      final appShares = (secretJson['appSharesLeHex'] as Map).map(
        (key, value) => MapEntry(int.parse(key.toString()), value.toString()),
      );
      final publicKeyHex = secretJson['publicKeyHex'].toString();
      final buildResponse = await _buildVerifiedTransaction({
        'code': sdkChainCode(widget.asset.chainCode, widget.asset.symbol),
        'senderAddr': widget.asset.senderAddress,
        'receiverAddr': widget.recipient,
        'network': widget.asset.network,
        'amount': widget.amount,
        'isMax': widget.isMaximum ? 1 : 0,
        'maxReserveAmount': widget.asset.maximumReserveAmount,
        'rpcUrl': widget.asset.rpcUrl,
        'chainId': sdkChainId(
          widget.asset.chainCode,
          widget.asset.symbol,
          widget.asset.chainId,
          network: widget.asset.network,
        ),
        'feePerB': null,
        'contractAddress': widget.asset.contractAddress,
        'publicKey': publicKeyHex,
      });
      final rawTx = _mapValue(buildResponse['rawTx'] ?? buildResponse['data']);
      final submittedAmount = _submittedAmount(buildResponse, rawTx);
      final messageHex =
          (buildResponse['signDataHex'] ??
                  buildResponse['rawDataHex'] ??
                  rawTx['signDataHex'] ??
                  rawTx['rawDataHex'])
              ?.toString();
      if (messageHex == null || messageHex.isEmpty) {
        throw StateError('原始交易缺少签名数据');
      }
      if (!mounted) return;
      final pin = await showWalletCardPinSheet(context);
      if (!mounted || pin == null) return;
      Uint8List? signature;
      cardSigningStarted = true;
      await showNfcScanBottomSheet(
        context: context,
        title: walletText(
          context,
          zh: '请贴卡完成签名',
          en: 'Tap a card to sign',
          zhTw: '請貼卡完成簽名',
        ),
        hint: walletText(
          context,
          zh: '请将三张卡片中的任意一张贴在手机背面，并保持不动，直至签名完成。',
          en: 'Tap any of your 3 cards to sign the transaction. Hold until signing completes.',
          zhTw: '請將三張卡片中的任意一張貼在手機背面，並保持不動，直至簽名完成。',
        ),
        cancelLabel: walletText(context, zh: '取消', en: 'Cancel', zhTw: '取消'),
        onCancel: () => _walletNfcPlatform.stopSession(),
        operation: (onCardDetected) async {
          final client = SingleNonceCardClient(_walletNfcPlatform);
          String? failureReason;
          try {
            await client.connectAndSelect(onCardDetected: onCardDetected);
            await client.verifyPin(pin);
            signature = await SingleNonceEd25519Signer.coSign(
              client: client,
              publicKeyHex: publicKeyHex,
              appSharesLeHex: appShares,
              message: hexToBytes(messageHex),
            );
            cardSigningCompleted = true;
          } on WalletCardMismatchException {
            failureReason = 'wrongWallet';
            rethrow;
          } finally {
            await client.close(
              failureReason: failureReason,
              successful: cardSigningCompleted,
              successMessage: NfcSuccessMessage.read,
            );
          }
        },
        showIosProcessingOverlay: true,
      );
      if (!mounted || signature == null) return;
      final chainCode = sdkChainCode(
        widget.asset.chainCode,
        widget.asset.symbol,
      );
      Object? signedTx;
      if (chainCode == 'STELLAR') {
        signedTx = <String, Object?>{
          ...rawTx,
          'rawSignature': bytesToHex(signature!),
          'publicKey': publicKeyHex,
        };
      } else {
        final assembled = await _blockchainSdkApi.call('buildCommonSignedTx', {
          'code': chainCode,
          'rawTx': rawTx,
          'rawSignature': bytesToHex(signature!),
          'publicKey': publicKeyHex,
        });
        signedTx = assembled['data'] ?? assembled['signedTx'];
      }
      if (signedTx == null) throw StateError('签名交易组装结果为空');
      final broadcast = await _walletServerBuildClient
          .broadcastSignedTransaction(
            code: chainCode,
            network: widget.asset.network,
            signedTx: signedTx,
            chainId: sdkChainId(
              widget.asset.chainCode,
              widget.asset.symbol,
              widget.asset.chainId,
              network: widget.asset.network,
            ),
            walletId: wallet.id,
            address: widget.asset.senderAddress,
            contractAddress: widget.asset.contractAddress,
            assetBalanceBefore: widget.asset.balance,
          );
      debugPrint(
        '[TransferPerf] signed transaction assembled locally and broadcast by server '
        'chain=$chainCode',
      );
      final txid = broadcast['data'] ?? broadcast['txid'];
      if (txid == null || txid.toString().isEmpty) {
        throw StateError(broadcast['err']?.toString() ?? '广播交易失败');
      }
      if (mounted) {
        _showResult(
          true,
          '${_number(submittedAmount)} ${widget.asset.displaySymbol}',
        );
      }
    } on _TransactionPreparationCancelled {
      return;
    } on CardStatusException catch (error) {
      if (mounted && _showCardPinError(error)) return;
      if (mounted) _showResult(false, _friendlySigningError(error));
    } on PlatformException catch (error, stackTrace) {
      if (_handleNfcSigningException(error, stackTrace)) return;
      if (cardSigningCompleted) {
        _logTransactionSubmissionError(error, stackTrace);
        if (mounted) _showTransactionSubmissionError();
      } else if (mounted) {
        _showResult(false, '$error');
      }
    } on BlockchainSdkException catch (error, stackTrace) {
      _handleEd25519StageError(
        error,
        stackTrace,
        cardSigningStarted: cardSigningStarted,
        cardSigningCompleted: cardSigningCompleted,
      );
    } on WalletServerBuildException catch (error, stackTrace) {
      _handleEd25519StageError(
        error,
        stackTrace,
        cardSigningStarted: cardSigningStarted,
        cardSigningCompleted: cardSigningCompleted,
      );
    } catch (error, stackTrace) {
      if (!cardSigningStarted) {
        AppLogger.error(
          'Ed25519 transaction preparation failed before card scan',
          error: error,
          stackTrace: stackTrace,
          context: {'chainCode': widget.asset.chainCode},
        );
        if (mounted) _showTransactionPreparationError();
        return;
      }
      if (cardSigningCompleted) {
        _logTransactionSubmissionError(error, stackTrace);
        if (mounted) _showTransactionSubmissionError();
        return;
      }
      if (mounted) _showResult(false, _friendlySigningError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signSecp256k1() async {
    if (_preparingTransaction || _preparationError != null) return;
    setState(() => _busy = true);
    var cardSigningCompleted = false;
    try {
      debugPrint('[TransferPerf] waiting for transaction prebuild');
      final preparationResult = await _ensureSecp256k1Preparation();
      if (preparationResult.error case final error?) {
        throw _TransactionPreparationException(
          error,
          preparationResult.stackTrace,
        );
      }
      final preparation = preparationResult.preparation!;
      debugPrint('[TransferPerf] transaction prebuild available');
      if (!mounted) return;
      final pin = await showWalletCardPinSheet(context);
      if (!mounted || pin == null) return;
      debugPrint('[TransferPerf] password accepted; requesting NFC session');
      List<Uint8List>? signatures;
      await showNfcScanBottomSheet(
        context: context,
        title: walletText(
          context,
          zh: '请贴卡完成签名',
          en: 'Tap a card to sign',
          zhTw: '請貼卡完成簽名',
        ),
        hint: walletText(
          context,
          zh: '请将三张卡片中的任意一张贴在手机背面，并保持不动，直至签名完成。',
          en: 'Tap any of your 3 cards to sign the transaction. Hold until signing completes.',
          zhTw: '請將三張卡片中的任意一張貼在手機背面，並保持不動，直至簽名完成。',
        ),
        cancelLabel: walletText(context, zh: '取消', en: 'Cancel', zhTw: '取消'),
        onCancel: () => _walletNfcPlatform.stopSession(),
        operation: (onCardDetected) async {
          final client = SingleNonceCardClient(_walletNfcPlatform);
          String? failureReason;
          try {
            await client.connectAndSelect(onCardDetected: onCardDetected);
            await client.verifyPin(pin);
            signatures = [];
            for (final payload in preparation.signingPayloads) {
              signatures!.add(
                await SingleNonceSecp256k1Signer.coSign(
                  client: client,
                  publicKeyHex: preparation.publicKeyHex,
                  appShares: preparation.shares,
                  digest: hexToBytes(payload.signDataHex),
                  chainCode: sdkChainCode(
                    widget.asset.chainCode,
                    widget.asset.symbol,
                  ),
                ),
              );
            }
            cardSigningCompleted = true;
          } on WalletCardMismatchException {
            failureReason = 'wrongWallet';
            rethrow;
          } finally {
            await client.close(
              failureReason: failureReason,
              successful: cardSigningCompleted,
              successMessage: NfcSuccessMessage.read,
            );
          }
        },
        showIosProcessingOverlay: true,
      );
      if (!mounted || signatures == null || signatures!.isEmpty) return;
      final chainCode = sdkChainCode(
        widget.asset.chainCode,
        widget.asset.symbol,
      );
      final signatureHex = normalizeCardBroadcastHex(
        chainCode,
        bytesToHex(signatures!.first),
      );
      final publicKeyHex = normalizeCardBroadcastHex(
        chainCode,
        preparation.publicKeyHex,
      );
      debugPrint(
        '[TransferPerf] card signature completed chain=$chainCode '
        'signatureBytes=${signatures!.first.length} '
        'evmHexPrefix=${signatureHex.startsWith('0x')}',
      );
      _secp256k1Preparation = null;
      final signedRequest = <String, Object?>{
        'code': chainCode,
        'network': widget.asset.network,
        'rawTx': preparation.rawTx,
        'rawSignature': signatureHex,
        if (preparation.signingPayloads.length > 1)
          'signatures': [
            for (
              var index = 0;
              index < preparation.signingPayloads.length;
              index++
            )
              {
                'inputIndex': preparation.signingPayloads[index].inputIndex,
                'sighashType': preparation.signingPayloads[index].sighashType,
                'rawSignature': bytesToHex(signatures![index]),
              },
          ],
        'publicKey': publicKeyHex,
        'rpcUrl': widget.asset.rpcUrl,
        'chainId': sdkChainId(
          widget.asset.chainCode,
          widget.asset.symbol,
          widget.asset.chainId,
          network: widget.asset.network,
        ),
      };
      final assembled = await _blockchainSdkApi.call(
        'buildCommonSignedTx',
        signedRequest,
      );
      final signedTx = assembled['data'] ?? assembled['signedTx'];
      if (signedTx == null) {
        throw StateError('签名交易组装结果为空');
      }
      final broadcast = await _walletServerBuildClient
          .broadcastSignedTransaction(
            code: chainCode,
            network: widget.asset.network,
            signedTx: signedTx,
            chainId: sdkChainId(
              widget.asset.chainCode,
              widget.asset.symbol,
              widget.asset.chainId,
              network: widget.asset.network,
            ),
            walletId: preparation.walletId,
            address: widget.asset.senderAddress,
            contractAddress: widget.asset.contractAddress,
            assetBalanceBefore: widget.asset.balance,
          );
      final txid = broadcast['data'] ?? broadcast['txid'];
      if (txid == null || txid.toString().isEmpty) {
        throw StateError(broadcast['err']?.toString() ?? '广播交易失败');
      }
      if (mounted) {
        _showResult(
          true,
          '${_number(preparation.submittedAmount)} ${widget.asset.displaySymbol}',
        );
      }
    } on _TransactionPreparationException catch (error) {
      _secp256k1Preparation = null;
      AppLogger.error(
        'Transaction preparation unavailable before signing',
        error: error.cause,
        stackTrace: error.stackTrace,
        context: {'chainCode': widget.asset.chainCode},
      );
      if (mounted) {
        WalletTopTip.showError(
          context,
          walletText(
            context,
            zh: '交易数据准备失败，请检查网络后重试。',
            en: 'Could not prepare the transaction. Check your network and try again.',
            zhTw: '交易資料準備失敗，請檢查網路後重試。',
          ),
        );
      }
    } on CardStatusException catch (error) {
      if (mounted && _showCardPinError(error)) return;
      if (mounted) _showResult(false, _friendlySigningError(error));
    } on PlatformException catch (error, stackTrace) {
      if (_handleNfcSigningException(error, stackTrace)) return;
      if (cardSigningCompleted) {
        _logTransactionSubmissionError(error, stackTrace);
        if (mounted) _showTransactionSubmissionError();
      } else if (mounted) {
        _showResult(false, '$error');
      }
    } on BlockchainSdkException catch (error, stackTrace) {
      _logTransactionSubmissionError(error, stackTrace);
      if (mounted) _showTransactionSubmissionError();
    } on WalletServerBuildException catch (error, stackTrace) {
      _logTransactionSubmissionError(error, stackTrace);
      if (mounted) _showTransactionSubmissionError();
    } catch (error, stackTrace) {
      if (cardSigningCompleted) {
        _logTransactionSubmissionError(error, stackTrace);
        if (mounted) _showTransactionSubmissionError();
      } else if (mounted) {
        _showResult(false, _friendlySigningError(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  double _submittedAmount(
    Map<String, Object?> buildResponse,
    Map<String, Object?> rawTx,
  ) {
    final data = buildResponse['data'];
    final value =
        buildResponse['maxSendAmount'] ??
        (data is Map ? data['maxSendAmount'] : null) ??
        rawTx['maxSendAmount'];
    return double.tryParse(value?.toString() ?? '') ?? widget.amount;
  }

  String _transactionFeeText(Map<String, Object?> response) {
    Object? value = response['transactionFee'] ?? response['fee'];
    final data = response['data'];
    if (value == null && data is Map) {
      value = data['transactionFee'] ?? data['fee'];
    }
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty) {
      throw const FormatException('Transaction fee is missing');
    }
    return text;
  }

  String _suiGasBudgetFeeText(Map<String, Object?> response) {
    Object? transaction = response['transaction'];
    final data = response['data'];
    if (transaction == null && data is Map) transaction = data['transaction'];
    if (transaction is! Map || transaction['gasBudget'] == null) {
      throw const FormatException('SUI gas budget is missing');
    }
    return suiGasBudgetToFeeText(transaction['gasBudget']);
  }

  double _transactionFee(Map<String, Object?> response) {
    final fee = double.tryParse(_transactionFeeText(response));
    if (fee == null || !fee.isFinite || fee < 0) {
      throw const FormatException('Invalid transaction fee response');
    }
    return fee;
  }

  void _showResult(bool success, String message) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            TransferResultScreen(success: success, message: message),
      ),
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

  bool _handleNfcSigningException(
    PlatformException error,
    StackTrace stackTrace,
  ) {
    if (!error.code.startsWith('NFC_')) return false;
    if (isWalletNfcUserCancellation(error)) return true;
    AppLogger.error(
      'Wallet card NFC signing failed',
      error: error,
      stackTrace: stackTrace,
      context: {'chainCode': widget.asset.chainCode},
    );
    if (mounted) {
      WalletTopTip.showError(
        context,
        walletText(
          context,
          zh: 'NFC 连接已断开。请将卡片紧贴手机并保持不动，然后重试。',
          en: 'NFC connection lost. Please hold the card steady against the phone and try again.',
          zhTw: 'NFC 連線已中斷。請將卡片緊貼手機並保持不動，然後重試。',
        ),
      );
    }
    return true;
  }

  String _friendlySigningError(Object error) {
    if (error is WalletCardMismatchException) {
      return AppLocalizations.of(context).wrongWalletCard;
    }
    final detail = error.toString();
    final isWalletMismatch =
        detail.contains(
          'Collaborative Secp256k1 signature verification failed',
        ) ||
        detail.contains('Aggregated Ed25519 signature verification failed') ||
        detail.contains('Card Secp256k1 public key does not match wallet') ||
        detail.contains('Card Ed25519 public key does not match wallet');
    if (isWalletMismatch) {
      return walletText(
        context,
        zh: '这张卡片与当前钱包不匹配，请使用本钱包的卡片重试。',
        en: 'This card does not belong to the current wallet. Use a card from this wallet and try again.',
        zhTw: '這張卡片與目前錢包不匹配，請使用本錢包的卡片重試。',
      );
    }
    return walletText(
      context,
      zh: '卡片签名失败，请确认使用本钱包卡片并重试。',
      en: 'Card signing failed. Make sure you are using a card from this wallet and try again.',
      zhTw: '卡片簽名失敗，請確認使用本錢包卡片後重試。',
    );
  }

  void _logTransactionSubmissionError(Object error, StackTrace stackTrace) {
    AppLogger.error(
      'Signed transaction submission failed after card signing completed',
      error: error,
      stackTrace: stackTrace,
      context: {'chainCode': widget.asset.chainCode},
    );
  }

  void _handleEd25519StageError(
    Object error,
    StackTrace stackTrace, {
    required bool cardSigningStarted,
    required bool cardSigningCompleted,
  }) {
    final message = solanaTransferErrorMessage(context, error);
    if (message != null && mounted) {
      AppLogger.error(
        'Solana transfer validation failed',
        error: error,
        stackTrace: stackTrace,
      );
      WalletTopTip.showError(context, message);
      return;
    }
    if (!cardSigningStarted) {
      AppLogger.error(
        'Ed25519 transaction preparation failed before card scan',
        error: error,
        stackTrace: stackTrace,
        context: {'chainCode': widget.asset.chainCode},
      );
      if (mounted) _showTransactionPreparationError();
    } else if (cardSigningCompleted) {
      _logTransactionSubmissionError(error, stackTrace);
      if (mounted) _showTransactionSubmissionError();
    } else if (mounted) {
      _showResult(false, _friendlySigningError(error));
    }
  }

  void _showTransactionSubmissionError() {
    _showResult(
      false,
      walletText(
        context,
        zh: '卡片签名已完成，但交易提交结果未确认。请先刷新交易记录，确认未上链后再重试。',
        en: 'Card signing completed, but the submission result is unknown. Refresh transaction history and confirm it was not submitted before trying again.',
        zhTw: '卡片簽名已完成，但交易提交結果未確認。請先重新整理交易記錄，確認未上鏈後再重試。',
      ),
    );
  }

  void _showTransactionPreparationError() {
    WalletTopTip.showError(
      context,
      walletText(
        context,
        zh: '交易数据准备失败，请重新预估网络费后重试。',
        en: 'Could not prepare the transaction. Refresh the network fee and try again.',
        zhTw: '交易資料準備失敗，請重新預估網路費後重試。',
      ),
    );
  }

  Map<String, Object?> _mapValue(Object? value) {
    if (value is Map) {
      return value.map((key, value) => MapEntry(key.toString(), value));
    }
    throw StateError('原始交易格式无效');
  }

  List<_SigningPayload> _signingPayloads(
    Map<String, Object?> rawTx,
    String fallback,
  ) {
    final values = rawTx['signingPayloads'];
    if (values is! List || values.isEmpty) {
      return [
        _SigningPayload(inputIndex: 0, sighashType: 1, signDataHex: fallback),
      ];
    }
    return [
      for (final value in values)
        if (value is Map)
          _SigningPayload(
            inputIndex: int.parse(value['inputIndex'].toString()),
            sighashType: int.parse(value['sighashType'].toString()),
            signDataHex: value['signDataHex'].toString(),
          ),
    ];
  }
}

class _SigningPayload {
  const _SigningPayload({
    required this.inputIndex,
    required this.sighashType,
    required this.signDataHex,
  });
  final int inputIndex;
  final int sighashType;
  final String signDataHex;
}

class _Secp256k1Preparation {
  const _Secp256k1Preparation({
    required this.database,
    required this.walletId,
    required this.publicKeyHex,
    required this.shares,
    required this.rawTx,
    required this.signingPayloads,
    required this.submittedAmount,
  });

  final Database database;
  final String walletId;
  final String publicKeyHex;
  final Map<int, Map<String, String>> shares;
  final Map<String, Object?> rawTx;
  final List<_SigningPayload> signingPayloads;
  final double submittedAmount;
}

class _Secp256k1PreparationResult {
  const _Secp256k1PreparationResult.success(this.preparation)
    : error = null,
      stackTrace = null;

  const _Secp256k1PreparationResult.failure(this.error, this.stackTrace)
    : preparation = null;

  final _Secp256k1Preparation? preparation;
  final Object? error;
  final StackTrace? stackTrace;
}

class _TransactionPreparationException implements Exception {
  const _TransactionPreparationException(this.cause, this.stackTrace);

  final Object cause;
  final StackTrace? stackTrace;
}

class _TransactionPreparationCancelled implements Exception {
  const _TransactionPreparationCancelled();
}

String _number(double value) => value
    .toStringAsFixed(8)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');

String suiGasBudgetToFeeText(Object? value) {
  final mist = BigInt.tryParse(value?.toString() ?? '');
  if (mist == null || mist <= BigInt.zero) {
    throw const FormatException('Invalid SUI gas budget');
  }
  final digits = mist.toString().padLeft(10, '0');
  final whole = digits.substring(0, digits.length - 9);
  final fraction = digits
      .substring(digits.length - 9)
      .replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty ? whole : '$whole.$fraction';
}

String _plainNumber(double value) => value
    .toStringAsFixed(8)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');

String _formatAddress(String address) {
  if (address.length <= 10) return address;
  return '${address.substring(0, 5)}...${address.substring(address.length - 5)}';
}

class _ConfirmSendTopBar extends StatelessWidget
    implements PreferredSizeWidget {
  const _ConfirmSendTopBar({required this.onBack});

  final VoidCallback onBack;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) => AppBar(
    automaticallyImplyLeading: false,
    toolbarHeight: 56,
    backgroundColor: assetColor(context, 0xFF0B0B0B),
    surfaceTintColor: Colors.transparent,
    leadingWidth: 60,
    leading: Padding(
      padding: const EdgeInsets.only(left: 12),
      child: WalletBackButton(
        onPressed: onBack,
        containerColor: Colors.transparent,
        iconColor: assetColor(context, 0xFFF5F5F5),
      ),
    ),
    actions: [
      Padding(
        padding: EdgeInsets.only(right: 12),
        child: Icon(
          Icons.shield_outlined,
          color: assetColor(context, 0xFFF5F5F5),
          size: 24,
        ),
      ),
    ],
    title: Text(
      walletText(context, zh: '确认发送', en: 'Confirm send', zhTw: '確認發送'),
      style: TextStyle(
        color: assetColor(context, 0xFFF5F5F5),
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: .1,
      ),
    ),
    centerTitle: true,
    elevation: 0,
    scrolledUnderElevation: 0,
  );
}

class _ConfirmCard extends StatelessWidget {
  const _ConfirmCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: assetColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(AppRadii.large),
      border: Border.all(color: assetColor(context, 0xFF292929)),
    ),
    child: child,
  );
}

class _ConfirmIntro extends StatelessWidget {
  const _ConfirmIntro({required this.asset, required this.preparing});

  final TransferFormAsset asset;
  final bool preparing;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: const Duration(milliseconds: 220),
    tween: Tween(begin: 0, end: 1),
    builder: (context, value, child) => Opacity(
      opacity: value,
      child: Transform.translate(
        offset: Offset(0, 8 * (1 - value)),
        child: child,
      ),
    ),
    child: Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: preparing
                ? assetColor(context, 0xFFA4A4A4)
                : assetColor(context, 0xFFF5F5F5),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            preparing
                ? walletText(context, zh: '正在校验', en: 'VERIFYING', zhTw: '正在驗證')
                : walletText(
                    context,
                    zh: '待签名',
                    en: 'READY TO SIGN',
                    zhTw: '待簽名',
                  ),
            style: TextStyle(
              color: assetColor(context, 0xFFA4A4A4),
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.1,
            ),
          ),
        ),
        Text(
          transferConfirmNetworkName(asset),
          style: TextStyle(
            color: assetColor(context, 0xFF626262),
            fontSize: 11,
            letterSpacing: 1,
          ),
        ),
      ],
    ),
  );
}

class _ConfirmDetailRow extends StatelessWidget {
  const _ConfirmDetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.subValue,
    this.onCopy,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? subValue;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Icon(icon, color: assetColor(context, 0xFFA4A4A4), size: 17),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: assetColor(context, 0xFFA4A4A4),
              fontSize: 12,
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              value,
              style: TextStyle(
                color: subValue == null
                    ? assetColor(context, 0xFFF5F5F5)
                    : assetColor(context, 0xFFA4A4A4),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (subValue != null)
              Text(
                subValue!,
                style: TextStyle(
                  color: assetColor(context, 0xFF626262),
                  fontSize: 10,
                ),
              ),
          ],
        ),
        if (onCopy != null) ...[
          const SizedBox(width: 6),
          _CopyAddressButton(onPressed: onCopy!),
        ],
      ],
    ),
  );
}

class _CopyAddressButton extends StatelessWidget {
  const _CopyAddressButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    constraints: const BoxConstraints.tightFor(width: 48, height: 48),
    padding: EdgeInsets.zero,
    icon: Icon(
      Icons.content_copy,
      color: assetColor(context, 0xFFA4A4A4),
      size: 18,
    ),
  );
}
