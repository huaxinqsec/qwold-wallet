import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

const _scannerAlignment = Alignment(0, -0.3);
const _surfaceBlack = Color(0xFF0B0B0B);
const _surfaceDeep = Color(0xFF181818);
const _border = Color(0xFF292929);
const _primaryText = Color(0xFFF5F5F5);
const _secondaryText = Color(0xFFA4A4A4);

class QrCodeScannerScreen extends StatelessWidget {
  const QrCodeScannerScreen({required this.networkName, super.key});
  final String networkName;
  @override
  Widget build(BuildContext context) => AssetFlowTheme(
    camera: true,
    child: _QrCodeScannerScreenContent(networkName: networkName),
  );
}

class _QrCodeScannerScreenContent extends StatefulWidget {
  const _QrCodeScannerScreenContent({required this.networkName});
  final String networkName;

  @override
  State<_QrCodeScannerScreenContent> createState() =>
      _QrCodeScannerScreenState();
}

class _QrCodeScannerScreenState extends State<_QrCodeScannerScreenContent>
    with SingleTickerProviderStateMixin {
  final _controller = MobileScannerController();
  final _imagePicker = ImagePicker();
  late final AnimationController _lineController;
  bool _didReturn = false;
  bool _isPickingImage = false;
  bool _torchEnabled = false;

  @override
  void initState() {
    super.initState();
    _lineController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_didReturn) return;
    final value = _barcodeValue(capture);
    if (value.isEmpty) return;
    _returnResult(value);
  }

  String _barcodeValue(BarcodeCapture capture) => capture.barcodes
      .map((barcode) => barcode.rawValue?.trim())
      .whereType<String>()
      .firstWhere((value) => value.isNotEmpty, orElse: () => '');

  void _returnResult(String value) {
    _didReturn = true;
    _controller.stop();
    Navigator.of(context).pop(value);
  }

  Future<void> _pickImage() async {
    if (_isPickingImage || _didReturn) return;
    _isPickingImage = true;
    try {
      final image = await _imagePicker.pickImage(source: ImageSource.gallery);
      if (image == null) return;

      final capture = await _controller.analyzeImage(image.path);
      if (!mounted || _didReturn) return;
      final value = capture == null ? '' : _barcodeValue(capture);
      if (value.isNotEmpty) {
        _returnResult(value);
        return;
      }
      _showScanError(
        walletText(
          context,
          zh: '未检测到二维码',
          en: 'No QR code detected',
          zhTw: '未偵測到二維碼',
        ),
      );
    } catch (_) {
      if (!mounted || _didReturn) return;
      _showScanError(
        walletText(
          context,
          zh: '二维码扫描失败',
          en: 'Failed to scan QR code',
          zhTw: '二維碼掃描失敗',
        ),
      );
    } finally {
      _isPickingImage = false;
    }
  }

  void _showScanError(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _controller.dispose();
    _lineController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: _surfaceBlack,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          IgnorePointer(
            child: _ScannerOverlay(
              animation: _lineController,
              reduceMotion: reduceMotion,
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    children: [
                      _ScannerIconButton(
                        icon: Icons.arrow_back_rounded,
                        label: walletText(
                          context,
                          zh: '返回',
                          en: 'Back',
                          zhTw: '返回',
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const Spacer(),
                      Text(
                        walletText(
                          context,
                          zh: '扫描地址',
                          en: 'SCAN ADDRESS',
                          zhTw: '掃描地址',
                        ),
                        style: const TextStyle(
                          color: _primaryText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const Spacer(),
                      _ScannerIconButton(
                        icon: _torchEnabled
                            ? Icons.flash_on_rounded
                            : Icons.flash_off_rounded,
                        label: walletText(
                          context,
                          zh: '闪光灯',
                          en: 'Torch',
                          zhTw: '閃光燈',
                        ),
                        onPressed: () {
                          setState(() => _torchEnabled = !_torchEnabled);
                          _controller.toggleTorch();
                        },
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 24),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xD90B0B0B),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.shield_outlined,
                        color: _primaryText,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          walletText(
                            context,
                            zh: '仅扫描 ${widget.networkName} 网络地址',
                            en: 'Only scan a ${widget.networkName} network address',
                            zhTw: '僅掃描 ${widget.networkName} 網路地址',
                          ),
                          style: const TextStyle(
                            color: _primaryText,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  walletText(
                    context,
                    zh: '将二维码置于取景框内，识别后会自动返回',
                    en: 'Place the QR code in the frame. It will return automatically.',
                    zhTw: '將二維碼置於取景框內，識別後會自動返回',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _secondaryText, fontSize: 12),
                ),
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: SizedBox(
                    height: 52,
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _isPickingImage ? null : _pickImage,
                      icon: _isPickingImage
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: _primaryText,
                              ),
                            )
                          : const Icon(Icons.photo_library_outlined, size: 20),
                      label: Text(
                        walletText(
                          context,
                          zh: '从相册选择二维码',
                          en: 'Choose from gallery',
                          zhTw: '從相簿選擇二維碼',
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _primaryText,
                        side: const BorderSide(color: _border),
                        backgroundColor: _surfaceDeep,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScannerIconButton extends StatelessWidget {
  const _ScannerIconButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: IconButton(
      onPressed: onPressed,
      icon: Icon(icon, color: _primaryText, size: 22),
      style: IconButton.styleFrom(
        backgroundColor: const Color(0xB20B0B0B),
        side: const BorderSide(color: _border),
        minimumSize: const Size(44, 44),
      ),
    ),
  );
}

class _ScannerOverlay extends StatelessWidget {
  const _ScannerOverlay({required this.animation, required this.reduceMotion});
  final Animation<double> animation;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _ScannerOverlayPainter(animation, reduceMotion));
}

class _ScannerOverlayPainter extends CustomPainter {
  _ScannerOverlayPainter(this.animation, this.reduceMotion)
    : super(repaint: animation);
  final Animation<double> animation;
  final bool reduceMotion;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCenter(
      center: Offset(
        size.width / 2,
        size.height * (_scannerAlignment.y + 1) / 2,
      ),
      width: 250,
      height: 250,
    );
    final shade = Paint()..color = const Color(0x99000000);
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)));
    canvas.drawPath(mask, shade);

    final border = Paint()
      ..color = _primaryText
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    const corner = 6.0;
    const extension = 20.0;
    final path = Path()
      ..moveTo(rect.left, rect.top + corner + extension)
      ..lineTo(rect.left, rect.top + corner)
      ..quadraticBezierTo(rect.left, rect.top, rect.left + corner, rect.top)
      ..lineTo(rect.left + corner + extension, rect.top)
      ..moveTo(rect.right - corner - extension, rect.top)
      ..lineTo(rect.right - corner, rect.top)
      ..quadraticBezierTo(rect.right, rect.top, rect.right, rect.top + corner)
      ..lineTo(rect.right, rect.top + corner + extension)
      ..moveTo(rect.right, rect.bottom - corner - extension)
      ..lineTo(rect.right, rect.bottom - corner)
      ..quadraticBezierTo(
        rect.right,
        rect.bottom,
        rect.right - corner,
        rect.bottom,
      )
      ..lineTo(rect.right - corner - extension, rect.bottom)
      ..moveTo(rect.left + corner + extension, rect.bottom)
      ..lineTo(rect.left + corner, rect.bottom)
      ..quadraticBezierTo(
        rect.left,
        rect.bottom,
        rect.left,
        rect.bottom - corner,
      )
      ..lineTo(rect.left, rect.bottom - corner - extension);
    canvas.drawPath(path, border);

    final lineY = rect.top + 25 + (reduceMotion ? 100 : animation.value * 200);
    final lineRect = Rect.fromLTWH(rect.left + 10, lineY, rect.width - 20, 2);
    final linePaint = Paint()
      ..shader = const LinearGradient(
        colors: [Colors.transparent, _primaryText, Colors.transparent],
      ).createShader(lineRect);
    canvas.drawRect(lineRect, linePaint);
  }

  @override
  bool shouldRepaint(covariant _ScannerOverlayPainter oldDelegate) =>
      oldDelegate.animation.value != animation.value;
}
