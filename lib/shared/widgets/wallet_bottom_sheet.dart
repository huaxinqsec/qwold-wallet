import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:qwold/shared/widgets/wallet_form_fields.dart';
import 'package:flutter/material.dart';

Future<T?> showWalletBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: builder,
  );
}

class WalletBottomSheetFrame extends StatelessWidget {
  const WalletBottomSheetFrame({
    required this.title,
    required this.child,
    this.onClose,
    this.padding = const EdgeInsets.all(16),
    super.key,
  });

  final String title;
  final Widget child;
  final VoidCallback? onClose;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        color: assetScoped(context)
            ? assetColor(context, 0xFF181818)
            : AppColors.background,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: padding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 24),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        key: const Key('walletSheetCloseButton'),
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(
                          width: 24,
                          height: 24,
                        ),
                        style: IconButton.styleFrom(
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: onClose ?? Navigator.of(context).pop,
                        icon: const Icon(Icons.close, size: 24),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 25),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

Future<String?> showWalletTextInputSheet({
  required BuildContext context,
  required String title,
  required String continueLabel,
  String label = '',
  String placeholder = '',
  String initialValue = '',
  String error = '',
  int maxLength = 25,
}) {
  return showWalletBottomSheet<String>(
    context: context,
    builder: (sheetContext) => _WalletTextInputSheet(
      title: title,
      label: label,
      placeholder: placeholder,
      initialValue: initialValue,
      error: error,
      maxLength: maxLength,
      continueLabel: continueLabel,
    ),
  );
}

Future<String?> showWalletPasswordSheet({
  required BuildContext context,
  required String title,
  required String placeholder,
  required String continueLabel,
  String error = '',
}) {
  return showWalletBottomSheet<String>(
    context: context,
    builder: (_) => _WalletPasswordSheet(
      title: title,
      placeholder: placeholder,
      continueLabel: continueLabel,
      error: error,
    ),
  );
}

class _WalletPasswordSheet extends StatefulWidget {
  const _WalletPasswordSheet({
    required this.title,
    required this.placeholder,
    required this.continueLabel,
    required this.error,
  });

  final String title;
  final String placeholder;
  final String continueLabel;
  final String error;

  @override
  State<_WalletPasswordSheet> createState() => _WalletPasswordSheetState();
}

class _WalletPasswordSheetState extends State<_WalletPasswordSheet> {
  final _controller = TextEditingController();
  late String _error = widget.error;

  bool get _enabled => _controller.text.length > 5;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_refresh);
  }

  void _refresh() => setState(() => _error = '');

  @override
  void dispose() {
    _controller.removeListener(_refresh);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WalletBottomSheetFrame(
      title: widget.title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          WalletFormPasswordField(
            key: const Key('walletPasswordSheetField'),
            controller: _controller,
            placeholder: widget.placeholder,
            error: _error,
            showClear: true,
            autofocus: true,
            onSubmitted: (_) => _submit(),
          ),
          WalletBottomAction(
            key: const Key('walletPasswordSheetContinue'),
            label: widget.continueLabel,
            onPressed: _enabled ? _submit : null,
          ),
        ],
      ),
    );
  }

  void _submit() {
    if (_enabled) Navigator.of(context).pop(_controller.text);
  }
}

class _WalletTextInputSheet extends StatefulWidget {
  const _WalletTextInputSheet({
    required this.title,
    required this.label,
    required this.placeholder,
    required this.initialValue,
    required this.error,
    required this.maxLength,
    required this.continueLabel,
  });

  final String title;
  final String label;
  final String placeholder;
  final String initialValue;
  final String error;
  final int maxLength;
  final String continueLabel;

  @override
  State<_WalletTextInputSheet> createState() => _WalletTextInputSheetState();
}

class _WalletTextInputSheetState extends State<_WalletTextInputSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  )..addListener(_refresh);

  bool get _enabled =>
      _controller.text.isNotEmpty &&
      _controller.text.length <= widget.maxLength;

  void _refresh() => setState(() {});

  @override
  void dispose() {
    _controller.removeListener(_refresh);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WalletBottomSheetFrame(
      title: widget.title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          WalletFormTextField(
            controller: _controller,
            label: widget.label,
            placeholder: widget.placeholder,
            error: widget.error,
            maxLength: widget.maxLength,
            autofocus: true,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 12),
          WalletBottomAction(
            label: widget.continueLabel,
            onPressed: _enabled ? _submit : null,
          ),
        ],
      ),
    );
  }

  void _submit() {
    if (_enabled) Navigator.of(context).pop(_controller.text);
  }
}

Future<T?> showWalletSelectionSheet<T>({
  required BuildContext context,
  required String title,
  required List<T> options,
  required T selected,
  required String Function(T value) labelBuilder,
}) {
  return showWalletBottomSheet<T>(
    context: context,
    builder: (sheetContext) => WalletBottomSheetFrame(
      title: title,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * .65,
        ),
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: options.length,
          separatorBuilder: (_, _) =>
              const Divider(height: 1, indent: 15, endIndent: 15),
          itemBuilder: (context, index) {
            final option = options[index];
            return InkWell(
              onTap: () => Navigator.of(context).pop(option),
              child: SizedBox(
                height: 50,
                child: Row(
                  children: [
                    const SizedBox(width: 15),
                    Expanded(
                      child: Text(
                        labelBuilder(option),
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    Checkbox(
                      value: option == selected,
                      onChanged: (_) => Navigator.of(context).pop(option),
                      fillColor: WidgetStateProperty.resolveWith((states) {
                        if (states.contains(WidgetState.selected)) {
                          return AppColors.primary;
                        }
                        return const Color(0xFFE3E3E3);
                      }),
                      side: BorderSide.none,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}
