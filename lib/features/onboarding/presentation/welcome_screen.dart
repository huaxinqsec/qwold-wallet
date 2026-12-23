import 'package:qwold/app/router/app_router.dart';
import 'package:qwold/core/data/preferences/app_preferences.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/wallet/presentation/reset_card_screen.dart';
import 'package:qwold/features/wallet/presentation/wallet_management_screen.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'hardware_key_visual.dart';

class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: const Color(0xFF0B0B0B),
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0B0B),
        body: SafeArea(
          bottom: false,
          child: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 16,
                    children: [
                      _BrandPill(strings: strings),
                      _LanguageButton(
                        title: strings.selectLanguage,
                        onTap: () => _showLanguageSheet(context),
                      ),
                    ],
                  ),
                  if (ref.watch(walletListProvider).value?.isNotEmpty ==
                      true) ...[
                    const SizedBox(height: 24),
                    OutlinedButton.icon(
                      key: const Key('existingWalletsButton'),
                      onPressed: () => openWalletManagement(context),
                      icon: const Icon(Icons.account_balance_wallet_outlined),
                      label: Text(
                        walletText(
                          context,
                          zh: '使用已有钱包',
                          en: 'Use an existing wallet',
                          zhTw: '使用現有錢包',
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 32),
                  _TechHero(
                    strings: strings,
                    visualHeight:
                        (MediaQuery.sizeOf(context).height -
                                MediaQuery.paddingOf(context).vertical -
                                550)
                            .clamp(48.0, 176.0),
                  ),
                  const SizedBox(height: 36),
                  _PrimaryAction(
                    key: const Key('createWalletButton'),
                    title: strings.welcomeCreateTitle,
                    onTap: () => context.push(AppRoutes.createWallet),
                  ),
                  const SizedBox(height: 16),
                  _SecondaryAction(
                    key: const Key('recoverWalletButton'),
                    icon: Icons.history,
                    title: strings.welcomeRecoverTitle,
                    description: strings.welcomeRecoverDescription,
                    onTap: () => context.go(AppRoutes.recoverWallet),
                  ),
                  const SizedBox(height: 12),
                  _SecondaryAction(
                    key: const Key('replaceWalletCardButton'),
                    icon: Icons.credit_card,
                    title: strings.welcomeReplaceTitle,
                    description: strings.welcomeReplaceDescription,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ResetCardScreen(),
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

  Future<void> _showLanguageSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xCC000000),
      isScrollControlled: true,
      builder: (context) => const _LanguageSheet(),
    );
  }
}

class _TechHero extends StatelessWidget {
  const _TechHero({required this.strings, required this.visualHeight});

  final AppLocalizations strings;
  final double visualHeight;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'SECURE ELEMENT / 03',
        style: TextStyle(
          color: Color(0xFFA4A4A4),
          fontSize: 10,
          fontWeight: FontWeight.w500,
          letterSpacing: 2,
        ),
      ),
      const SizedBox(height: 10),
      const Text(
        'HARDWARE-BOUND KEY',
        style: TextStyle(
          color: Color(0xFFF5F5F5),
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: 1,
        ),
      ),
      const SizedBox(height: 12),
      SizedBox(height: visualHeight, child: const HardwareKeyVisual()),
      const SizedBox(height: 12),
      const Divider(height: 1, color: Color(0xFF292929)),
      const SizedBox(height: 12),
      _SecurityPill(strings: strings),
    ],
  );
}

