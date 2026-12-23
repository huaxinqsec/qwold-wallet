import 'dart:async';

import 'package:flutter/material.dart';

enum WalletTopTipType { success, error }

abstract final class WalletTopTip {
  static OverlayEntry? _activeEntry;
  static Timer? _dismissTimer;

  static void showSuccess(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(context, message, type: WalletTopTipType.success, duration: duration);
  }

  static void showError(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(context, message, type: WalletTopTipType.error, duration: duration);
  }

  static void _show(
    BuildContext context,
    String message, {
    required WalletTopTipType type,
    required Duration duration,
  }) {
    if (message.trim().isEmpty) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _dismissTimer?.cancel();
    _activeEntry?.remove();

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _WalletTopTipOverlay(
        message: message,
        type: type,
        onDismissed: () {
          if (_activeEntry == entry) {
            entry.remove();
            _activeEntry = null;
          }
        },
      ),
    );
    _activeEntry = entry;
    overlay.insert(entry);
    _dismissTimer = Timer(duration, () {
      if (_activeEntry == entry) {
        _WalletTopTipOverlay.dismissSignal.value++;
      }
    });
  }
}

class _WalletTopTipOverlay extends StatefulWidget {
  const _WalletTopTipOverlay({
    required this.message,
    required this.type,
    required this.onDismissed,
  });

  static final ValueNotifier<int> dismissSignal = ValueNotifier<int>(0);

  final String message;
  final WalletTopTipType type;
  final VoidCallback onDismissed;

  @override
  State<_WalletTopTipOverlay> createState() => _WalletTopTipOverlayState();
}

class _WalletTopTipOverlayState extends State<_WalletTopTipOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 180),
      reverseDuration: const Duration(milliseconds: 180),
      vsync: this,
    );
    _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _offset = Tween<Offset>(
      begin: const Offset(0, -12),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
    _WalletTopTipOverlay.dismissSignal.addListener(_dismiss);
    _controller.forward();
  }

  Future<void> _dismiss() async {
    if (!mounted || _controller.status == AnimationStatus.reverse) return;
    await _controller.reverse();
    if (mounted) widget.onDismissed();
  }

  @override
  void dispose() {
    _WalletTopTipOverlay.dismissSignal.removeListener(_dismiss);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isSuccess = widget.type == WalletTopTipType.success;
    return Positioned(
      top: 96,
      left: 24,
      right: 24,
      child: IgnorePointer(
        child: Center(
          child: FadeTransition(
            opacity: _opacity,
            child: AnimatedBuilder(
              animation: _offset,
              builder: (context, child) =>
                  Transform.translate(offset: _offset.value, child: child),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  key: const Key('wallet_top_tip'),
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width - 96,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xE6142033),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x55000000),
                        blurRadius: 8,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: isSuccess
                              ? const Color(0xFF20C787)
                              : const Color(0xFFE5484D),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isSuccess ? Icons.check : Icons.close,
                          color: Colors.white,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          widget.message,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
