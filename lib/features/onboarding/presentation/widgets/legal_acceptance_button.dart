import 'package:qwold/shared/widgets/wallet_buttons.dart';
import 'package:flutter/material.dart';

class LegalAcceptanceButton extends StatelessWidget {
  const LegalAcceptanceButton({
    required this.label,
    required this.onPressed,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) =>
      WalletBottomAction(label: label, onPressed: onPressed, monochrome: true);
}
