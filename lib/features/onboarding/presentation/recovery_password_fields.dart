import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Recovery sets a new password; it never asks for the old card password.
class RecoveryPasswordFields extends StatelessWidget {
  const RecoveryPasswordFields({
    required this.password,
    required this.confirmation,
    required this.enabled,
    this.onSubmitted,
    this.note,
    super.key,
  });

  final TextEditingController password;
  final TextEditingController confirmation;
  final bool enabled;
  final VoidCallback? onSubmitted;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final mismatch =
        confirmation.text.isNotEmpty && confirmation.text != password.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PasswordField(
          key: const Key('recoveryNewPassword'),
          label: strings.setCardPin,
          controller: password,
          enabled: enabled,
          action: TextInputAction.next,
          onSubmitted: (_) => FocusScope.of(context).nextFocus(),
        ),
        const SizedBox(height: 8),
        Text(
          strings.pinFormatError,
          style: TextStyle(
            color: recoveryColor(context, 0xFFA4A4A4),
            fontSize: 12,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 24),
        _PasswordField(
          key: const Key('recoveryConfirmPassword'),
          label: strings.confirmCardPin,
          controller: confirmation,
          enabled: enabled,
          action: TextInputAction.done,
          onSubmitted: (_) => onSubmitted?.call(),
          error: mismatch ? strings.recoveryPasswordMismatch : null,
        ),
        const SizedBox(height: 20),
        Text(
          note ?? strings.recoveryLocalPasswordNote,
          style: TextStyle(
            color: recoveryColor(context, 0xFFA4A4A4),
            fontSize: 12,
            height: 1.6,
          ),
        ),
      ],
    );
  }
}

class _PasswordField extends StatefulWidget {
  const _PasswordField({
    required this.label,
    required this.controller,
    required this.enabled,
    required this.action,
    required this.onSubmitted,
    this.error,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final bool enabled;
  final TextInputAction action;
  final ValueChanged<String> onSubmitted;
  final String? error;

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: recoveryColor(context, 0xFF292929)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.label,
          style: TextStyle(
            color: recoveryColor(context, 0xFFF5F5F5),
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: widget.controller,
          autofocus: widget.action == TextInputAction.next,
          enabled: widget.enabled,
          obscureText: _obscured,
          keyboardType: TextInputType.visiblePassword,
          keyboardAppearance: recoveryLight(context)
              ? Brightness.light
              : Brightness.dark,
          textInputAction: widget.action,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          autofillHints: const [],
          maxLength: 16,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[\x21-\x7e]')),
          ],
          onSubmitted: widget.onSubmitted,
          cursorColor: recoveryColor(context, 0xFFF5F5F5),
          style: TextStyle(
            color: recoveryColor(context, 0xFFF5F5F5),
            fontSize: 16,
          ),
          decoration: InputDecoration(
            filled: true,
            fillColor: recoveryColor(context, 0xFF181818),
            counterText: '',
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 16,
            ),
            enabledBorder: border,
            disabledBorder: border,
            focusedBorder: border.copyWith(
              borderSide: BorderSide(color: recoveryColor(context, 0xFFA4A4A4)),
            ),
            errorBorder: border.copyWith(
              borderSide: BorderSide(color: recoveryColor(context, 0xFF626262)),
            ),
            focusedErrorBorder: border.copyWith(
              borderSide: BorderSide(color: recoveryColor(context, 0xFFA4A4A4)),
            ),
            errorText: widget.error,
            errorMaxLines: 3,
            errorStyle: TextStyle(
              color: recoveryColor(context, 0xFFA4A4A4),
              fontSize: 12,
            ),
            suffixIcon: IconButton(
              onPressed: widget.enabled
                  ? () => setState(() => _obscured = !_obscured)
                  : null,
              isSelected: !_obscured,
              icon: Icon(
                _obscured
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                color: recoveryColor(context, 0xFFA4A4A4),
                size: 20,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
