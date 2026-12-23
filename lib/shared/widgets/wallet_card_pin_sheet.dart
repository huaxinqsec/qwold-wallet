import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

Future<String?> showWalletCardPinSheet(
  BuildContext context, {
  bool newPin = false,
}) async {
  final requestInitialFocus =
      !(newPin && defaultTargetPlatform == TargetPlatform.iOS);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    requestFocus: requestInitialFocus,
    builder: (context) => recoveryModalTheme(
      context,
      WalletCardPinSheet(
        newPin: newPin,
        requestInitialFocus: requestInitialFocus,
      ),
    ),
  );
}

class WalletCardPinSheet extends StatefulWidget {
  const WalletCardPinSheet({
    this.newPin = false,
    this.requestInitialFocus = true,
    super.key,
  });
  final bool newPin;
  final bool requestInitialFocus;
  @override
  State<WalletCardPinSheet> createState() => _WalletCardPinSheetState();
}

class _WalletCardPinSheetState extends State<WalletCardPinSheet>
    with SingleTickerProviderStateMixin {
  final _pin = TextEditingController();
  final _confirmation = TextEditingController();
  final _pinFocusNode = FocusNode(debugLabel: 'wallet-card-pin');
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();
  Animation<double>? _routeAnimation;
  bool _focusRequested = false;
  bool get _focusAfterRouteTransition =>
      widget.newPin &&
      !widget.requestInitialFocus &&
      defaultTargetPlatform == TargetPlatform.iOS;
  bool get _enabled =>
      RegExp(r'^[\x21-\x7e]{6,16}$').hasMatch(_pin.text) &&
      (!widget.newPin || _confirmation.text == _pin.text);
  @override
  void initState() {
    super.initState();
    _pin.addListener(_refresh);
    _confirmation.addListener(_refresh);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_focusAfterRouteTransition) return;
    final animation = ModalRoute.of(context)?.animation;
    if (identical(animation, _routeAnimation)) return;
    _routeAnimation?.removeStatusListener(_handleRouteAnimationStatus);
    _routeAnimation = animation;
    animation?.addStatusListener(_handleRouteAnimationStatus);
    if (animation?.status == AnimationStatus.completed) _requestFocus();
  }

  void _handleRouteAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _requestFocus();
  }

  void _requestFocus() {
    if (_focusRequested || !mounted) return;
    _focusRequested = true;
    _pinFocusNode.requestFocus();
  }

  void _refresh() => setState(() {});
  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_handleRouteAnimationStatus);
    _pulse.dispose();
    _pin.removeListener(_refresh);
    _confirmation.removeListener(_refresh);
    _pin.dispose();
    _confirmation.dispose();
    _pinFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.only(bottom: keyboard),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (MediaQuery.sizeOf(context).height - keyboard - 12).clamp(
            300.0,
            double.infinity,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: recoveryLight(context)
                ? Colors.white
                : recoveryColor(context, 0xFF111111),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(color: recoveryColor(context, 0xFF333333)),
            ),
          ),
          child: SingleChildScrollView(
            key: const Key('cardPinSheetScroll'),
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: recoveryColor(context, 0xFF626262),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 24),
                _SecurityMark(animation: _pulse),
                const SizedBox(height: 20),
                Text(
                  widget.newPin
                      ? strings.setCardPin
                      : strings.cardPinSheetTitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: recoveryColor(context, 0xFFF5F5F5),
                    fontSize: 26,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -.3,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.newPin
                      ? strings.pinSetupDescription
                      : strings.cardPinSheetDescription,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: recoveryColor(context, 0xFFA4A4A4),
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 20),
                _TrustStrip(text: strings.cardPinSheetLocalVerification),
                const SizedBox(height: 24),
                _FieldLabel(
                  text: widget.newPin ? strings.setCardPin : strings.cardPin,
                ),
                const SizedBox(height: 8),
                _SecureField(
                  key: const Key('cardPinField'),
                  controller: _pin,
                  focusNode: _pinFocusNode,
                  autofocus: widget.requestInitialFocus,
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 10),
                _HintText(
                  text: widget.newPin
                      ? strings.pinFormatError
                      : strings.cardPinSheetAttemptWarning,
                ),
                if (widget.newPin) ...[
                  const SizedBox(height: 18),
                  _FieldLabel(text: strings.confirmCardPin),
                  const SizedBox(height: 8),
                  _SecureField(
                    key: const Key('cardPinConfirmationField'),
                    controller: _confirmation,
                    onSubmitted: (_) => _submit(),
                  ),
                ],
                const SizedBox(height: 24),
                _ConfirmButton(
                  key: const Key('confirmPinButton'),
                  enabled: _enabled,
                  label: strings.cardPinSheetConfirm,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _submit() {
    if (_enabled) Navigator.of(context).pop(_pin.text);
  }
}

