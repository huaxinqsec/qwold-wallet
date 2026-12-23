import 'dart:ui' as ui;

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/security/receive_address_protection.dart';
import 'package:qwold/features/wallet/domain/asset_display.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/features/wallet/presentation/receive_address_guard.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_bottom_sheet.dart';
import 'package:qwold/shared/widgets/wallet_token_icon.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:qwold/shared/widgets/wallet_top_tip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:qr_flutter/qr_flutter.dart';

class ReceiveAddressDetailScreen extends StatelessWidget {
  const ReceiveAddressDetailScreen({
    required this.address,
    required this.networkName,
    required this.icon,
    super.key,
  });
  final AddressRecord address;
  final String networkName;
  final String icon;
  @override
  Widget build(BuildContext context) => AssetFlowTheme(
    child: ReceiveAddressGuard(
      address: address,
      builder: (_, payload) => _ReceiveAddressDetailScreenContent(
        address: address,
        networkName: networkName,
        icon: icon,
      ),
    ),
  );
}

class _ReceiveAddressDetailScreenContent extends StatefulWidget {
  const _ReceiveAddressDetailScreenContent({
    required this.address,
    required this.networkName,
    required this.icon,
  });
  final AddressRecord address;
  final String networkName;
  final String icon;
  @override
  State<_ReceiveAddressDetailScreenContent> createState() =>
      _ReceiveAddressDetailScreenState();
}