class _LanguageButton extends StatelessWidget {
  const _LanguageButton({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    key: const Key('welcomeLanguageButton'),
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 52, minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.only(left: 8, right: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.language, color: Color(0xFFA4A4A4), size: 19),
              const SizedBox(width: 6),
              Text(
                title,
                style: const TextStyle(
                  color: Color(0xFFA4A4A4),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 2),
              const Icon(
                Icons.keyboard_arrow_down,
                color: Color(0xFF626262),
                size: 18,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _LanguageSheet extends ConsumerWidget {
  const _LanguageSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = _languageCode(
      ref.watch(localeControllerProvider) ?? Localizations.localeOf(context),
    );
    final strings = AppLocalizations.of(context);
    return Material(
      key: const Key('welcomeLanguageSheet'),
      color: const Color(0xFF111111),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        side: BorderSide(color: Color(0xFF292929)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFF626262),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1A1A),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: const Color(0xFF292929)),
                      ),
                      child: const Icon(
                        Icons.language,
                        color: Color(0xFFF5F5F5),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'LANGUAGE',
                            style: TextStyle(
                              color: Color(0xFF626262),
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.5,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            strings.selectLanguage,
                            style: const TextStyle(
                              color: Color(0xFFF5F5F5),
                              fontSize: 20,
                              height: 1.1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('welcomeLanguageCloseButton'),
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: MaterialLocalizations.of(context)
                          .closeButtonLabel,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                      icon: const Icon(
                        Icons.close,
                        color: Color(0xFFA4A4A4),
                        size: 21,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Divider(height: 1, color: Color(0xFF292929)),
                const SizedBox(height: 14),
                ...[
                  ('en', 'EN', 'English'),
                  ('zh', '简', '简体中文'),
                  ('zh-TW', '繁', '繁體中文'),
                ].map(
                  (option) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _LanguageOption(
                      code: option.$1,
                      badge: option.$2,
                      label: option.$3,
                      selected: selected == option.$1,
                      onTap: () => _selectLanguage(context, ref, option.$1),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _selectLanguage(
    BuildContext context,
    WidgetRef ref,
    String language,
  ) async {
    ref
        .read(localeControllerProvider.notifier)
        .select(LocaleController.localeForLanguage(language));
    final preferences = ref.read(appPreferencesProvider);
    await preferences.setString(AppPreferenceKeys.selectedLanguage, language);
    await preferences.setString(
      AppPreferenceKeys.languageSource,
      AppPreferenceKeys.languageSourceUser,
    );
    if (context.mounted) Navigator.of(context).pop();
  }

  static String _languageCode(Locale locale) => switch (locale.countryCode) {
    'TW' => 'zh-TW',
    _ when locale.languageCode == 'zh' => 'zh',
    _ => 'en',
  };
}

class _LanguageOption extends StatelessWidget {
  const _LanguageOption({
    required this.code,
    required this.badge,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String code;
  final String badge;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    inMutuallyExclusiveGroup: true,
    child: Material(
      key: Key('welcomeLanguageOption-$code'),
      color: selected ? const Color(0xFF292929) : const Color(0xFF1A1A1A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? const Color(0xFFA4A4A4) : const Color(0xFF292929),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFFF5F5F5)
                        : const Color(0xFF222222),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: selected
                          ? const Color(0xFFF5F5F5)
                          : const Color(0xFF333333),
                    ),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      color: selected
                          ? const Color(0xFF0B0B0B)
                          : const Color(0xFFA4A4A4),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .5,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: const Color(0xFFF5F5F5),
                      fontSize: 16,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFFF5F5F5)
                        : Colors.transparent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? const Color(0xFFF5F5F5)
                          : const Color(0xFF626262),
                    ),
                  ),
                  child: selected
                      ? const Icon(
                          Icons.check,
                          color: Color(0xFF0B0B0B),
                          size: 15,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _BrandPill extends StatelessWidget {
  const _BrandPill({required this.strings});
  final AppLocalizations strings;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 54,
    child: Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ColorFiltered(
            colorFilter: const ColorFilter.mode(
              Color(0xFFF5F5F5),
              BlendMode.srcIn,
            ),
            child: Image.asset(
              'assets/native_wallet/hqwallet_logo.png',
              width: 52,
              height: 42,
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(width: 10),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.welcomeBrandName,
                style: const TextStyle(
                  color: Color(0xFFF5F5F5),
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                strings.welcomeBrandEnglish,
                style: const TextStyle(color: Color(0xFF626262), fontSize: 10),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _SecurityPill extends StatelessWidget {
  const _SecurityPill({required this.strings});
  final AppLocalizations strings;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        const _WelcomeVectorIcon(type: _WelcomeIconType.shield, size: 19),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            strings.welcomeSecurityNote,
            style: const TextStyle(
              color: Color(0xFFA4A4A4),
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    ),
  );
}

class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({required this.title, required this.onTap, super.key});
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    child: Material(
      color: const Color(0xFF1A1A1A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFF3A3A3A)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const _WelcomeVectorIcon(type: _WelcomeIconType.create, size: 24),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFF5F5F5),
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SecondaryAction extends StatelessWidget {
  const _SecondaryAction({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
    super.key,
  });
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 66,
        child: Padding(
          padding: EdgeInsets.zero,
          child: Row(
            children: [
              _WelcomeVectorIcon(
                type: icon == Icons.history
                    ? _WelcomeIconType.recover
                    : _WelcomeIconType.replace,
                size: 24,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFF5F5F5),
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF626262),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const _WelcomeVectorIcon(
                type: _WelcomeIconType.chevron,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

enum _WelcomeIconType { create, recover, replace, chevron, shield }

class _WelcomeVectorIcon extends StatelessWidget {
  const _WelcomeVectorIcon({required this.type, required this.size});

  final _WelcomeIconType type;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _WelcomeIconPainter(type));
}

class _WelcomeIconPainter extends CustomPainter {
  const _WelcomeIconPainter(this.type);

  final _WelcomeIconType type;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = switch (type) {
        _WelcomeIconType.create => Colors.white,
        _WelcomeIconType.shield => const Color(0xFFF5F5F5),
        _WelcomeIconType.chevron => const Color(0xFFA4A4A4),
        _ => const Color(0xFFA4A4A4),
      }
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (type) {
      case _WelcomeIconType.create:
        _drawShield(canvas, paint);
        canvas.drawLine(const Offset(12, 8), const Offset(12, 14), paint);
        canvas.drawLine(const Offset(9, 11), const Offset(15, 11), paint);
      case _WelcomeIconType.shield:
        _drawShield(canvas, paint);
        final check = Path()
          ..moveTo(8.8, 12)
          ..lineTo(10.8, 14)
          ..lineTo(15.3, 9.5);
        canvas.drawPath(check, paint);
      case _WelcomeIconType.recover:
        final arrow = Path()
          ..moveTo(4, 8)
          ..lineTo(4, 13)
          ..lineTo(9, 13);
        canvas.drawPath(arrow, paint);
        final historyArc = Path()
          ..moveTo(5.7, 16.5)
          ..cubicTo(8.25, 20.08, 13.22, 21.02, 16.9, 18.57)
          ..cubicTo(20.58, 16.12, 21.57, 11.15, 19.12, 7.47)
          ..cubicTo(16.67, 3.79, 11.7, 2.8, 8.02, 5.25)
          ..cubicTo(6.57, 6.22, 5.52, 7.52, 5, 8.8)
          ..lineTo(4, 10);
        canvas.drawPath(historyArc, paint);
        canvas.drawLine(const Offset(12, 8), const Offset(12, 12), paint);
        canvas.drawLine(const Offset(12, 12), const Offset(14.8, 13.7), paint);
      case _WelcomeIconType.replace:
        final card = Path()
          ..moveTo(5.5, 5)
          ..lineTo(15.5, 5)
          ..cubicTo(16.88, 5, 18, 6.12, 18, 7.5)
          ..lineTo(18, 13.5)
          ..cubicTo(18, 14.88, 16.88, 16, 15.5, 16)
          ..lineTo(5.5, 16)
          ..cubicTo(4.12, 16, 3, 14.88, 3, 13.5)
          ..lineTo(3, 7.5)
          ..cubicTo(3, 6.12, 4.12, 5, 5.5, 5)
          ..close();
        canvas.drawPath(card, paint);
        canvas.drawLine(const Offset(3, 9), const Offset(18, 9), paint);
        canvas.drawLine(const Offset(15.5, 19), const Offset(20.5, 19), paint);
        final arrow = Path()
          ..moveTo(18, 16.5)
          ..lineTo(20.5, 19)
          ..lineTo(18, 21.5);
        canvas.drawPath(arrow, paint);
      case _WelcomeIconType.chevron:
        final chevron = Path()
          ..moveTo(9, 5)
          ..lineTo(16, 12)
          ..lineTo(9, 19);
        canvas.drawPath(chevron, paint);
    }
    canvas.restore();
  }

  void _drawShield(Canvas canvas, Paint paint) {
    final shield = Path()
      ..moveTo(12, 3)
      ..lineTo(19, 6)
      ..lineTo(19, 11)
      ..cubicTo(19, 15.6, 16.1, 19.2, 12, 21)
      ..cubicTo(7.9, 19.2, 5, 15.6, 5, 11)
      ..lineTo(5, 6)
      ..close();
    canvas.drawPath(shield, paint);
  }

  @override
  bool shouldRepaint(covariant _WelcomeIconPainter oldDelegate) =>
      oldDelegate.type != type;
}
