import 'dart:async';

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'terms_reader_style.dart';

const termsOfServiceUrl = String.fromEnvironment(
  'TERMS_OF_SERVICE_URL',
  defaultValue: 'https://example.invalid/terms.html',
);

const privacyPolicyUrl = String.fromEnvironment(
  'PRIVACY_POLICY_URL',
  defaultValue: 'https://example.invalid/privacy.html',
);

class _ReaderColors {
  const _ReaderColors(this.dark);
  final bool dark;
  Color get background =>
      dark ? const Color(0xFF0B0B0B) : const Color(0xFFF4F4F4);
  Color get text => dark ? const Color(0xFFB8B8B8) : Colors.black;
  Color get secondary =>
      dark ? const Color(0xFFA4A4A4) : const Color(0xFF525252);
  Color get surface => dark ? const Color(0xFF181818) : Colors.white;
  Color get border => dark ? const Color(0xFF292929) : const Color(0xFFE3E3E3);
  Color get button => dark ? const Color(0xFF1A1A1A) : const Color(0xFF000000);
}

enum _ReaderState { loading, ready, failed }

class TermsOfServiceScreen extends ConsumerStatefulWidget {
  const TermsOfServiceScreen({super.key}) : privacy = false;
  const TermsOfServiceScreen.privacy({super.key}) : privacy = true;

  final bool privacy;

  @override
  ConsumerState<TermsOfServiceScreen> createState() =>
      _TermsOfServiceScreenState();
}

class _TermsOfServiceScreenState extends ConsumerState<TermsOfServiceScreen> {
  _ReaderColors get colors =>
      _ReaderColors(ref.read(appThemeProvider) == AppThemeChoice.dark);
  String get _documentUrl =>
      widget.privacy ? privacyPolicyUrl : termsOfServiceUrl;
  Future<void> _styleQueue = Future.value();

