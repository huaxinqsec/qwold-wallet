import 'dart:async';

import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'explore_screen.dart';
import 'settings_screen.dart';
import 'swap_screen.dart';
import 'transaction_history_screen.dart';
import 'wallet_assets_screen.dart';

class WalletShellScreen extends ConsumerStatefulWidget {
  const WalletShellScreen({this.submittedSignal, super.key});

  final Object? submittedSignal;

  @override
  ConsumerState<WalletShellScreen> createState() => _WalletShellScreenState();
}

class _WalletShellScreenState extends ConsumerState<WalletShellScreen> {
  int _index = 0;
  int _historyRefreshSignal = 0;
  Timer? _bannerTimer;
  bool _showBanner = false;
  bool _bannerDismissing = false;
  bool _forceNetworkRefresh = false;

  @override
  void initState() {
    super.initState();
    if (widget.submittedSignal != null) _scheduleSubmittedBanner();
    ref.listenManual<WalletNetwork>(walletNetworkProvider, (previous, next) {
      if (previous == null || previous == next || !mounted) return;
      setState(() {
        _index = 0;
        _historyRefreshSignal++;
        _forceNetworkRefresh = true;
      });
    });
  }

  @override
  void didUpdateWidget(covariant WalletShellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.submittedSignal != null &&
        widget.submittedSignal != oldWidget.submittedSignal) {
      _index = 0;
      _scheduleSubmittedBanner();
    }
  }

  void _scheduleSubmittedBanner() {
    _bannerTimer?.cancel();
    _showBanner = false;
    _bannerDismissing = false;
    _bannerTimer = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() => _showBanner = true);
      _bannerTimer = Timer(const Duration(milliseconds: 5600), _dismissBanner);
    });
  }

  void _dismissBanner() {
    if (!mounted || _bannerDismissing) return;
    _bannerTimer?.cancel();
    setState(() => _bannerDismissing = true);
    _bannerTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _showBanner = false);
    });
  }

  void _viewTransactions() {
    _selectTab(1);
    _dismissBanner();
  }

  void _selectTab(int index) {
    setState(() {
      _index = index;
      if (index == 1) _historyRefreshSignal++;
    });
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    super.dispose();
  }

  bool get _darkChrome => ref.watch(appThemeProvider) == AppThemeChoice.dark;

  bool get _darkStatusBar => ref.watch(appThemeProvider) == AppThemeChoice.dark;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: _darkStatusBar
          ? Brightness.light
          : Brightness.dark,
      statusBarBrightness: _darkStatusBar ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: _darkChrome
          ? const Color(0xFF0B0B0B)
          : const Color(0xFFF4F4F4),
      systemNavigationBarIconBrightness: _darkChrome
          ? Brightness.light
          : Brightness.dark,
    ),
    child: Scaffold(
      backgroundColor: _darkChrome
          ? const Color(0xFF0B0B0B)
          : const Color(0xFFF4F4F4),
      extendBodyBehindAppBar: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          IndexedStack(
            index: _index,
            children: [
              WalletAssetsScreen(
                key: ValueKey(
                  'assets-${ref.watch(walletNetworkProvider).name}',
                ),
                forceNetworkRefresh: _forceNetworkRefresh,
                skipInitialRefresh:
                    widget.submittedSignal != null && !_forceNetworkRefresh,
              ),
              TransactionHistoryScreen(
                key: ValueKey(
                  'history-${ref.watch(walletNetworkProvider).name}',
                ),
                refreshSignal: _historyRefreshSignal,
              ),
              SwapScreen(
                key: ValueKey('swap-${ref.watch(walletNetworkProvider).name}'),
                onBack: () => _selectTab(4),
              ),
              const SettingsScreen(),
              ExploreScreen(onOpenSwap: () => _selectTab(2)),
            ],
          ),
          if (_showBanner)
            Positioned(
              top: MediaQuery.paddingOf(context).top + 2,
              left: 24,
              right: 24,
              child: _SubmittedBanner(
                dismissing: _bannerDismissing,
                onView: _viewTransactions,
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: defaultTargetPlatform == TargetPlatform.iOS
            ? EdgeInsets.zero
            : const EdgeInsets.only(bottom: 10),
        child: Container(
          key: const Key('wallet-bottom-navigation'),
          height: 62,
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: _darkChrome ? const Color(0xFF111111) : Colors.white,
            border: Border.all(
              color: _darkChrome
                  ? const Color(0xFF292929)
                  : const Color(0xFFE3E3E3),
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: _darkChrome
                ? const []
                : const [
                    BoxShadow(
                      color: Color(0x0A000000),
                      blurRadius: 16,
                      offset: Offset(0, 4),
                    ),
                  ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavItem(
                'nav_assets_${_index == 0 ? 'active' : 'inactive'}.svg',
                onTap: () => _selectTab(0),
                monochrome: _darkChrome,
                selected: _index == 0,
                semanticLabel: walletText(
                  context,
                  zh: '资产',
                  en: 'Assets',
                  zhTw: '資產',
                ),
              ),
              _NavItem(
                'nav_history_${_index == 1 ? 'active' : 'inactive'}.svg',
                onTap: () => _selectTab(1),
                monochrome: _darkChrome,
                selected: _index == 1,
                semanticLabel: walletText(
                  context,
                  zh: '记录',
                  en: 'History',
                  zhTw: '記錄',
                ),
              ),
              _NavItem(
                'nav_explore_${_index == 2 || _index == 4 ? 'active' : 'inactive'}.svg',
                onTap: () => _selectTab(4),
                monochrome: _darkChrome,
                selected: _index == 2 || _index == 4,
                semanticLabel: walletText(
                  context,
                  zh: '探索',
                  en: 'Explore',
                  zhTw: '探索',
                ),
              ),
              _NavItem(
                'nav_settings_${_index == 3 ? 'active' : 'inactive'}.svg',
                onTap: () => _selectTab(3),
                monochrome: _darkChrome,
                selected: _index == 3,
                semanticLabel: walletText(
                  context,
                  zh: '设置',
                  en: 'Settings',
                  zhTw: '設定',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _SubmittedBanner extends ConsumerWidget {
  const _SubmittedBanner({required this.dismissing, required this.onView});

  final bool dismissing;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final light = ref.watch(appThemeProvider) == AppThemeChoice.light;
    Color color(int dark) => recoveryColorValue(light, dark);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: dismissing ? 0 : 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.decelerate,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, -8 * (1 - value)),
          child: child,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: Container(
          key: const Key('transaction-submitted-banner'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: color(0xFF181818),
            border: Border.all(color: color(0xFF292929)),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: color(0xFF111111),
                  border: Border.all(color: color(0xFF292929)),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check_rounded,
                  color: color(0xFFF5F5F5),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      walletText(
                        context,
                        zh: '交易已提交',
                        en: 'Transaction submitted',
                        zhTw: '交易已提交',
                      ),
                      style: TextStyle(
                        color: color(0xFFF5F5F5),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      walletText(
                        context,
                        zh: '正在更新资产和交易记录',
                        en: 'Updating assets and transaction history',
                        zhTw: '正在更新資產和交易記錄',
                      ),
                      style: TextStyle(
                        color: color(0xFFA4A4A4),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              TextButton(
                onPressed: onView,
                style: TextButton.styleFrom(
                  foregroundColor: color(0xFFF5F5F5),
                  backgroundColor: light
                      ? const Color(0xFFF0F0F0)
                      : const Color(0xFF1A1A1A),
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  side: BorderSide(color: color(0xFF222222)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                child: Text(
                  walletText(context, zh: '查看', en: 'View', zhTw: '查看'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem(
    this.icon, {
    this.onTap,
    this.semanticLabel,
    this.monochrome = false,
    this.selected = false,
  });
  final String icon;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool monochrome;
  final bool selected;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      label: semanticLabel,
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: selected
                  ? monochrome
                        ? const Color(0xFF343434)
                        : const Color(0xFFF0F0F0)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              border: selected
                  ? Border.all(
                      color: monochrome
                          ? const Color(0xFF454545)
                          : const Color(0xFFBDBDBD),
                    )
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: SizedBox.square(
                dimension: 38,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SvgPicture.asset(
                      selected
                          ? 'assets/native_wallet/${icon.replaceFirst('_active.svg', '_inactive.svg')}'
                          : 'assets/native_wallet/$icon',
                      colorFilter: ColorFilter.mode(
                        monochrome
                            ? selected
                                  ? const Color(0xFFF5F5F5)
                                  : const Color(0xFF626262)
                            : selected
                            ? const Color(0xFF000000)
                            : const Color(0xFF525252),
                        BlendMode.srcIn,
                      ),
                    ),
                    if (selected)
                      Opacity(
                        opacity: 0,
                        child: SvgPicture.asset('assets/native_wallet/$icon'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
