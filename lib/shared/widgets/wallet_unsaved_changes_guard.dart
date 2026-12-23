import 'package:flutter/material.dart';

class WalletUnsavedChangesGuard extends StatefulWidget {
  const WalletUnsavedChangesGuard({
    required this.modified,
    required this.onConfirmExit,
    required this.dialogTitle,
    required this.dialogMessage,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.child,
    super.key,
  });

  final bool modified;
  final VoidCallback onConfirmExit;
  final String dialogTitle;
  final String dialogMessage;
  final String confirmLabel;
  final String cancelLabel;
  final Widget child;

  @override
  State<WalletUnsavedChangesGuard> createState() =>
      _WalletUnsavedChangesGuardState();
}

class _WalletUnsavedChangesGuardState extends State<WalletUnsavedChangesGuard> {
  bool _dialogOpen = false;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.modified,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.modified) _showDialog();
      },
      child: widget.child,
    );
  }

  Future<void> _showDialog() async {
    if (_dialogOpen) return;
    _dialogOpen = true;
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(widget.dialogTitle),
        content: Text(widget.dialogMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(widget.cancelLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              widget.confirmLabel,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    _dialogOpen = false;
    if (shouldExit == true) widget.onConfirmExit();
  }
}
