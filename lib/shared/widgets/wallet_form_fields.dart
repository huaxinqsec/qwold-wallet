import 'package:qwold/app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class WalletFormTextField extends StatefulWidget {
  const WalletFormTextField({
    required this.controller,
    this.label = '',
    this.placeholder = '',
    this.error = '',
    this.showClear = false,
    this.maxLength,
    this.singleLine = true,
    this.minLines = 1,
    this.maxLines = 1,
    this.keyboardType,
    this.textInputAction,
    this.obscureText = false,
    this.enableSuggestions = true,
    this.autocorrect = true,
    this.autofocus = false,
    this.trailing,
    this.onChanged,
    this.onSubmitted,
    this.inputFormatters,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String placeholder;
  final String error;
  final bool showClear;
  final int? maxLength;
  final bool singleLine;
  final int minLines;
  final int maxLines;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final bool enableSuggestions;
  final bool autocorrect;
  final bool autofocus;
  final Widget? trailing;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final List<TextInputFormatter>? inputFormatters;

  @override
  State<WalletFormTextField> createState() => _WalletFormTextFieldState();
}

class _WalletFormTextFieldState extends State<WalletFormTextField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void didUpdateWidget(covariant WalletFormTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_refresh);
      widget.controller.addListener(_refresh);
    }
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasHeader = widget.label.isNotEmpty || widget.maxLength != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasHeader)
          Row(
            children: [
              if (widget.label.isNotEmpty)
                Text(
                  widget.label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              const Spacer(),
              if (widget.maxLength case final maxLength?)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${widget.controller.text.length}',
                        style: TextStyle(
                          color: widget.controller.text.length > maxLength
                              ? Colors.red
                              : Colors.grey,
                        ),
                      ),
                      TextSpan(text: '/$maxLength'),
                    ],
                  ),
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: Colors.grey),
                ),
            ],
          ),
        const SizedBox(height: 6),
        TextField(
          controller: widget.controller,
          autofocus: widget.autofocus,
          keyboardType: widget.keyboardType,
          textInputAction: widget.textInputAction,
          obscureText: widget.obscureText,
          enableSuggestions: widget.enableSuggestions,
          autocorrect: widget.autocorrect,
          minLines: widget.singleLine ? 1 : widget.minLines,
          maxLines: widget.singleLine ? 1 : widget.maxLines,
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
          inputFormatters: widget.inputFormatters,
          style: const TextStyle(color: AppColors.ink),
          decoration: InputDecoration(
            hintText: widget.placeholder,
            hintStyle: const TextStyle(color: Colors.grey),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            suffixIcon: widget.trailing ?? _clearButton,
          ),
        ),
        if (widget.error.isNotEmpty)
          Text(
            widget.error,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.danger),
          ),
      ],
    );
  }

  Widget? get _clearButton {
    if (!widget.showClear || widget.controller.text.isEmpty) return null;
    return IconButton(
      onPressed: () {
        widget.controller.clear();
        widget.onChanged?.call('');
      },
      icon: Image.asset('assets/images/icon_clear.png', width: 24, height: 24),
    );
  }
}

class WalletFormPasswordField extends StatefulWidget {
  const WalletFormPasswordField({
    required this.controller,
    this.label = '',
    this.placeholder = '',
    this.error = '',
    this.showClear = false,
    this.autofocus = false,
    this.textInputAction = TextInputAction.done,
    this.onChanged,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String placeholder;
  final String error;
  final bool showClear;
  final bool autofocus;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<WalletFormPasswordField> createState() =>
      _WalletFormPasswordFieldState();
}

class _WalletFormPasswordFieldState extends State<WalletFormPasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    return WalletFormTextField(
      controller: widget.controller,
      label: widget.label,
      placeholder: widget.placeholder,
      error: widget.error,
      autofocus: widget.autofocus,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: widget.textInputAction,
      obscureText: !_visible,
      enableSuggestions: false,
      autocorrect: false,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')),
      ],
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.showClear && widget.controller.text.isNotEmpty)
            IconButton(
              onPressed: () {
                widget.controller.clear();
                widget.onChanged?.call('');
              },
              icon: Image.asset(
                'assets/images/icon_clear.png',
                width: 24,
                height: 24,
              ),
            ),
          IconButton(
            onPressed: () => setState(() => _visible = !_visible),
            icon: Icon(_visible ? Icons.visibility : Icons.visibility_off),
          ),
        ],
      ),
    );
  }
}

class WalletSearchField extends StatelessWidget {
  const WalletSearchField({
    required this.controller,
    this.placeholder = '',
    this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final String placeholder;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        maxLines: 1,
        decoration: InputDecoration(
          hintText: placeholder,
          fillColor: AppColors.searchField,
          prefixIcon: const Icon(Icons.search, color: Colors.grey),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    onPressed: () {
                      controller.clear();
                      onChanged?.call('');
                    },
                    icon: const Icon(Icons.close, color: Colors.grey),
                  ),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}

class WalletSelectField<T> extends StatelessWidget {
  const WalletSelectField({
    required this.label,
    required this.value,
    required this.options,
    required this.format,
    this.placeholder = '',
    this.disabled = false,
    this.onChanged,
    super.key,
  });

  final String label;
  final T value;
  final List<T> options;
  final String Function(T value) format;
  final String placeholder;
  final bool disabled;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        DropdownButtonFormField<T>(
          initialValue: value,
          isExpanded: true,
          hint: Text(placeholder),
          items: options
              .map(
                (option) => DropdownMenuItem<T>(
                  value: option,
                  child: Text(format(option)),
                ),
              )
              .toList(growable: false),
          onChanged: disabled
              ? null
              : (next) {
                  if (next != null) onChanged?.call(next);
                },
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}
