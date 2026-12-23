import 'package:flutter/material.dart';

import 'legal_consent_screen.dart';

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const LegalConsentScreen(initialDocument: LegalDocument.privacy);
}