class _ReceiveAddressDetailScreenState
    extends State<_ReceiveAddressDetailScreenContent> {
  final _qrBoundaryKey = GlobalKey();
  bool _copied = false;
  String get _symbol => walletAssetDisplaySymbol(
    chainCode: widget.address.tokenCode,
    symbol: widget.address.symbol.isEmpty
        ? widget.address.tokenCode
        : widget.address.symbol,
    isToken: false,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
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
        walletText(context, zh: '接收资产', en: 'Receive', zhTw: '接收資產'),
        style: TextStyle(
          color: assetColor(context, 0xFFF5F5F5),
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
      actions: [
        IconButton(
          onPressed: () => WalletTopTip.showSuccess(
            context,
            walletText(
              context,
              zh: '请仅通过 ${widget.networkName} 网络转入资产。',
              en: 'Only send assets through the ${widget.networkName} network.',
              zhTw: '請僅透過 ${widget.networkName} 網路轉入資產.',
            ),
          ),
          icon: Icon(
            Icons.info_outline,
            color: assetColor(context, 0xFFA4A4A4),
            size: 22,
          ),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _Reveal(
              child: WalletTokenIcon(
                primaryAsset: widget.icon.startsWith('assets/')
                    ? widget.icon
                    : null,
                primaryUrl: widget.icon.startsWith('http') ? widget.icon : null,
                primarySymbol: _symbol,
                size: 52,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              walletText(
                context,
                zh: '接收 ${widget.networkName} 网络资产',
                en: 'Receive ${widget.networkName} assets',
                zhTw: '接收 ${widget.networkName} 網路資產',
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: assetColor(context, 0xFFF5F5F5),
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              walletText(
                context,
                zh: '确认网络后再分享地址',
                en: 'Verify the network before sharing',
                zhTw: '確認網路後再分享地址',
              ),
              style: TextStyle(
                color: assetColor(context, 0xFFA4A4A4),
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 24),
            _qrCode(context),
            const SizedBox(height: 20),
            _addressCard(context),
            const SizedBox(height: 16),
            _networkReminder(context),
          ],
        ),
      ),
    ),
  );

  Widget _icon() => WalletTokenIcon(
    primaryAsset: widget.icon.startsWith('assets/') ? widget.icon : null,
    primaryUrl: widget.icon.startsWith('http') ? widget.icon : null,
    primarySymbol: _symbol,
    size: 32,
  );

  Widget _qrCode(BuildContext context) => GestureDetector(
    key: const Key('receiveQrCodeSaveAction'),
    // Keep tap as a discoverable fallback while making the intended gesture
    // explicit: a long press opens the save action for the QR image.
    onTap: () => _showQrActions(context),
    onLongPress: () => _showQrActions(context),
    behavior: HitTestBehavior.opaque,
    child: RepaintBoundary(
      key: _qrBoundaryKey,
      child: Container(
        key: const Key('receiveQrCodeContainer'),
        width: 240,
        height: 240,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: assetColor(context, 0xFF292929), width: 4),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            QrImageView(
              data: widget.address.address,
              version: QrVersions.auto,
              errorCorrectionLevel: QrErrorCorrectLevel.Q,
              eyeStyle: const QrEyeStyle(
                eyeShape: QrEyeShape.circle,
                color: Colors.black,
              ),
              dataModuleStyle: const QrDataModuleStyle(
                dataModuleShape: QrDataModuleShape.circle,
                color: Colors.black,
              ),
              padding: EdgeInsets.zero,
            ),
            Container(
              width: 42,
              height: 42,
              padding: const EdgeInsets.all(5),
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: _icon(),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _addressCard(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: assetColor(context, 0xFF181818),
      border: Border.all(color: assetColor(context, 0xFF292929)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          walletText(context, zh: '钱包地址', en: 'WALLET ADDRESS', zhTw: '錢包地址'),
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 12,
            letterSpacing: 1.1,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
          decoration: BoxDecoration(
            color: assetColor(context, 0xFF111111),
            border: Border.all(color: assetColor(context, 0xFF292929)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: SelectableText(
                    widget.address.address,
                    style: TextStyle(
                      color: assetColor(context, 0xFFF5F5F5),
                      fontSize: 12,
                      height: 17 / 12,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: () async {
                  if (!ProviderScope.containerOf(
                    context,
                    listen: false,
                  ).read(receiveAddressProtectionProvider).authorized) {
                    return;
                  }
                  await Clipboard.setData(
                    ClipboardData(text: widget.address.address),
                  );
                  if (!context.mounted) return;
                  setState(() => _copied = true);
                  WalletTopTip.showSuccess(
                    context,
                    walletText(
                      context,
                      zh: '已复制 ${widget.networkName} 地址。',
                      en: 'Copied the ${widget.networkName} address.',
                      zhTw: '已複製 ${widget.networkName} 地址。',
                    ),
                  );
                },
                style: IconButton.styleFrom(
                  backgroundColor: assetColor(context, 0xFFF5F5F5),
                  foregroundColor: assetColor(context, 0xFF0B0B0B),
                  shape: const CircleBorder(),
                ),
                icon: Icon(_copied ? Icons.check : Icons.copy, size: 20),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _networkReminder(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    decoration: BoxDecoration(
      color: assetColor(context, 0xFF181818),
      border: Border.all(color: assetColor(context, 0xFF292929)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: assetColor(context, 0xFF292929),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.shield_outlined,
            color: assetColor(context, 0xFFF5F5F5),
            size: 21,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                walletText(
                  context,
                  zh: '网络提醒',
                  en: 'Network reminder',
                  zhTw: '網路提醒',
                ),
                style: TextStyle(
                  color: assetColor(context, 0xFFF5F5F5),
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                walletText(
                  context,
                  zh: '此地址仅支持接收 ${widget.networkName} 网络资产。',
                  en: 'This address only supports receiving ${widget.networkName} assets.',
                  zhTw: '此地址僅支援接收 ${widget.networkName} 網路資產。',
                ),
                style: TextStyle(
                  color: assetColor(context, 0xFFA4A4A4),
                  fontSize: 12,
                  height: 17 / 12,
                ),
              ),
            ],
          ),
        ),
        Icon(
          Icons.chevron_right,
          color: assetColor(context, 0xFF626262),
          size: 22,
        ),
      ],
    ),
  );

  Future<void> _showQrActions(BuildContext context) async {
    final save = await showWalletBottomSheet<bool>(
      context: context,
      builder: (sheetContext) => AssetFlowTheme(
        child: Builder(
          builder: (sheetContext) => WalletBottomSheetFrame(
            title: walletText(
              sheetContext,
              zh: '保存收款二维码',
              en: 'Save receive QR code',
              zhTw: '儲存收款二維碼',
            ),
            child: SizedBox(
              height: 268,
              child: Column(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: assetColor(sheetContext, 0xFF1A1A1A),
                      border: Border.all(
                        color: assetColor(sheetContext, 0xFF292929),
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      Icons.download_outlined,
                      color: assetColor(sheetContext, 0xFFF5F5F5),
                      size: 27,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    walletText(
                      sheetContext,
                      zh: '将二维码保存到手机相册',
                      en: 'Save the QR code to your photo gallery',
                      zhTw: '將二維碼儲存到手機相簿',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: assetColor(sheetContext, 0xFFF5F5F5),
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    walletText(
                      sheetContext,
                      zh: '保存后可分享给对方，通过 ${widget.networkName} 网络向此地址转账。',
                      en: 'Share it to receive assets through the ${widget.networkName} network.',
                      zhTw: '儲存後可分享給對方，透過 ${widget.networkName} 網路向此地址轉帳。',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: assetColor(sheetContext, 0xFFA4A4A4),
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.touch_app_outlined,
                        color: assetColor(sheetContext, 0xFFA4A4A4),
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        walletText(
                          sheetContext,
                          zh: '长按二维码可再次打开',
                          en: 'Long press the QR code to open again',
                          zhTw: '長按二維碼可再次開啟',
                        ),
                        style: TextStyle(
                          color: assetColor(sheetContext, 0xFFA4A4A4),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      key: const Key('saveReceiveQrCode'),
                      onPressed: () => Navigator.of(sheetContext).pop(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: assetColor(sheetContext, 0xFF1A1A1A),
                        foregroundColor: assetLight(sheetContext)
                            ? Colors.white
                            : assetColor(sheetContext, 0xFFF5F5F5),
                        side: BorderSide(
                          color: assetColor(sheetContext, 0xFF292929),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        walletText(
                          sheetContext,
                          zh: '保存到相册',
                          en: 'Save to gallery',
                          zhTw: '儲存到相簿',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (save == true && mounted) await _saveQrCode();
  }

  Future<void> _saveQrCode() async {
    try {
      if (!await Gal.hasAccess() && !await Gal.requestAccess()) {
        throw StateError('Photo library access denied');
      }
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _qrBoundaryKey.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) {
        throw StateError('QR code is not ready');
      }
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) throw StateError('Unable to encode QR code');
      if (!mounted ||
          !ProviderScope.containerOf(
            context,
            listen: false,
          ).read(receiveAddressProtectionProvider).authorized) {
        return;
      }
      await Gal.putImageBytes(
        bytes.buffer.asUint8List(),
        name: 'qwold_${_symbol.toLowerCase()}_address_qr',
      );
      if (mounted) {
        WalletTopTip.showSuccess(
          context,
          walletText(
            context,
            zh: '二维码已保存到相册。',
            en: 'QR code saved to gallery.',
            zhTw: '二維碼已儲存到相簿。',
          ),
        );
      }
    } on Object {
      if (mounted) {
        WalletTopTip.showError(
          context,
          walletText(
            context,
            zh: '二维码保存失败，请检查相册权限。',
            en: 'Unable to save the QR code. Check photo permissions.',
            zhTw: '二維碼儲存失敗，請檢查相簿權限。',
          ),
        );
      }
    }
  }
}

class _Reveal extends StatelessWidget {
  const _Reveal({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    builder: (_, value, child) => Opacity(
      opacity: value,
      child: Transform.translate(
        offset: Offset(0, (1 - value) * 8),
        child: child,
      ),
    ),
    child: child,
  );
}
