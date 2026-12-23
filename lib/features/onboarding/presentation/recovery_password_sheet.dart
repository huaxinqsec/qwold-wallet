import 'package:qwold/features/onboarding/domain/wallet_setup_flow.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/material.dart';

import 'recovery_password_fields.dart';

/// Both setup flows share validation, secret lifetime and keyboard behavior.
Future<bool> showRecoveryPasswordSheet({
  required BuildContext context,
  required Future<void> Function(String) onConfirm,
}) => _showWalletSetupPasswordSheet(
  context: context,
  onConfirm: onConfirm,
  creation: false,
);

Future<bool> showCreationPasswordSheet({
  required BuildContext context,
  required Future<void> Function(String) onConfirm,
}) => _showWalletSetupPasswordSheet(
  context: context,
  onConfirm: onConfirm,
  creation: true,
);

Future<bool> _showWalletSetupPasswordSheet({
  required BuildContext context,
  required Future<void> Function(String) onConfirm,
  required bool creation,
}) async {
  ModalRoute<dynamic>? sheetRoute;
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0xB3000000),
    builder: (context) {
      sheetRoute = ModalRoute.of(context);
      return recoveryModalTheme(
        context,
        _WalletSetupPasswordSheet(onConfirm: onConfirm, creation: creation),
      );
    },
  );
  // Wait until the closing sheet has left the overlay before opening NFC.
  await sheetRoute?.completed;
  return saved == true;
}

class _WalletSetupPasswordSheet extends StatefulWidget {
  const _WalletSetupPasswordSheet({
    required this.onConfirm,
    required this.creation,
  });

  final bool creation;

  final Future<void> Function(String) onConfirm;

  @override
  State<_WalletSetupPasswordSheet> createState() =>
      _WalletSetupPasswordSheetState();
}

class _WalletSetupPasswordSheetState extends State<_WalletSetupPasswordSheet> {
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _submitting = false;
  bool _failed = false;

  bool get _valid =>
      WalletPinPolicy.isValid(_password.text) &&
      _password.text == _confirmation.text;

  @override
  void initState() {
    super.initState();
    _password.addListener(_refresh);
    _confirmation.addListener(_refresh);
  }

  void _refresh() => setState(() => _failed = false);

  @override
  void dispose() {
    _password.removeListener(_refresh);
    _confirmation.removeListener(_refresh);
    _password.clear();
    _confirmation.clear();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !_valid) return;
    setState(() {
      _submitting = true;
      _failed = false;
    });
    try {
      await widget.onConfirm(_password.text);
      if (mounted) {
        FocusScope.of(context).unfocus();
        Navigator.of(context).pop(true);
      }
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final media = MediaQuery.of(context);
    return PopScope(
      canPop: !_submitting,
      child: LayoutBuilder(
        builder: (context, constraints) => Padding(
          padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: (constraints.maxHeight - media.viewInsets.bottom - 16)
                  .clamp(0.0, constraints.maxHeight),
            ),
            child: Container(
              key: Key(
                widget.creation
                    ? 'creationPasswordSheet'
                    : 'recoveryPasswordSheet',
              ),
              decoration: BoxDecoration(
                color: recoveryColor(context, 0xFF181818),
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                border: Border(
                  top: BorderSide(color: recoveryColor(context, 0xFF292929)),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 12, 16),
                    child: Row(
                      children: [
                        Icon(
                          Icons.lock_outline,
                          color: recoveryColor(context, 0xFFA4A4A4),
                          size: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            widget.creation
                                ? strings.createPagePinTitle
                                : strings.recoveryPhasePassword,
                            style: TextStyle(
                              color: recoveryColor(context, 0xFFF5F5F5),
                              fontSize: 22,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          key: Key(
                            widget.creation
                                ? 'closeCreationPasswordSheet'
                                : 'closeRecoveryPasswordSheet',
                          ),
                          tooltip: MaterialLocalizations.of(context)
                              .closeButtonTooltip,
                          onPressed: _submitting
                              ? null
                              : () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close, size: 22),
                          color: recoveryColor(context, 0xFFA4A4A4),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          RecoveryPasswordFields(
                            password: _password,
                            confirmation: _confirmation,
                            enabled: !_submitting,
                            note: widget.creation
                                ? strings.creationPasswordNote
                                : null,
                            onSubmitted: _valid ? _submit : null,
                          ),
                          if (_failed)
                            Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  widget.creation
                                      ? strings.creationPasswordFailed
                                      : strings.recoveryActionFailed,
                                  key: Key(
                                    widget.creation
                                        ? 'creationPasswordIssue'
                                        : 'recoveryPasswordIssue',
                                  ),
                                  style: TextStyle(
                                    color: recoveryColor(context, 0xFFA4A4A4),
                                    fontSize: 13,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      24,
                      16,
                      24,
                      24 + media.padding.bottom,
                    ),
                    child: FilledButton(
                      key: Key(
                        widget.creation
                            ? 'confirmPinButton'
                            : 'enterRecoveryPinButton',
                      ),
                      onPressed: _valid && !_submitting ? _submit : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: recoveryColor(context, 0xFF1A1A1A),
                        foregroundColor: recoveryLight(context)
                            ? Colors.white
                            : recoveryColor(context, 0xFFF5F5F5),
                        disabledBackgroundColor: recoveryColor(
                          context,
                          0xFF111111,
                        ),
                        disabledForegroundColor: recoveryColor(
                          context,
                          0xFF626262,
                        ),
                        minimumSize: const Size.fromHeight(52),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 16,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: recoveryColor(context, 0xFF292929),
                          ),
                        ),
                      ),
                      child: _submitting
                          ? SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(
                                color: recoveryLight(context)
                                    ? Colors.white
                                    : recoveryColor(context, 0xFFA4A4A4),
                                strokeWidth: 1.5,
                              ),
                            )
                          : Text(
                              widget.creation
                                  ? strings.creationPasswordAction
                                  : strings.recoveryPasswordAction,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 15,
                                height: 1.3,
                                fontWeight: FontWeight.w600,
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
  }
}
