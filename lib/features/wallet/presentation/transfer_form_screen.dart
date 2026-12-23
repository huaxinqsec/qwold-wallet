import 'dart:async';
import 'dart:math' as math;

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/core/sdk_bridge/blockchain_sdk_bridge.dart';
import 'package:qwold/core/security/app_lock_controller.dart';
import 'package:qwold/features/address_book/data/address_book_network.dart';
import 'package:qwold/features/address_book/presentation/address_book_picker.dart';
import 'package:qwold/features/wallet/domain/asset_display.dart';
import 'package:qwold/features/wallet/presentation/address_risk_dialog.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/features/wallet/presentation/qr_code_scanner_screen.dart';
import 'package:qwold/features/wallet/presentation/solana_transfer_error.dart';
import 'package:qwold/features/wallet/presentation/transfer_confirm_screen.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/formatters/crypto_value_formatter.dart';
import 'package:qwold/shared/widgets/native_token_icon_asset.dart';
import 'package:qwold/shared/widgets/numeric_keyboard_prewarm.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:qwold/shared/widgets/wallet_top_tip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String sdkChainCode(String code, String symbol) {
  final value = (code.trim().isEmpty ? symbol : code).trim().toUpperCase();
  if (value.startsWith('EVM:') ||
      RegExp(r'^\d+$').hasMatch(value) ||
      _evmAliasChainIds.containsKey(value)) {
    return 'EVM';
  }
  return switch (value) {
    'ETH' || 'ETHEREUM' => 'EVM',
    'BNB' || 'BNBCHAIN' || 'BINANCE' || 'BINANCESMARTCHAIN' => 'BSC',
    'POL' || 'POLYGON' => 'EVM',
    'TRX' || 'TRON' => 'tron',
    'BTC' || 'BITCOIN' => 'bitcoin',
    'FB' || 'FRACTALBITCOIN' => 'fractalBitcoin',
    'SOL' => 'SOLANA',
    'ADA' => 'CARDANO',
    'APT' => 'APTOS',
    'STX' => 'STACKS',
    _ => value,
  };
}

const _evmAliasChainIds = <String, String>{
  'ARB_ETH': '42161',
  'OP_ETH': '10',
  'BASE_ETH': '8453',
  'ZK_ETH': '324',
  'LINEA_ETH': '59144',
  'SCROLL_ETH': '534352',
  'BLAST_ETH': '81457',
  'MANTLE_MNT': '5000',
  'OPBNB_BNB': '204',
  'POLYGON_ZKEVM_ETH': '1101',
  'METIS_METIS': '1088',
  'MODE_ETH': '34443',
  'ZORA_ETH': '7777777',
  'MANTA_ETH': '169',
};

String sdkChainId(
  String code,
  String symbol,
  String? chainId, {
  String? network,
}) {
  final explicit = chainId?.trim() ?? '';
  final normalizedCode = code.trim().toUpperCase();
  final normalizedSymbol = symbol.trim().toUpperCase();
  final isEthereumL1Alias =
      normalizedCode == 'ETH' ||
      normalizedCode == 'ETHEREUM' ||
      normalizedCode == 'EVM:1' ||
      (normalizedSymbol == 'ETH' && explicit == '1');
  if (isEthereumL1Alias && network?.trim().toLowerCase() == 'testnet') {
    return '11155111';
  }
  if (explicit.isNotEmpty) {
    if (RegExp(r'^\d+$').hasMatch(explicit)) return explicit;
    if (explicit.toUpperCase().startsWith('EVM:')) {
      return explicit.substring(4);
    }
  }
  final value = (code.trim().isEmpty ? symbol : code).trim().toUpperCase();
  if (value.startsWith('EVM:')) return value.substring(4);
  if (RegExp(r'^\d+$').hasMatch(value)) return value;
  if (value == 'ETH' || value == 'ETHEREUM') return '1';
  return _evmAliasChainIds[value] ?? '';
}

bool usesSecp256k1CardSigning(String code, String symbol) => !const {
  'SOLANA',
  'APTOS',
  'NEAR',
  'SUI',
  'TON',
  'STELLAR',
  'CARDANO',
}.contains(sdkChainCode(code, symbol).toUpperCase());

String normalizeCardBroadcastHex(String chainCode, String value) {
  final usesEvmOfflineAdapter = const {
    'BSC',
    'EVM',
    'ETHEREUM',
    'FLOW',
  }.contains(chainCode.trim().toUpperCase());
  if (!usesEvmOfflineAdapter ||
      value.startsWith('0x') ||
      value.startsWith('0X')) {
    return value;
  }
  return '0x$value';
}

bool usesServerBuiltSigningPayload(String chainCode) =>
    chainCode.trim().toUpperCase() == 'SUI';

double prewarmTransferAmount(double balance, int decimals) {
  final candidate = decimals == 0
      ? (balance >= 1 ? 1.0 : 0.0)
      : math.min(0.1, balance * 0.5);
  if (!candidate.isFinite || candidate <= 0) return 0;
  return (candidate * 100000000).truncateToDouble() / 100000000;
}