class _SecurityMark extends StatelessWidget {
  const _SecurityMark({required this.animation});
  final Animation<double> animation;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    builder: (_, child) => Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 92 + animation.value * 6,
          height: 92 + animation.value * 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: recoveryColor(
                context,
                0xFFF5F5F5,
              ).withValues(alpha: .10 * (1 - animation.value)),
            ),
          ),
        ),
        child!,
      ],
    ),
    child: Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        color: recoveryLight(context)
            ? const Color(0xFFF0F0F0)
            : recoveryColor(context, 0xFF1A1A1A),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: recoveryColor(context, 0xFF454545)),
      ),
      child: Icon(
        Icons.shield_outlined,
        color: recoveryColor(context, 0xFFF5F5F5),
        size: 38,
      ),
    ),
  );
}

class _TrustStrip extends StatelessWidget {
  const _TrustStrip({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(
      color: recoveryColor(context, 0xFF181818),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: recoveryColor(context, 0xFF292929)),
    ),
    child: Row(
      children: [
        Icon(
          Icons.verified_user_outlined,
          size: 19,
          color: recoveryColor(context, 0xFFA4A4A4),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: recoveryColor(context, 0xFFA4A4A4),
              fontSize: 13,
              height: 1.25,
            ),
          ),
        ),
      ],
    ),
  );
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Text(
      text,
      style: TextStyle(
        color: recoveryColor(context, 0xFFF5F5F5),
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _HintText extends StatelessWidget {
  const _HintText({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Text(
      text,
      style: TextStyle(
        color: recoveryColor(context, 0xFF777777),
        fontSize: 12,
        height: 1.35,
      ),
    ),
  );
}

class _SecureField extends StatefulWidget {
  const _SecureField({
    required this.controller,
    this.focusNode,
    this.autofocus = false,
    this.onSubmitted,
    super.key,
  });
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  @override
  State<_SecureField> createState() => _SecureFieldState();
}

class _SecureFieldState extends State<_SecureField> {
  bool _obscured = true;
  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    focusNode: widget.focusNode,
    autofocus: widget.autofocus,
    obscureText: _obscured,
    enableSuggestions: false,
    autocorrect: false,
    enableIMEPersonalizedLearning: false,
    autofillHints: const <String>[],
    keyboardType: TextInputType.visiblePassword,
    keyboardAppearance: recoveryLight(context)
        ? Brightness.light
        : Brightness.dark,
    textInputAction: TextInputAction.done,
    maxLength: 16,
    inputFormatters: [
      FilteringTextInputFormatter.allow(RegExp(r'[\x21-\x7e]')),
    ],
    onSubmitted: widget.onSubmitted,
    style: TextStyle(
      color: recoveryColor(context, 0xFFF5F5F5),
      fontSize: 17,
      letterSpacing: 2,
    ),
    cursorColor: recoveryLight(context)
        ? const Color(0xFF000000)
        : recoveryColor(context, 0xFFF5F5F5),
    decoration: InputDecoration(
      counterText: '',
      isDense: true,
      filled: true,
      fillColor: recoveryColor(context, 0xFF181818),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: recoveryColor(context, 0xFF333333)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(
          color: recoveryLight(context)
              ? const Color(0xFF000000)
              : recoveryColor(context, 0xFFF5F5F5),
        ),
      ),
      suffixIcon: IconButton(
        onPressed: () => setState(() => _obscured = !_obscured),
        icon: Icon(
          _obscured ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          color: recoveryColor(context, 0xFFA4A4A4),
        ),
      ),
    ),
  );
}

class _ConfirmButton extends StatelessWidget {
  const _ConfirmButton({
    required this.enabled,
    required this.label,
    required this.onPressed,
    super.key,
  });
  final bool enabled;
  final String label;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 52,
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: Ink(
        decoration: BoxDecoration(
          color: recoveryLight(context)
              ? (enabled ? const Color(0xFF000000) : const Color(0xFFBDBDBD))
              : (enabled
                    ? recoveryColor(context, 0xFF1A1A1A)
                    : recoveryColor(context, 0xFF111111)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: recoveryLight(context)
                ? const Color(0xFFBDBDBD)
                : (enabled
                      ? recoveryColor(context, 0xFF222222)
                      : recoveryColor(context, 0xFF292929)),
          ),
        ),
        child: InkWell(
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(12),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: recoveryLight(context) && enabled
                    ? Colors.white
                    : (enabled
                          ? recoveryColor(context, 0xFFF5F5F5)
                          : recoveryColor(context, 0xFF626262)),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