  late final WebViewController _controller;
  _ReaderState _state = _ReaderState.loading;
  Timer? _loadTimeout;
  int _progress = 0;
  int _documentGeneration = 0;
  double _fontSize = 16;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    _startTimeout();
    try {
      await _controller.setBackgroundColor(colors.background);
      await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _controller.setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (!mounted) return;
            _documentGeneration++;
            _startTimeout();
            setState(() {
              _state = _ReaderState.loading;
              _progress = 0;
            });
          },
          onProgress: (progress) {
            if (mounted) setState(() => _progress = progress);
          },
          onPageFinished: (_) => unawaited(_prepareDocument()),
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) _fail();
          },
          onHttpError: (error) {
            if (error.request?.uri == Uri.parse(_documentUrl)) _fail();
          },
        ),
      );
      if (mounted) await _controller.loadRequest(Uri.parse(_documentUrl));
    } catch (_) {
      _fail();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fontSize = MediaQuery.textScalerOf(context).scale(16);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final changed = fontSize != _fontSize || reduceMotion != _reduceMotion;
    _fontSize = fontSize;
    _reduceMotion = reduceMotion;
    if (changed && _state == _ReaderState.ready) {
      unawaited(_prepareDocument());
    }
  }

  Future<void> _prepareDocument() {
    _styleQueue = _styleQueue.then((_) => _applyDocumentStyle());
    return _styleQueue;
  }

  Future<void> _applyDocumentStyle() async {
    if (!mounted || _state == _ReaderState.failed) return;
    final generation = _documentGeneration;
    try {
      await _controller.setBackgroundColor(colors.background);
      await _controller.runJavaScript(
        termsReaderStyle(
          fontSize: _fontSize,
          reduceMotion: _reduceMotion,
          dark: colors.dark,
        ),
      );
      if (!mounted ||
          generation != _documentGeneration ||
          _state == _ReaderState.failed) {
        return;
      }
      _loadTimeout?.cancel();
      setState(() => _state = _ReaderState.ready);
    } catch (_) {
      if (generation == _documentGeneration) _fail();
    }
  }

  void _startTimeout() {
    _loadTimeout?.cancel();
    _loadTimeout = Timer(const Duration(seconds: 30), _fail);
  }

  @override
  void dispose() {
    _loadTimeout?.cancel();
    super.dispose();
  }

  void _fail() {
    _loadTimeout?.cancel();
    if (mounted) setState(() => _state = _ReaderState.failed);
  }

  Future<void> _retry() async {
    _documentGeneration++;
    setState(() {
      _state = _ReaderState.loading;
      _progress = 0;
    });
    // Reconfigure before retrying in case setup itself failed.
    await _initialize();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appThemeProvider);
    ref.listen(appThemeProvider, (previous, next) {
      if (_state == _ReaderState.ready) {
        unawaited(_prepareDocument());
      } else {
        unawaited(_controller.setBackgroundColor(colors.background));
      }
    });
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          (colors.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: colors.background,
                systemNavigationBarIconBrightness: colors.dark
                    ? Brightness.light
                    : Brightness.dark,
              ),
      child: Scaffold(
        backgroundColor: colors.background,
        body: SafeArea(
          child: Column(
            children: [
              WalletTopBar(
                title: walletText(
                  context,
                  zh: widget.privacy ? '隐私政策' : '服务条款',
                  en: widget.privacy ? 'Privacy Policy' : 'Terms of Service',
                  zhTw: widget.privacy ? '隱私政策' : '服務條款',
                ),
                onBack: () => Navigator.of(context).pop(),
                backgroundColor: colors.background,
                titleColor: colors.text,
                navigationIconColor: colors.secondary,
              ),
              Divider(
                height: 1,
                thickness: 1,
                color: colors.dark ? const Color(0xFF222222) : colors.border,
              ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Keep the native view laid out behind an opaque cover until the
                    // document has its current theme reading style, including after reloads.
                    ExcludeSemantics(
                      excluding: _state != _ReaderState.ready,
                      child: IgnorePointer(
                        ignoring: _state != _ReaderState.ready,
                        child: WebViewWidget(controller: _controller),
                      ),
                    ),
                    if (_state != _ReaderState.ready)
                      ColoredBox(
                        color: colors.background,
                        child: _ReaderStatus(
                          colors: colors,
                          privacy: widget.privacy,
                          failed: _state == _ReaderState.failed,
                          progress: _progress,
                          onRetry: () => unawaited(_retry()),
                        ),
                      ),
                    if (_state == _ReaderState.ready && !_reduceMotion)
                      IgnorePointer(
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey(_documentGeneration),
                          tween: Tween(begin: 1, end: 0),
                          duration: const Duration(milliseconds: 200),
                          builder: (context, value, _) => ColoredBox(
                            color: colors.background.withValues(alpha: value),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReaderStatus extends StatelessWidget {
  final _ReaderColors colors;
  const _ReaderStatus({
    required this.colors,
    required this.failed,
    required this.privacy,
    required this.progress,
    required this.onRetry,
  });
  final bool privacy;
  final bool failed;
  final int progress;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border),
            ),
            child: Icon(
              failed ? Icons.wifi_off_rounded : Icons.description_outlined,
              color: colors.secondary,
              size: 26,
            ),
          ),
          const SizedBox(height: 24),
          Semantics(
            liveRegion: true,
            child: Text(
              failed
                  ? walletText(
                      context,
                      zh: privacy ? '暂时无法加载隐私政策' : '暂时无法加载条款',
                      en: privacy
                          ? 'Unable to load the privacy policy'
                          : 'Unable to load the terms',
                      zhTw: privacy ? '暫時無法載入隱私政策' : '暫時無法載入條款',
                    )
                  : walletText(
                      context,
                      zh: privacy ? '正在加载隐私政策' : '正在加载服务条款',
                      en: privacy
                          ? 'Loading privacy policy'
                          : 'Loading terms of service',
                      zhTw: privacy ? '正在載入隱私政策' : '正在載入服務條款',
                    ),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.text,
                fontSize: 17,
                height: 1.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            failed
                ? walletText(
                    context,
                    zh: '请检查网络连接，然后重试。',
                    en: 'Check your connection and try again.',
                    zhTw: '請檢查網路連線，然後重試。',
                  )
                : walletText(
                    context,
                    zh: '正在获取官方最新版本',
                    en: 'Retrieving the latest official document',
                    zhTw: '正在取得官方最新版本',
                  ),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colors.secondary,
              fontSize: 13,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 24),
          if (failed)
            FilledButton.icon(
              key: const Key('termsRetryButton'),
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: colors.button,
                foregroundColor: colors.dark ? colors.text : Colors.white,
                minimumSize: const Size(144, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: Color(0xFF292929)),
                ),
              ),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(
                walletText(context, zh: '重新加载', en: 'Reload', zhTw: '重新載入'),
              ),
            )
          else
            SizedBox(
              width: 144,
              child: LinearProgressIndicator(
                value: progress / 100,
                minHeight: 2,
                color: colors.secondary,
                backgroundColor: colors.border,
              ),
            ),
        ],
      ),
    ),
  );
}
