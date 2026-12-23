import 'dart:async';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/logging/app_logger.dart';
import 'package:qwold/core/security/receive_address_protection.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// All receive surfaces (including direct detail navigation) fail closed before
/// building any address text, QR code, copy button or save action.
class ReceiveAddressGuard extends ConsumerStatefulWidget {
  const ReceiveAddressGuard({required this.builder, this.address, super.key});
  final Widget Function(BuildContext, Object payload) builder;
  final AddressRecord? address;
  @override
  ConsumerState<ReceiveAddressGuard> createState() =>
      _ReceiveAddressGuardState();
}

class _ReceiveAddressGuardState extends WalletBoundState<ReceiveAddressGuard>
    with WidgetsBindingObserver {
  late final ReceiveAddressProtection _protection;
  Object? _payload;
  bool _busy = false;
  bool _failed = false;
  String? _failureCode;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _protection = ref.read(receiveAddressProtectionProvider);
    _protection.addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_unlock());
    });
  }

  @override
  void didUpdateWidget(covariant ReceiveAddressGuard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.address, after = widget.address;
    if (before?.walletId != after?.walletId ||
        before?.network != after?.network ||
        before?.tokenCode != after?.tokenCode ||
        before?.address != after?.address ||
        before?.addressType != after?.addressType) {
      _request++;
      _payload = null;
      _busy = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_unlock());
      });
    }
  }

  void _changed() {
    if (mounted && !_protection.authorized && !_busy) {
      setState(() {
        _payload = null;
      });
    }
  }

  Future<void> _unlock() async {
    if (_busy) return;
    final reason = walletText(
      context,
      zh: '验证身份以查看收款地址',
      en: 'Authenticate to view receive addresses',
      zhTw: '驗證身分以查看收款地址',
    );
    final request = ++_request;
    setState(() {
      _busy = true;
      _failed = false;
      _failureCode = null;
      _payload = null;
    });
    var stage = 'authentication';
    try {
      final wallet = await walletSession.wallet;
      walletSession.check();
      if (wallet == null) throw StateError('Wallet unavailable');
      final network = ref.read(walletNetworkProvider);
      final candidate = widget.address;
      if (candidate != null &&
          (candidate.walletId != wallet.id || candidate.network != network)) {
        throw StateError('Wallet or network changed');
      }
      await _protection.authorize(wallet.id, network, reason);
      walletSession.check();
      stage = 'verification';
      final payload = await _protection.load(
        wallet.id,
        network,
        address: candidate,
      );
      if (candidate != null) _protection.verifyAddress(payload, candidate);
      walletSession.check();
      if (mounted && request == _request) {
        setState(() {
          _payload = payload;
        });
      }
    } catch (error) {
      final code = error is ReceiveAddressFailure ? error.code : stage;
      AppLogger.warning(
        'Receive address protection failed',
        context: {
          'stage': code,
          'errorType': error.runtimeType.toString(),
          if (error is ReceiveAddressFailure && error.causeType != null)
            'causeType': error.causeType,
          if (error is PlatformException) 'nativeCode': error.code,
        },
      );
      await _protection.endSession().catchError((Object _) {});
      if (mounted && request == _request) {
        setState(() {
          _failed = true;
          _failureCode = code;
        });
      }
    } finally {
      if (mounted && request == _request) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.detached) &&
        !_protection.authenticating) {
      _request++;
      setState(() {
        _payload = null;
        _busy = false;
      });
      unawaited(_protection.endSession().catchError((Object _) {}));
    }
  }

  @override
  void dispose() {
    _request++;
    WidgetsBinding.instance.removeObserver(this);
    _protection.removeListener(_changed);
    super.dispose();
  }

  String _failureMessage(BuildContext context) => switch (_failureCode) {
    'authentication' => walletText(
      context,
      zh: '身份验证未完成，或系统保护密钥暂时不可用。请重试。',
      en: 'Authentication did not complete or the protected key is unavailable. Please retry.',
      zhTw: '身分驗證未完成，或系統保護金鑰暫時無法使用。請重試。',
    ),
    'addressMismatch' || 'proofMismatch' || 'baselineInvalid' => walletText(
      context,
      zh: '收款地址与钱包校验记录不一致，已停止展示。请联系支持，无需删除钱包。',
      en: 'Receive addresses do not match the wallet verification record. Contact support; keep your wallet installed.',
      zhTw: '收款地址與錢包校驗記錄不一致，已停止顯示。請聯絡支援，無需刪除錢包。',
    ),
    'identityMissing' || 'publicKeysMissing' || 'identityStorage' => walletText(
      context,
      zh: '暂时无法读取此钱包的可信身份信息。请重试；无需删除钱包。',
      en: 'The trusted wallet identity could not be read. Retry; keep your wallet installed.',
      zhTw: '暫時無法讀取此錢包的可信身分資訊。請重試，無需刪除錢包。',
    ),
    'deviceKey' => walletText(
      context,
      zh: '无法使用收款保护密钥。请重新验证身份。',
      en: 'The receive protection key is unavailable. Authenticate again.',
      zhTw: '無法使用收款保護金鑰。請重新驗證身分。',
    ),
    'derivation' => walletText(
      context,
      zh: '首次核验收款地址未完成，请重试；无需删除钱包。',
      en: 'Initial receive address verification did not complete. Retry; keep your wallet installed.',
      zhTw: '首次核驗收款地址未完成，請重試，無需刪除錢包。',
    ),
    _ => walletText(
      context,
      zh: '收款地址校验未完成。请重试；若持续失败，请联系支持，无需删除钱包。',
      en: 'Receive address verification did not complete. Retry or contact support; keep your wallet installed.',
      zhTw: '收款地址校驗未完成。請重試；若持續失敗，請聯絡支援，無需刪除錢包。',
    ),
  };

  @override
  Widget build(BuildContext context) {
    // A wallet/network change invalidates a page even if it remains in the stack.
    ref.watch(walletSessionProvider);
    ref.watch(walletNetworkProvider);
    if (_payload != null && _protection.authorized && walletSession.isActive) {
      return widget.builder(context, _payload!);
    }
    return Scaffold(
      backgroundColor: assetColor(context, 0xFF0B0B0B),
      appBar: AppBar(
        backgroundColor: assetColor(context, 0xFF0B0B0B),
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: 64,
        leadingWidth: 60,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: WalletBackButton(
            onPressed: () => Navigator.of(context).pop(),
            containerColor: Colors.transparent,
            iconColor: assetColor(context, 0xFFA4A4A4),
          ),
        ),
        centerTitle: true,
        title: Text(
          walletText(
            context,
            zh: '收款地址保护',
            en: 'Receive address protection',
            zhTw: '收款地址保護',
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: assetColor(context, 0xFFF5F5F5),
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: const [SizedBox(width: 60)],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 40,
                color: assetColor(context, 0xFFA4A4A4),
              ),
              const SizedBox(height: 20),
              Text(
                _failed
                    ? _failureMessage(context)
                    : walletText(
                        context,
                        zh: '验证身份并校验地址后，即可安全查看收款地址。',
                        en: 'Authenticate and verify your receive addresses to continue.',
                        zhTw: '驗證身分並校驗地址後，即可查看收款地址。',
                      ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: assetColor(context, 0xFFA4A4A4),
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              if (_busy)
                CircularProgressIndicator(
                  color: assetColor(context, 0xFFF5F5F5),
                )
              else
                FilledButton(
                  onPressed: walletSession.isActive ? _unlock : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: assetColor(context, 0xFF1A1A1A),
                    foregroundColor: assetLight(context)
                        ? Colors.white
                        : assetColor(context, 0xFFF5F5F5),
                    side: BorderSide(color: assetColor(context, 0xFF292929)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    minimumSize: const Size(0, 48),
                  ),
                  child: Text(
                    walletText(
                      context,
                      zh: '验证身份',
                      en: 'Authenticate',
                      zhTw: '驗證身分',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
