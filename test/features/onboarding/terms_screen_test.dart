import 'dart:io';

import 'package:qwold/features/onboarding/presentation/legal_consent_screen.dart';
import 'package:qwold/features/onboarding/presentation/terms_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('allows bundled legal document URLs on iOS and Android', () {
    expect(
      isBundledLegalDocumentUrl(
        'file:///App/Frameworks/App.framework/flutter_assets/assets/legal/privacy_policy.html',
      ),
      isTrue,
    );
    expect(
      isBundledLegalDocumentUrl(
        'file:///android_asset/flutter_assets/assets/legal/privacy_policy.html',
      ),
      isTrue,
    );
    expect(isBundledLegalDocumentUrl('about:blank'), isTrue);
  });

  test('blocks external navigation from legal documents', () {
    expect(isBundledLegalDocumentUrl('mailto:hxsafe@hxsafe.cn'), isFalse);
    expect(isBundledLegalDocumentUrl('https://example.com/terms'), isFalse);
    expect(isBundledLegalDocumentUrl('file:///tmp/untrusted.html'), isFalse);
  });

  test('parses all terms and privacy text into native content blocks', () {
    final terms = legalDocumentTextBlocks(
      File('assets/legal/terms_of_service.html').readAsStringSync(),
    );
    final privacy = legalDocumentTextBlocks(
      File('assets/legal/privacy_policy.html').readAsStringSync(),
    );

    expect(terms, contains('Qwold Terms of Service'));
    expect(terms, contains('Section 19 - Contact Information'));
    expect(terms.any((text) => text.contains('service@hxsafe.cn')), isTrue);
    expect(privacy, contains('Qwold Privacy Policy'));
    expect(privacy, contains('11. Contact Us'));
    expect(privacy.any((text) => text.contains('hxsafe@hxsafe.cn')), isTrue);
  });
}
