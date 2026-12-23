import 'package:qwold/app/theme/app_theme.dart';
import 'package:flutter/material.dart';

class WalletBottomAction extends StatefulWidget {
  const WalletBottomAction({
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.leading,
    this.monochrome = false,
    this.subdued = false,
    this.light = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final Widget? leading;
  final bool monochrome;

  /// Neutral dark action for hardware-style confirmation flows.
  final bool subdued;

  /// Explicit opt-in for adapted light-theme flows.
  final bool light;

  @override
  State<WalletBottomAction> createState() => _WalletBottomActionState();
}

class _WalletBottomActionState extends State<WalletBottomAction> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.loading;
    final dark =
        !widget.light &&
        (Theme.of(context).brightness == Brightness.dark ||
            widget.subdued ||
            widget.monochrome);
    final colors = dark
        ? [
            !enabled || _pressed
                ? DarkButtonStyle.disabledBackground
                : DarkButtonStyle.background,
            !enabled || _pressed
                ? DarkButtonStyle.disabledBackground
                : DarkButtonStyle.background,
          ]
        : widget.light
        ? [
            !enabled
                ? const Color(0xFFBDBDBD)
                : _pressed
                ? const Color(0xFF333333)
                : const Color(0xFF000000),
            !enabled
                ? const Color(0xFFBDBDBD)
                : _pressed
                ? const Color(0xFF333333)
                : const Color(0xFF000000),
          ]
        : !enabled
        ? const [Color(0xFFBDBDBD), Color(0xFFBDBDBD)]
        : _pressed
        ? const [Color(0xFF333333), Color(0xFF333333)]
        : const [AppColors.primary, AppColors.secondary];
    const radius = BorderRadius.all(Radius.circular(14));
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors),
            borderRadius: radius,
          ),
          child: InkWell(
            onTap: enabled ? widget.onPressed : null,
            splashFactory: dark ? InkSparkle.splashFactory : null,
            splashColor: dark ? DarkButtonStyle.overlay : null,
            onHighlightChanged: (pressed) {
              if (mounted && _pressed != pressed) {
                setState(() => _pressed = pressed);
              }
            },
            borderRadius: radius,
            child: Center(
              child: widget.loading
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.leading != null) ...[
                          widget.leading!,
                          const SizedBox(width: 10),
                        ],
                        Text(
                          widget.label,
                          style: TextStyle(
                            color: dark
                                ? (enabled
                                      ? DarkButtonStyle.foreground
                                      : DarkButtonStyle.disabledForeground)
                                : widget.light
                                ? (enabled
                                      ? Colors.white
                                      : const Color(0xFF525252))
                                : Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

enum WalletButtonVariant { primary, light, dark }

class WalletButton extends StatefulWidget {
  const WalletButton({
    required this.label,
    required this.onPressed,
    this.variant = WalletButtonVariant.primary,
    this.height = 48,
    this.loading = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final WalletButtonVariant variant;
  final double height;
  final bool loading;

  @override
  State<WalletButton> createState() => _WalletButtonState();
}

class _WalletButtonState extends State<WalletButton> {
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null && !widget.loading;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final decoration = dark
        ? BoxDecoration(
            color: !_enabled || _pressed
                ? DarkButtonStyle.disabledBackground
                : DarkButtonStyle.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: DarkButtonStyle.border),
          )
        : switch (widget.variant) {
            WalletButtonVariant.primary => BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: _primaryColors,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            WalletButtonVariant.light => BoxDecoration(
              color: _pressed ? const Color(0xAAEEEEEE) : Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _pressed ? const Color(0xAAEEEEEE) : Colors.white,
                width: .5,
              ),
            ),
            WalletButtonVariant.dark => BoxDecoration(
              color: _pressed ? const Color(0x66EEEEEE) : Colors.black,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _pressed ? const Color(0x66EEEEEE) : Colors.white,
                width: .5,
              ),
            ),
          };
    final foreground = dark
        ? (_enabled
              ? DarkButtonStyle.foreground
              : DarkButtonStyle.disabledForeground)
        : widget.variant == WalletButtonVariant.light
        ? Colors.black
        : Colors.white;
    return SizedBox(
      width: double.infinity,
      height: widget.height,
      child: DecoratedBox(
        decoration: decoration,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _enabled ? widget.onPressed : null,
            splashFactory: dark ? InkSparkle.splashFactory : null,
            splashColor: dark ? DarkButtonStyle.overlay : null,
            onHighlightChanged: (pressed) {
              if (_enabled && mounted) setState(() => _pressed = pressed);
            },
            borderRadius: BorderRadius.circular(10),
            child: Center(
              child: widget.loading
                  ? SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: foreground,
                      ),
                    )
                  : Text(
                      widget.label,
                      style: TextStyle(
                        color: foreground,
                        fontSize: 16,
                        fontWeight: FontWeight.normal,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  List<Color> get _primaryColors {
    if (!_enabled) {
      return const [Color(0xFFBDBDBD), Color(0xFFBDBDBD)];
    }
    if (_pressed) {
      return const [Color(0xFF333333), Color(0xFF333333)];
    }
    return const [AppColors.primary, AppColors.secondary];
  }
}

class WalletPrimaryAction extends StatelessWidget {
  const WalletPrimaryAction({
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.height = 52,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: FilledButton(
        onPressed: loading ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: Theme.of(context).brightness == Brightness.dark
              ? DarkButtonStyle.background
              : AppColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor:
              Theme.of(context).brightness == Brightness.dark
              ? DarkButtonStyle.disabledBackground
              : AppColors.secondary,
          disabledForegroundColor:
              Theme.of(context).brightness == Brightness.dark
              ? DarkButtonStyle.disabledForeground
              : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.medium),
          ),
        ),
        child: loading
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              )
            : Text(label),
      ),
    );
  }
}
