import 'package:flutter/material.dart';

import 'legal_consent_screen.dart' as legal;

class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context) => const legal.LegalConsentScreen(
    initialDocument: legal.LegalDocument.terms,
  );
}

@visibleForTesting
bool isBundledLegalDocumentUrl(String url) {
  return legal.isLegalDocumentAssetUrl(url);
}