// This VM status specifically identifies the gas payer's native-coin balance.
// Generic "insufficient balance" can refer to the token amount and must not be
// presented as a native fee shortage.
bool isInsufficientNativeFeeError(Object error) => RegExp(
  r'\bINSUFFICIENT_BALANCE_FOR_TRANSACTION_FEE\b',
  caseSensitive: false,
).hasMatch(error.toString());

bool isBalanceRelatedFeeError(Object error) {
  final message = error.toString().toLowerCase();
  return message.contains('insufficient') ||
      message.contains('below_min_transaction_gas_units') ||
      message.contains('below minimum');
}

bool exceedsSpendableBalance({
  required double amount,
  required double balance,
}) => amount > balance;

bool shouldUseMaximumNativeTransfer({
  required double amount,
  required double balance,
  required double networkFee,
  required double reserveAmount,
  required bool isToken,
}) =>
    !isToken &&
    amount <= balance &&
    amount + networkFee + reserveAmount > balance;

class TransferFormAsset {
  const TransferFormAsset({
    required this.symbol,
    this.chainCode = '',
    this.network = 'mainnet',
    required this.networkName,
    required this.networkSymbol,
    required this.senderAddress,
    required this.balance,
    required this.decimals,
    this.minimumAmount,
    this.maximumReserveAmount = 0,
    this.primaryAsset,
    this.primaryUrl,
    this.secondaryAsset,
    this.secondaryUrl,
    this.isToken = false,
    this.contractAddress,
    this.chainId,
    this.rpcUrl,
    this.estimatedNetworkFee = 0,
    this.usd = 0,
  });

  String get displaySymbol => walletAssetDisplaySymbol(
    chainCode: chainCode,
    symbol: symbol,
    isToken: isToken,
  );

  String get displayFeeSymbol => walletAssetDisplaySymbol(
    chainCode: chainCode,
    symbol: networkSymbol,
    isToken: false,
  );

  // Resolve artwork by native coin identity, independently of network labels
  // and catalog URLs. Contract tokens keep their own supplied artwork.
  String? get _bundledNativeIcon =>
      isToken ? null : nativeTokenIconAsset(symbol);

  String? get displayPrimaryAsset => _bundledNativeIcon ?? primaryAsset;
  String? get displayPrimaryUrl =>
      _bundledNativeIcon == null ? primaryUrl : null;

  final String symbol;
  final String chainCode;
  final String network;
  final String networkName;
  final String networkSymbol;
  final String senderAddress;
  final double balance;
  final int decimals;
  final double? minimumAmount;
  final double maximumReserveAmount;
  final String? primaryAsset;
  final String? primaryUrl;
  final String? secondaryAsset;
  final String? secondaryUrl;
  final bool isToken;
  final String? contractAddress;
  final String? chainId;
  final String? rpcUrl;
  final double estimatedNetworkFee;
  final double usd;
}

class TransferFormScreen extends StatelessWidget {
  const TransferFormScreen({required this.asset, super.key});
  final TransferFormAsset asset;
  @override
  Widget build(BuildContext context) =>
      AssetFlowTheme(child: _TransferFormScreenContent(asset: asset));
}

class _TransferFormScreenContent extends ConsumerStatefulWidget {
  const _TransferFormScreenContent({required this.asset});

  final TransferFormAsset asset;

  @override
  ConsumerState<_TransferFormScreenContent> createState() =>
      _TransferFormScreenState();
}

