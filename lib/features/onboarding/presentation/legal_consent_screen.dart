import 'dart:async';

import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/core/data/preferences/app_preferences.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'widgets/legal_acceptance_button.dart';

const _legalBackground = Color(0xFF0B0B0B);
const _legalBorder = Color(0xFF292929);
const _legalPrimary = Color(0xFFF5F5F5);
const _legalSecondary = Color(0xFFA4A4A4);

enum LegalDocument { terms, privacy }

class LegalConsentScreen extends ConsumerStatefulWidget {
  const LegalConsentScreen({
    this.initialDocument = LegalDocument.terms,
    super.key,
  });

  final LegalDocument initialDocument;

  @override
  ConsumerState<LegalConsentScreen> createState() => _LegalConsentScreenState();
}

class _LegalConsentScreenState extends ConsumerState<LegalConsentScreen> {
  late LegalDocument _document;
  List<_LegalBlock> _content = const [];
  bool _saving = false;
  bool _loading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _document = widget.initialDocument;
    unawaited(_loadDocument());
  }

  String get _asset => switch (_document) {
    LegalDocument.terms => 'assets/legal/terms_of_service.html',
    LegalDocument.privacy => 'assets/legal/privacy_policy.html',
  };

  Future<void> _loadDocument() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadFailed = false;
      });
    }
    try {
      final html = await DefaultAssetBundle.of(context).loadString(_asset);
      final content = _parseLegalDocumentHtml(html);
      if (!mounted) return;
      setState(() {
        _content = content;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final isTerms = _document == LegalDocument.terms;
    final title = isTerms
        ? strings.settingsTermsOfService
        : walletText(context, zh: '隐私政策', en: 'Privacy Policy', zhTw: '隱私政策');
    return Scaffold(
      backgroundColor: _legalBackground,
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 24, 12),
              child: Row(
                children: [
                  IconButton(
                    key: const Key('walletBackButton'),
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: MaterialLocalizations.of(context)
                        .backButtonTooltip,
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: _legalPrimary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isTerms ? 'LEGAL / 01' : 'LEGAL / 02',
                          style: const TextStyle(
                            color: Color(0xFF626262),
                            fontSize: 10,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          title,
                          style: const TextStyle(
                            color: _legalPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.description_outlined,
                    color: Color(0xFF626262),
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, color: Color(0xFF222222)),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (!_loading && !_loadFailed)
                  SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 0, 22, 56),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _content.map(_buildBlock).toList(),
                    ),
                  ),
                if (_loading)
                  const ColoredBox(
                    color: _legalBackground,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (_loadFailed)
                  _LoadFailure(
                    message: isTerms
                        ? walletText(
                            context,
                            zh: '服务条款加载失败，请重试。',
                            en: 'Unable to load the terms of service. Please try again.',
                            zhTw: '服務條款載入失敗，請重試。',
                          )
                        : walletText(
                            context,
                            zh: '隐私政策加载失败，请重试。',
                            en: 'Unable to load the privacy policy. Please try again.',
                            zhTw: '隱私政策載入失敗，請重試。',
                          ),
                    retryLabel: strings.retry,
                    onRetry: _loadDocument,
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: LegalAcceptanceButton(
                key: isTerms ? const Key('acceptTermsButton') : null,
                onPressed: _saving || _loading || _loadFailed ? null : _accept,
                label: strings.acceptAndContinue,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _accept() async {
    setState(() => _saving = true);
    final preferences = ref.read(appPreferencesProvider);
    if (_document == LegalDocument.terms) {
      await preferences.setBool(AppPreferenceKeys.termsAccepted, true);
      if (!mounted) return;
      setState(() {
        _document = LegalDocument.privacy;
        _saving = false;
      });
      await _loadDocument();
      return;
    }
    await preferences.setBool(AppPreferenceKeys.privacyAccepted, true);
    final walletRepository = await ref.read(walletRepositoryProvider.future);
    final hasCurrentWallet = await walletRepository.getCurrent() != null;
    if (mounted) {
      context.go(hasCurrentWallet ? AppRoutes.wallet : AppRoutes.welcome);
    }
  }
}

Widget _buildBlock(_LegalBlock block) {
  if (block.tag == 'div' && block.className == 'eyebrow') {
    return Padding(
      padding: const EdgeInsets.only(top: 36, bottom: 16),
      child: Text(
        block.text,
        style: const TextStyle(
          color: Color(0xFF929292),
          fontSize: 13,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
  final style = switch (block.tag) {
    'h1' => const TextStyle(
      color: _legalPrimary,
      fontSize: 32,
      fontWeight: FontWeight.w600,
    ),
    'h2' => const TextStyle(
      color: Color(0xFFB8B8B8),
      fontSize: 19,
      fontWeight: FontWeight.bold,
    ),
    'h3' => const TextStyle(
      color: Color(0xFFB8B8B8),
      fontSize: 17,
      fontWeight: FontWeight.bold,
    ),
    'li' => const TextStyle(color: _legalSecondary, fontSize: 16, height: 1.72),
    _ => const TextStyle(color: _legalSecondary, fontSize: 16, height: 1.72),
  };
  return Padding(
    padding: EdgeInsets.only(
      top: block.tag.startsWith('h') ? 22 : 0,
      bottom: block.tag == 'h1' ? 12 : 14,
    ),
    child: Text(
      block.tag == 'li' ? '•  ${block.text}' : block.text,
      style: style,
    ),
  );
}

List<_LegalBlock> _parseLegalDocumentHtml(String html) {
  final body =
      RegExp(
        r'<body[^>]*>([\s\S]*?)</body>',
        caseSensitive: false,
      ).firstMatch(html)?.group(1) ??
      html;
  final blocks = <_LegalBlock>[];
  final blockPattern = RegExp(
    r'<(h1|h2|h3|p|li|div)([^>]*)>([\s\S]*?)</\1>',
    caseSensitive: false,
  );
  for (final match in blockPattern.allMatches(body)) {
    final tag = match.group(1)!.toLowerCase();
    final attributes = match.group(2)!;
    final raw = match.group(3)!;
    final text = _decodeHtml(
      raw
          .replaceAll(RegExp(r'<(a|strong)[^>]*>'), '')
          .replaceAll(RegExp(r'</(a|strong)>'), '')
          .replaceAll(RegExp(r'<[^>]+>'), ' '),
    );
    if (text.trim().isEmpty) continue;
    final className = RegExp(
      "class\\s*=\\s*[\\\"']([^\\\"']+)[\\\"']",
      caseSensitive: false,
    ).firstMatch(attributes)?.group(1);
    blocks.add(_LegalBlock(tag: tag, text: text, className: className));
  }
  return blocks;
}

class _LegalBlock {
  const _LegalBlock({required this.tag, required this.text, this.className});

  final String tag;
  final String text;
  final String? className;
}

String _decodeHtml(String value) {
  return value
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

@visibleForTesting
List<String> legalDocumentTextBlocks(String html) =>
    _parseLegalDocumentHtml(html).map((block) => block.text).toList();

class _LoadFailure extends StatelessWidget {
  const _LoadFailure({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _legalBackground,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: _legalPrimary, fontSize: 17),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: onRetry,
                style: OutlinedButton.styleFrom(
                  foregroundColor: _legalPrimary,
                  side: const BorderSide(color: _legalBorder),
                ),
                child: Text(retryLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

bool isLegalDocumentAssetUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  if (url == 'about:blank') return true;
  return uri.scheme == 'file' &&
      uri.path.contains('/flutter_assets/assets/legal/');
}
