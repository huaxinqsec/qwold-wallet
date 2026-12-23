import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class SecureNumericInput extends StatefulWidget {
  const SecureNumericInput({
    required this.controller,
    this.autofocus = false,
    this.focusNode,
    this.textInputAction = TextInputAction.done,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final bool autofocus;
  final FocusNode? focusNode;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  State<SecureNumericInput> createState() => _SecureNumericInputState();
}

class _SecureNumericInputState extends State<SecureNumericInput> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      autofocus: widget.autofocus,
      focusNode: widget.focusNode,
      obscureText: _obscured,
      enableSuggestions: false,
      autocorrect: false,
      enableIMEPersonalizedLearning: false,
      autofillHints: const <String>[],
      keyboardType: TextInputType.visiblePassword,
      textInputAction: widget.textInputAction,
      maxLength: 16,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[\x21-\x7e]')),
      ],
      onSubmitted: widget.onSubmitted,
      decoration: _decoration,
    );
  }

  InputDecoration get _decoration => InputDecoration(
    counterText: '',
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    filled: true,
    fillColor: Colors.white,
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: Color(0xFF90BDF8)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: Color(0xFF126AF3), width: 2),
    ),
    suffixIcon: IconButton(
      padding: EdgeInsets.zero,
      onPressed: () => setState(() => _obscured = !_obscured),
      icon: Icon(
        _obscured ? Icons.visibility_off : Icons.visibility,
        color: const Color(0xFF7F8AA0),
      ),
    ),
  );
}