class _TransferFormScreenState extends ConsumerState<_TransferFormScreenContent>
    with SingleTickerProviderStateMixin {
  static const _borderColor = Color(0xFF292929);

  final _recipientController = TextEditingController();
  final _amountController = TextEditingController();
  final _recipientFocusNode = FocusNode(debugLabel: 'transfer-recipient');
  final _amountFocusNode = FocusNode(debugLabel: 'transfer-amount');
  String _recipientError = '';
  String _amountError = '';
  bool _isMaximum = false;
  double _estimatedNetworkFee = 0;
  late double _maximumReserveAmount;
  bool _isNetworkFeeLoading = false;
  String _networkFeeError = '';
  int _feeGeneration = 0;
  int _addressGeneration = 0;
  Timer? _addressValidationTimer;
  bool _isSubmitting = false;
  bool _addressBookOpen = false;
  late final AnimationController _pageAnimationController;

  @override
  void initState() {
    super.initState();
    _pageAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..forward();
    _amountFocusNode.addListener(_onAmountFocusChanged);
    _recipientFocusNode.addListener(_onAmountFocusChanged);
    _estimatedNetworkFee = widget.asset.estimatedNetworkFee;
    _maximumReserveAmount = widget.asset.maximumReserveAmount;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_prepareTransferInput());
    });
  }

  Future<void> _prepareTransferInput() async {
    try {
      await prewarmNumericKeyboard();
    } catch (error, stackTrace) {
      AppLogger.error(
        'Transfer numeric input preparation failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (mounted) await _prewarmNetworkFee();
  }

  Future<void> _prewarmNetworkFee() async {
    final balance = widget.asset.balance;
    final amount = prewarmTransferAmount(balance, widget.asset.decimals);
    if (amount <= 0 || widget.asset.senderAddress.trim().isEmpty) return;
    final generation = ++_feeGeneration;
    setState(() {
      _isNetworkFeeLoading = true;
      _networkFeeError = '';
    });
    try {
      final chainCode = sdkChainCode(
        widget.asset.chainCode,
        widget.asset.symbol,
      );
      final request = <String, Object?>{
        'code': chainCode,
        'senderAddr': widget.asset.senderAddress,
        'receiverAddr': widget.asset.senderAddress,
        'network': widget.asset.network,
        'amount': amount,
        'rpcUrl': widget.asset.rpcUrl,
        'chainId': sdkChainId(
          widget.asset.chainCode,
          widget.asset.symbol,
          widget.asset.chainId,
          network: widget.asset.network,
        ),
        if (widget.asset.isToken)
          'contractAddress': widget.asset.contractAddress ?? '',
        if (!widget.asset.isToken) 'feePerB': 0.0,
      };
      final response = await ref
          .read(walletServerBuildClientProvider)
          .estimateFee(request);
      final fee = _transactionFee(response);
      final reserve = double.tryParse(
        response['maxReserveAmount']?.toString() ?? '',
      );
      if (!mounted || generation != _feeGeneration) return;
      setState(() {
        _estimatedNetworkFee = fee;
        if (reserve != null && reserve.isFinite && reserve >= 0) {
          _maximumReserveAmount = reserve;
        }
        if (_amountController.text.isNotEmpty) {
          _amountError = _validateAmount(context, _amountController.text);
        }
      });
    } catch (error, stack) {
      AppLogger.error(
        'Transfer fee prewarm failed',
        error: error,
        stackTrace: stack,
        context: {
          'chainCode': widget.asset.chainCode,
          'symbol': widget.asset.symbol,
          'isToken': widget.asset.isToken,
          if (error is BlockchainSdkException) 'sdkErrorCode': error.code,
          if (error is BlockchainSdkException) 'sdkErrorMessage': error.message,
        },
      );
      if (!mounted || generation != _feeGeneration) return;
      if (isBalanceRelatedFeeError(error)) {
        setState(() => _networkFeeError = error.toString());
      }
    } finally {
      if (mounted && generation == _feeGeneration) {
        setState(() => _isNetworkFeeLoading = false);
      }
    }
  }

  double _transactionFee(Map<String, Object?> response) {
    Object? value = response['transactionFee'] ?? response['fee'];
    final data = response['data'];
    if (value == null && data is Map) {
      value = data['transactionFee'] ?? data['fee'];
    } else if (value == null && data is num) {
      value = data;
    }
    final fee = value is num ? value.toDouble() : double.tryParse('$value');
    if (fee == null || !fee.isFinite) {
      throw const FormatException('Invalid transaction fee response');
    }
    return fee;
  }

  @override
  void dispose() {
    _addressValidationTimer?.cancel();
    _recipientFocusNode.removeListener(_onAmountFocusChanged);
    _recipientFocusNode.dispose();
    _recipientController.dispose();
    _amountController.dispose();
    _amountFocusNode.removeListener(_onAmountFocusChanged);
    _amountFocusNode.dispose();
    _pageAnimationController.dispose();
    super.dispose();
  }

  double? get _amount => double.tryParse(_amountController.text);

  bool get _canContinue {
    final amount = _amount;
    return !_isNetworkFeeLoading &&
        _recipientController.text.trim().isNotEmpty &&
        amount != null &&
        amount > 0 &&
        _recipientError.isEmpty &&
        _amountError.isEmpty &&
        !isInsufficientNativeFeeError(_networkFeeError);
  }

  void _onRecipientChanged(String value) {
    final recipient = value.trim();
    final generation = ++_addressGeneration;
    _addressValidationTimer?.cancel();
    setState(() {
      _recipientError =
          recipient.isNotEmpty && recipient == widget.asset.senderAddress.trim()
          ? walletText(
              context,
              zh: '您正在向自己的地址发送代币',
              en: 'You are sending tokens to your own address',
              zhTw: '您正在向自己的地址發送代幣',
            )
          : '';
    });
    if (recipient.isEmpty || recipient == widget.asset.senderAddress.trim()) {
      return;
    }
    _addressValidationTimer = Timer(
      const Duration(milliseconds: 450),
      () async {
        if (!mounted ||
            generation != _addressGeneration ||
            recipient != _recipientController.text.trim()) {
          return;
        }
        try {
          final response = await ref.read(blockchainSdkApiProvider).call(
            'verifyCommonAddress',
            {
              'network': widget.asset.network,
              'code': sdkChainCode(widget.asset.chainCode, widget.asset.symbol),
              'address': recipient,
            },
          );
          final valid = response['data'] == true || response['valid'] == true;
          if (!mounted || generation != _addressGeneration) return;
          setState(
            () => _recipientError = valid
                ? ''
                : walletText(
                    context,
                    zh: '请输入有效的${widget.asset.networkName}地址',
                    en: 'Enter a valid ${widget.asset.networkName} address',
                    zhTw: '請輸入有效的${widget.asset.networkName}地址',
                  ),
          );
        } catch (_) {
          if (mounted && generation == _addressGeneration) {
            setState(
              () => _recipientError = walletText(
                context,
                zh: '请输入有效的${widget.asset.networkName}地址',
                en: 'Enter a valid ${widget.asset.networkName} address',
                zhTw: '請輸入有效的${widget.asset.networkName}地址',
              ),
            );
          }
        }
      },
    );
  }

  void _onAmountChanged(String value) {
    setState(() {
      _isMaximum = false;
      _amountError = _validateAmount(context, value);
    });
  }

  void _onAmountFocusChanged() {
    if (mounted) setState(() {});
  }

  String _validateAmount(BuildContext context, String value) {
    if (value.isEmpty) return '';
    final amount = double.tryParse(value);
    if (amount == null || !amount.isFinite || amount < 0) {
      return walletText(
        context,
        zh: '无效的转账额',
        en: 'Invalid transfer amount',
        zhTw: '無效的轉帳額',
      );
    }
    if (exceedsSpendableBalance(
      amount: amount,
      balance: widget.asset.balance,
    )) {
      return walletText(
        context,
        zh: '超过最大转账额',
        en: 'Amount exceeds available balance',
        zhTw: '超過最大轉帳額',
      );
    }
    if (_decimalPlaces(value) > widget.asset.decimals) {
      return walletText(
        context,
        zh: '金额最多支持 ${widget.asset.decimals} 位小数',
        en: 'Amount supports up to ${widget.asset.decimals} decimal places',
        zhTw: '金額最多支援 ${widget.asset.decimals} 位小數',
      );
    }
    final minimum =
        widget.asset.minimumAmount ??
        (widget.asset.isToken
            ? math.pow(10, -widget.asset.decimals).toDouble()
            : 0.00001);
    if (amount < minimum) {
      return '\u6700\u4f4e\u8981\u6c42\u4e3a ${_plainNumber(minimum)}';
    }
    return '';
  }

  int _decimalPlaces(String value) {
    final decimalIndex = value.indexOf('.');
    if (decimalIndex < 0) return 0;
    return value
        .substring(decimalIndex + 1)
        .replaceFirst(RegExp(r'0+$'), '')
        .length;
  }

  Future<void> _pasteRecipient() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final value = data?.text?.trim();
    if (value == null || value.isEmpty) return;
    _recipientController.text = value;
    _recipientController.selection = TextSelection.collapsed(
      offset: value.length,
    );
    _onRecipientChanged(value);
  }

  Future<void> _pickRecipient() async {
    if (_addressBookOpen || _isSubmitting) return;
    _addressBookOpen = true;
    final asset = widget.asset;
    FocusScope.of(context).unfocus();
    final code = widget.asset.chainCode.trim().isEmpty
        ? widget.asset.networkSymbol
        : widget.asset.chainCode;
    final sdkCode = sdkChainCode(code, widget.asset.networkSymbol);
    final identity = addressBookNetworkIdentity(
      sdkCode == 'EVM' ? 'EVM' : code,
      chainId: sdkChainId(
        code,
        widget.asset.networkSymbol,
        widget.asset.chainId,
      ),
    );
    try {
      final entry = await showAddressBookPicker(
        context,
        networkIdentity: identity,
        networkName: _displayNetworkName(widget.asset.networkName),
      );
      if (!mounted || entry == null) return;
      final lock = ref.read(appLockProvider);
      if (!lock.ready ||
          (lock.enabled && !lock.unlocked) ||
          widget.asset.network != asset.network ||
          widget.asset.chainCode != asset.chainCode ||
          widget.asset.chainId != asset.chainId) {
        return;
      }
      _recipientController.value = TextEditingValue(
        text: entry.address,
        selection: TextSelection.collapsed(offset: entry.address.length),
      );
      _onRecipientChanged(entry.address);
    } finally {
      _addressBookOpen = false;
    }
  }

  Future<void> _scanRecipient() async {
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) =>
            QrCodeScannerScreen(networkName: widget.asset.networkName),
      ),
    );
    if (!mounted || value == null || value.isEmpty) return;
    _recipientController.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _onRecipientChanged(value);
  }

  void _useMaximum() {
    final value = maximumTransferAmountText(widget.asset.balance);
    _amountController.text = value;
    _amountController.selection = TextSelection.collapsed(offset: value.length);
    setState(() {
      _isMaximum = true;
      _amountError = _validateAmount(context, value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final content = SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _assetCard(),
          const SizedBox(height: 16),
          _LabeledSection(
            label: walletText(
              context,
              zh: '接收地址',
              en: 'Recipient address',
              zhTw: '接收地址',
            ),
            error: _recipientError,
            child: _recipientCard(),
          ),
          const SizedBox(height: 16),
          _LabeledSection(
            label: walletText(context, zh: '转账额', en: 'Amount', zhTw: '轉帳額'),
            error: _amountError,
            child: _amountCard(),
          ),
          const SizedBox(height: 16),
          _networkFeeCard(),
          const SizedBox(height: 12),
          _safetyNotice(),
        ],
      ),
    );
    return Theme(
      data: assetLight(context)
          ? Theme.of(context)
          : Theme.of(context).copyWith(
              brightness: Brightness.dark,
              colorScheme: ColorScheme.dark(
                primary: assetColor(context, 0xFFF5F5F5),
                onPrimary: assetColor(context, 0xFF0B0B0B),
                surface: assetColor(context, 0xFF181818),
                onSurface: assetColor(context, 0xFFF5F5F5),
              ),
              textSelectionTheme: TextSelectionThemeData(
                cursorColor: assetColor(context, 0xFFF5F5F5),
                selectionColor: assetColor(context, 0xFF464646),
                selectionHandleColor: assetColor(context, 0xFFA4A4A4),
              ),
            ),
      child: Scaffold(
        backgroundColor: assetColor(context, 0xFF0B0B0B),
        appBar: _TransferTopBar(
          title: walletText(
            context,
            zh: '发送 ${widget.asset.displaySymbol}',
            en: 'Send ${widget.asset.displaySymbol}',
            zhTw: '發送 ${widget.asset.displaySymbol}',
          ),
          onBack: () => Navigator.of(context).pop(),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  children: [
                    Expanded(
                      child: reduceMotion
                          ? content
                          : FadeTransition(
                              opacity: _pageAnimationController,
                              child: SlideTransition(
                                position:
                                    Tween<Offset>(
                                      begin: const Offset(0, .012),
                                      end: Offset.zero,
                                    ).animate(
                                      CurvedAnimation(
                                        parent: _pageAnimationController,
                                        curve: Curves.easeOutCubic,
                                      ),
                                    ),
                                child: content,
                              ),
                            ),
                    ),
                    _continueAction(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _continueAction() => Container(
    padding: const EdgeInsets.only(top: 8, bottom: 8),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: assetColor(context, 0xFF222222))),
    ),
    child: SizedBox(
      width: double.infinity,
      child: FilledButton(
        key: const Key('transfer-continue-button'),
        onPressed: _canContinue && !_isSubmitting ? _continue : null,
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          backgroundColor: assetColor(context, 0xFF1A1A1A),
          foregroundColor: assetLight(context)
              ? Colors.white
              : assetColor(context, 0xFFF5F5F5),
          disabledBackgroundColor: assetColor(context, 0xFF111111),
          disabledForegroundColor: assetColor(context, 0xFF626262),
          side: BorderSide(color: assetColor(context, 0xFF222222)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: _isSubmitting
            ? SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: assetColor(context, 0xFFA4A4A4),
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      walletText(context, zh: '继续', en: 'Continue', zhTw: '繼續'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Icon(Icons.arrow_forward_rounded, size: 18),
                ],
              ),
      ),
    ),
  );

  Future<void> _continue() async {
    if (_isSubmitting) return;
    FocusScope.of(context).unfocus();
    setState(() => _isSubmitting = true);
    try {
      final recipient = _recipientController.text.trim();
      final amountInput = _amountController.text;
      final maximumInput = _isMaximum;
      final enteredAmount = _amount!;
      bool inputUnchanged() =>
          recipient == _recipientController.text.trim() &&
          amountInput == _amountController.text &&
          maximumInput == _isMaximum;
      if (widget.asset.network.toLowerCase() == 'mainnet') {
        Map<String, Object?> screening;
        try {
          screening = await ref
              .read(addressRiskClientProvider)
              .check(
                network: widget.asset.network,
                code: sdkChainCode(widget.asset.chainCode, widget.asset.symbol),
                chainId: sdkChainId(
                  widget.asset.chainCode,
                  widget.asset.symbol,
                  widget.asset.chainId,
                  network: widget.asset.network,
                ),
                address: recipient,
              );
        } catch (_) {
          // Screening is advisory, including failures in a replaced client.
          screening = const {'status': 'unavailable'};
        }
        if (!mounted || !inputUnchanged()) return;
        final risks = screening['risks'];
        if (screening['status'] == 'checked' &&
            risks is List &&
            risks.isNotEmpty) {
          final proceed = await confirmAddressRisk(
            context,
            address: recipient,
            risks: risks.whereType<String>().toList(),
          );
          if (!mounted || !proceed || !inputUnchanged()) return;
        }
      }
      final useMaximum =
          _isMaximum ||
          shouldUseMaximumNativeTransfer(
            amount: enteredAmount,
            balance: widget.asset.balance,
            networkFee: _estimatedNetworkFee,
            reserveAmount: _maximumReserveAmount,
            isToken: widget.asset.isToken,
          );
      final amount = useMaximum ? widget.asset.balance : enteredAmount;
      if (!widget.asset.isToken &&
          sdkChainCode(widget.asset.chainCode, widget.asset.symbol) ==
              'SOLANA') {
        final response = await ref
            .read(walletServerBuildClientProvider)
            .estimateFee({
              'code': 'SOLANA',
              'network': widget.asset.network,
              'senderAddr': widget.asset.senderAddress,
              'receiverAddr': recipient,
              'amount': amount,
              'isMax': useMaximum,
            });
        if (!mounted) return;
        _estimatedNetworkFee = _transactionFee(response);
      }
      if (!mounted || !inputUnchanged()) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => TransferConfirmScreen(
            asset: widget.asset,
            recipient: recipient,
            amount: amount,
            networkFee: _estimatedNetworkFee,
            isMaximum: useMaximum,
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        WalletTopTip.showError(
          context,
          solanaTransferErrorMessage(context, error) ?? '$error',
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Widget _assetCard() => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: assetColor(context, 0xFF111111),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: assetColor(context, 0xFF222222)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.memory_outlined,
              size: 16,
              color: assetColor(context, 0xFFA4A4A4),
            ),
            const SizedBox(width: 8),
            Text(
              walletText(
                context,
                zh: '转账资产',
                en: 'TRANSFER ASSET',
                zhTw: '轉帳資產',
              ),
              style: TextStyle(
                color: assetColor(context, 0xFFA4A4A4),
                fontSize: 11,
                letterSpacing: 1.3,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            WalletTokenIcon(
              primaryAsset: widget.asset.displayPrimaryAsset,
              primaryUrl: widget.asset.displayPrimaryUrl,
              secondaryAsset: widget.asset.isToken
                  ? widget.asset.secondaryAsset
                  : null,
              secondaryUrl: widget.asset.isToken
                  ? widget.asset.secondaryUrl
                  : null,
              primarySymbol: widget.asset.displaySymbol,
              secondarySymbol: widget.asset.isToken
                  ? widget.asset.networkSymbol
                  : null,
              size: 40,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.asset.displaySymbol,
                    style: TextStyle(
                      color: assetColor(context, 0xFFF5F5F5),
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _displayNetworkName(widget.asset.networkName),
                    style: TextStyle(
                      color: assetColor(context, 0xFFA4A4A4),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    ),
  );

  // Keep both fields' menus in Flutter's shared overlay lifecycle. The iOS
  // system menu can still be visible when another field opens its menu,
  // triggering SystemContextMenuController's single-visible-menu assertion.
  static Widget _buildInputContextMenu(
    BuildContext context,
    EditableTextState editableTextState,
  ) => AdaptiveTextSelectionToolbar.editableText(
    editableTextState: editableTextState,
  );

  Widget _recipientCard() => _OutlinedCard(
    borderColor: _recipientError.isNotEmpty
        ? assetColor(context, 0xFFFF5C65)
        : _recipientFocusNode.hasFocus
        ? assetColor(context, 0xFFF5F5F5)
        : assetColor(context, 0xFF292929),
    backgroundColor: _recipientError.isNotEmpty
        ? assetColor(context, 0xFF241417)
        : assetColor(context, 0xFF181818),
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            keyboardAppearance: assetLight(context)
                ? Brightness.light
                : Brightness.dark,
            key: const Key('transfer-recipient-field'),
            controller: _recipientController,
            focusNode: _recipientFocusNode,
            contextMenuBuilder: _buildInputContextMenu,
            onChanged: _onRecipientChanged,
            maxLines: 3,
            minLines: 1,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _amountFocusNode.requestFocus(),
            style: TextStyle(
              color: assetColor(context, 0xFFF5F5F5),
              fontSize: 15,
              height: 1.5,
            ),
            decoration: InputDecoration(
              hintText: walletText(
                context,
                zh: '输入或粘贴接收地址',
                en: 'Enter or paste recipient address',
                zhTw: '輸入或貼上接收地址',
              ),
              hintStyle: TextStyle(
                color: assetColor(context, 0xFF626262),
                fontSize: 14,
              ),
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ),
        Divider(height: 1, color: assetColor(context, 0xFF292929)),
        Padding(
          padding: const EdgeInsets.only(left: 12, right: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  walletText(
                    context,
                    zh: '仅限 ${_displayNetworkName(widget.asset.networkName)} 网络',
                    en: '${_displayNetworkName(widget.asset.networkName)} network only',
                    zhTw:
                        '僅限 ${_displayNetworkName(widget.asset.networkName)} 網路',
                  ),
                  style: TextStyle(
                    color: assetColor(context, 0xFFA4A4A4),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
              _IconButton(
                icon: Icons.contact_page_outlined,
                color: assetColor(context, 0xFFF5F5F5),
                tooltip: walletText(
                  context,
                  zh: '从地址簿选择',
                  en: 'Choose from address book',
                  zhTw: '從地址簿選擇',
                ),
                onPressed: _pickRecipient,
              ),
              _IconButton(
                icon: Icons.content_paste_outlined,
                color: assetColor(context, 0xFFF5F5F5),
                tooltip: walletText(
                  context,
                  zh: '粘贴地址',
                  en: 'Paste address',
                  zhTw: '貼上地址',
                ),
                onPressed: _pasteRecipient,
              ),
              _IconButton(
                icon: Icons.qr_code_scanner_outlined,
                color: assetColor(context, 0xFFF5F5F5),
                tooltip: walletText(
                  context,
                  zh: '扫描二维码',
                  en: 'Scan QR code',
                  zhTw: '掃描 QR 碼',
                ),
                onPressed: _scanRecipient,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _amountCard() => _OutlinedCard(
    borderColor: _amountError.isNotEmpty || _amountFocusNode.hasFocus
        ? assetColor(context, 0xFFF5F5F5)
        : assetColor(context, 0xFF292929),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.asset.displaySymbol,
            style: TextStyle(
              color: assetColor(context, 0xFFA4A4A4),
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            keyboardAppearance: assetLight(context)
                ? Brightness.light
                : Brightness.dark,
            key: const Key('transfer-amount-field'),
            controller: _amountController,
            focusNode: _amountFocusNode,
            contextMenuBuilder: _buildInputContextMenu,
            onChanged: _onAmountChanged,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            style: TextStyle(
              color: assetColor(context, 0xFFF5F5F5),
              fontSize: _amountFontSize,
              fontFeatures: const [FontFeature.tabularFigures()],
              height: 1.2,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              hintText: '0.00',
              hintStyle: TextStyle(
                color: assetColor(context, 0xFF626262),
                fontSize: 36,
              ),
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: assetColor(context, 0xFF292929)),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  walletText(
                    context,
                    zh: '可用： ${_plainNumber(widget.asset.balance)} ${widget.asset.displaySymbol}',
                    en: 'Available: ${_plainNumber(widget.asset.balance)} ${widget.asset.displaySymbol}',
                    zhTw:
                        '可用： ${_plainNumber(widget.asset.balance)} ${widget.asset.displaySymbol}',
                  ),
                  style: TextStyle(
                    color: assetColor(context, 0xFFA4A4A4),
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _useMaximum,
                style: FilledButton.styleFrom(
                  backgroundColor: _isMaximum
                      ? assetColor(context, 0xFF292929)
                      : assetColor(context, 0xFF1A1A1A),
                  foregroundColor: assetLight(context)
                      ? (_isMaximum ? Colors.black : Colors.white)
                      : assetColor(context, 0xFFF5F5F5),
                  minimumSize: const Size(56, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(
                  walletText(context, zh: '最大', en: 'Max', zhTw: '最大'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  double get _amountFontSize {
    final length = _amountController.text.length;
    if (length <= 8) return 36;
    if (length <= 12) return 32;
    if (length <= 16) return 28;
    if (length <= 20) return 24;
    return 22;
  }

  Widget _networkFeeCard() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.receipt_long_outlined,
              size: 18,
              color: assetColor(context, 0xFFA4A4A4),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              walletText(
                context,
                zh: '网络费用（预估）',
                en: 'Network fee (estimated)',
                zhTw: '網路費用（預估）',
              ),
              style: TextStyle(
                color: assetColor(context, 0xFFA4A4A4),
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: _isNetworkFeeLoading
                ? Text(
                    walletText(
                      context,
                      zh: '预估中…',
                      en: 'Estimating…',
                      zhTw: '預估中…',
                    ),
                    style: TextStyle(
                      color: assetColor(context, 0xFFA4A4A4),
                      fontSize: 13,
                    ),
                  )
                : Text(
                    _networkFeeError.isNotEmpty
                        ? '— ${widget.asset.displayFeeSymbol}'
                        : '≈${formatNetworkFee(_estimatedNetworkFee)} ${widget.asset.displayFeeSymbol}',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: assetColor(context, 0xFFF5F5F5),
                      fontSize: 14,
                      height: 1.5,
                    ),
                  ),
          ),
        ],
      ),
      if (_networkFeeError.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _FormMessage(
            text: walletText(
              context,
              zh: isInsufficientNativeFeeError(_networkFeeError)
                  ? '${widget.asset.displayFeeSymbol} 余额不足，无法支付网络手续费。请补充 ${widget.asset.displayFeeSymbol} 后重试。'
                  : '网络费预估失败',
              en: isInsufficientNativeFeeError(_networkFeeError)
                  ? 'Insufficient ${widget.asset.displayFeeSymbol} for the network fee. Add ${widget.asset.displayFeeSymbol} and try again.'
                  : 'Unable to estimate network fee',
              zhTw: isInsufficientNativeFeeError(_networkFeeError)
                  ? '${widget.asset.displayFeeSymbol} 餘額不足，無法支付網路手續費。請補充 ${widget.asset.displayFeeSymbol} 後重試。'
                  : '網路費預估失敗',
            ),
          ),
        ),
      if (_networkFeeError.isNotEmpty)
        TextButton(
          key: const Key('transfer-retry-fee-button'),
          onPressed: _isNetworkFeeLoading ? null : _prewarmNetworkFee,
          child: Text(
            walletText(context, zh: '重新预估', en: 'Retry estimate', zhTw: '重新預估'),
          ),
        ),
    ],
  );

  Widget _safetyNotice() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: EdgeInsets.only(top: 2),
        child: Icon(
          Icons.info_outline_rounded,
          color: assetColor(context, 0xFFA4A4A4),
          size: 18,
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          walletText(
            context,
            zh: '请确认接收地址正确，转账一旦发出将无法撤销。',
            en: 'Confirm the recipient address. A submitted transfer cannot be reversed.',
            zhTw: '請確認接收地址正確，轉帳一旦發出將無法撤銷。',
          ),
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 12,
            height: 1.6,
          ),
        ),
      ),
    ],
  );
}

class _TransferTopBar extends StatelessWidget implements PreferredSizeWidget {
  const _TransferTopBar({required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) => AppBar(
    toolbarHeight: 64,
    backgroundColor: assetColor(context, 0xFF0B0B0B),
    surfaceTintColor: Colors.transparent,
    systemOverlayStyle: assetLight(context)
        ? SystemUiOverlayStyle.dark
        : SystemUiOverlayStyle.light,
    scrolledUnderElevation: 0,
    elevation: 0,
    centerTitle: true,
    leadingWidth: 72,
    leading: Padding(
      padding: const EdgeInsets.only(left: 12),
      child: WalletBackButton(
        onPressed: onBack,
        iconColor: assetColor(context, 0xFFF5F5F5),
      ),
    ),
    title: Text(
      title,
      style: TextStyle(
        color: assetColor(context, 0xFFF5F5F5),
        fontSize: 18,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _LabeledSection extends StatelessWidget {
  const _LabeledSection({
    required this.label,
    required this.child,
    this.error = '',
  });

  final String label;
  final Widget child;
  final String error;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          color: assetColor(context, 0xFFA4A4A4),
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
      const SizedBox(height: 8),
      child,
      if (error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: _FormMessage(text: error),
        ),
    ],
  );
}

class _FormMessage extends StatelessWidget {
  const _FormMessage({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: assetColor(context, 0xFF241417),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 17,
            color: assetColor(context, 0xFFFF5C65),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: assetColor(context, 0xFFFF5C65),
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _OutlinedCard extends StatelessWidget {
  const _OutlinedCard({
    required this.child,
    this.borderColor = _TransferFormScreenState._borderColor,
    this.backgroundColor = const Color(0xFF181818),
  });

  final Widget child;
  final Color borderColor;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    decoration: BoxDecoration(
      color: assetColor(context, backgroundColor.toARGB32()),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: assetColor(context, borderColor.toARGB32())),
    ),
    child: child,
  );
}

class _IconButton extends StatelessWidget {
  const _IconButton({
    required this.icon,
    required this.color,
    required this.onPressed,
    required this.tooltip,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 48,
    height: 48,
    child: IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      padding: const EdgeInsets.all(13),
      icon: Icon(icon, color: color, size: 22),
    ),
  );
}

String _plainNumber(double value) {
  if (!value.isFinite) return '0';
  return value
      .toStringAsFixed(8)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

String formatNetworkFee(double value) {
  return compactCryptoValue(value);
}

/// Maximum transfer input must never round above the exact balance.
String maximumTransferAmountText(double value, {int decimals = 8}) {
  if (!value.isFinite || value <= 0 || decimals < 0) return '0';
  final scale = math.pow(10, decimals).toDouble();
  final truncated = (value * scale).floorToDouble() / scale;
  return truncated
      .toStringAsFixed(decimals)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

String _displayNetworkName(String networkName) {
  final name = networkName.trim();
  if (name.isEmpty) return name;
  final normalized = name.toUpperCase();
  const evmNetworkNames = <String, String>{
    'EVM:1': 'Ethereum',
    'EVM:11155111': 'Ethereum Sepolia',
    'EVM:56': 'BNB Chain',
    'EVM:97': 'BNB Smart Chain Testnet',
    'EVM:137': 'Polygon',
    'EVM:80002': 'Polygon Amoy',
    'EVM:42161': 'Arbitrum One',
    'EVM:421614': 'Arbitrum Sepolia',
    'EVM:10': 'Optimism',
    'EVM:11155420': 'Optimism Sepolia',
    'EVM:8453': 'Base',
    'EVM:84532': 'Base Sepolia',
    'EVM:43114': 'Avalanche',
    'EVM:43113': 'Avalanche Fuji',
    'EVM:59144': 'Linea',
    'EVM:59141': 'Linea Sepolia',
    'EVM:324': 'zkSync Era',
    'EVM:300': 'zkSync Sepolia',
    'EVM:534352': 'Scroll',
    'EVM:534351': 'Scroll Sepolia',
    'EVM:81457': 'Blast',
    'EVM:168587773': 'Blast Sepolia',
    'EVM:5000': 'Mantle',
    'EVM:5003': 'Mantle Sepolia',
    'EVM:1101': 'Polygon zkEVM',
    'EVM:2442': 'Polygon zkEVM Cardona',
  };
  final evmName = evmNetworkNames[normalized];
  if (evmName != null) return evmName;
  if (normalized.startsWith('EVM:')) return 'EVM Network';
  if (name != normalized) return name;
  const nativeNetworkNames = <String, String>{
    'BSC': 'BNB Chain',
    'BNB': 'BNB Chain',
    'SOLANA': 'Solana',
    'TRON': 'Tron',
    'ETHEREUM': 'Ethereum',
    'ETH': 'Ethereum',
    'SUI': 'Sui',
    'TON': 'TON',
    'CARDANO': 'Cardano',
    'APTOS': 'Aptos',
    'BITCOIN': 'Bitcoin',
    'BTC': 'Bitcoin',
    'DOGE': 'Dogecoin',
    'LTC': 'Litecoin',
    'NEAR': 'Near',
    'STACKS': 'Stacks',
    'XRP': 'Ripple',
  };
  final nativeName = nativeNetworkNames[name];
  if (nativeName != null) return nativeName;
  return '${name[0]}${name.substring(1).toLowerCase()}';
}
