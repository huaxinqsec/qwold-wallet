import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

enum PlaceholderFeature { createWallet, recoverWallet }

class FeaturePlaceholderScreen extends StatelessWidget {
  const FeaturePlaceholderScreen({required this.kind, super.key});

  final PlaceholderFeature kind;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final title = switch (kind) {
      PlaceholderFeature.createWallet => strings.createWallet,
      PlaceholderFeature.recoverWallet => strings.recoverWallet,
    };

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Image.asset(
          'assets/native_wallet/hqwallet_logo.png',
          width: 112,
          height: 112,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
}
