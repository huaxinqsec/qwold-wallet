import 'package:qwold/core/data/preferences/app_preferences.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class _LanguageColors {
  const _LanguageColors({
    required this.background,
    required this.panel,
    required this.raised,
    required this.line,
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.selected,
    required this.onSelected,
  });
  final Color background, panel, raised, line, primary, secondary, tertiary;
  final Color selected, onSelected;
  static const dark = _LanguageColors(
    background: Color(0xFF0B0B0B),
    panel: Color(0xFF181818),
    raised: Color(0xFF1A1A1A),
    line: Color(0xFF292929),
    primary: Color(0xFFF5F5F5),
    secondary: Color(0xFFA4A4A4),
    tertiary: Color(0xFF626262),
    selected: Color(0xFFF5F5F5),
    onSelected: Color(0xFF0B0B0B),
  );
  static const light = _LanguageColors(
    background: Color(0xFFF4F4F4),
    panel: Color(0xFFFFFFFF),
    raised: Color(0xFFF0F0F0),
    line: Color(0xFFE3E3E3),
    primary: Color(0xFF000000),
    secondary: Color(0xFF525252),
    tertiary: Color(0xFF525252),
    selected: Color(0xFF000000),
    onSelected: Color(0xFFFFFFFF),
  );
}

class LanguageScreen extends ConsumerWidget {
  const LanguageScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = ref.watch(appThemeProvider) == AppThemeChoice.dark;
    final colors = dark ? _LanguageColors.dark : _LanguageColors.light;
    final strings = AppLocalizations.of(context);
    final selected = _languageCode(
      ref.watch(localeControllerProvider) ?? Localizations.localeOf(context),
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: colors.background,
            systemNavigationBarIconBrightness: dark
                ? Brightness.light
                : Brightness.dark,
          ),
      child: WalletPageScaffold(
        backgroundColor: colors.background,
        topBar: WalletTopBar(
          title: strings.language,
          onBack: () => Navigator.of(context).pop(),
          backgroundColor: colors.background,
          titleColor: colors.primary,
          navigationIconColor: colors.secondary,
        ),
        body: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 116),
              children: [
                _IntroPanel(colors: colors, strings: strings),
                const SizedBox(height: 28),
                _SectionLabel(colors: colors, strings: strings),
                const SizedBox(height: 10),
                _LanguagePanel(
                  colors: colors,
                  selected: selected,
                  strings: strings,
                  onSelect: (language) => _select(ref, language),
                ),
              ],
            ),
            IgnorePointer(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: _PrivacyFooter(
                    colors: colors,
                    strings: strings,
                    reduceMotion: reduceMotion,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _select(WidgetRef ref, String language) async {
    final locale = switch (language) {
      'en' => const Locale('en'),
      'zh-TW' => const Locale('zh', 'TW'),
      _ => const Locale('zh'),
    };
    ref.read(localeControllerProvider.notifier).select(locale);
    await ref
        .read(appPreferencesProvider)
        .setString(AppPreferenceKeys.selectedLanguage, language);
    await ref
        .read(appPreferencesProvider)
        .setString(
          AppPreferenceKeys.languageSource,
          AppPreferenceKeys.languageSourceUser,
        );
  }

  static String _languageCode(Locale? locale) => switch (locale?.countryCode) {
    'TW' => 'zh-TW',
    _ when locale?.languageCode == 'en' => 'en',
    _ when locale?.languageCode == 'zh' => 'zh',
    _ => 'en',
  };
}

class _IntroPanel extends StatelessWidget {
  final _LanguageColors colors;
  const _IntroPanel({required this.colors, required this.strings});
  final AppLocalizations strings;
  @override
  Widget build(BuildContext context) => Container(
    key: const Key('languageInfoCard'),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: colors.panel,
      border: Border.all(color: colors.line),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.raised,
            border: Border.all(color: colors.line),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(Icons.language, color: colors.primary, size: 25),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.languagePageChooseTitle,
                style: TextStyle(
                  color: colors.primary,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                strings.languagePageChooseDesc,
                style: TextStyle(
                  color: colors.secondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  final _LanguageColors colors;
  const _SectionLabel({required this.colors, required this.strings});
  final AppLocalizations strings;
  @override
  Widget build(BuildContext context) => Text(
    (strings.language == '语言'
        ? 'OPTIONS'
        : '${strings.language.toUpperCase()} OPTIONS'),
    style: TextStyle(
      color: colors.tertiary,
      fontSize: 11,
      letterSpacing: 1.5,
      fontWeight: FontWeight.w600,
    ),
  );
}

class _LanguagePanel extends StatelessWidget {
  final _LanguageColors colors;
  const _LanguagePanel({
    required this.colors,
    required this.selected,
    required this.strings,
    required this.onSelect,
  });
  final String selected;
  final AppLocalizations strings;
  final ValueChanged<String> onSelect;
  @override
  Widget build(BuildContext context) => Container(
    key: const Key('languageOptionsCard'),
    decoration: BoxDecoration(
      color: colors.panel,
      border: Border.all(color: colors.line),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _LanguageRow(
          colors: colors,
          code: 'en',
          badge: 'EN',
          nativeName: strings.languageOptionEnglish,
          title: strings.languageOptionEnglish,
          selected: selected == 'en',
          onTap: onSelect,
        ),
        _RowDivider(colors: colors),
        _LanguageRow(
          colors: colors,
          code: 'zh',
          badge: '简',
          nativeName: strings.languageOptionSimplifiedChinese,
          title: strings.languageOptionSimplifiedChinese,
          selected: selected == 'zh',
          onTap: onSelect,
        ),
        _RowDivider(colors: colors),
        _LanguageRow(
          colors: colors,
          code: 'zh-TW',
          badge: '繁',
          nativeName: strings.languageOptionTraditionalChinese,
          title: strings.languageOptionTraditionalChinese,
          selected: selected == 'zh-TW',
          onTap: onSelect,
        ),
      ],
    ),
  );
}

class _RowDivider extends StatelessWidget {
  final _LanguageColors colors;
  const _RowDivider({required this.colors});
  @override
  Widget build(BuildContext context) =>
      Divider(height: 1, indent: 20, endIndent: 20, color: colors.line);
}

class _LanguageRow extends StatelessWidget {
  final _LanguageColors colors;
  const _LanguageRow({
    required this.colors,
    required this.code,
    required this.badge,
    required this.nativeName,
    required this.title,
    required this.selected,
    required this.onTap,
  });
  final String code, badge, nativeName, title;
  final bool selected;
  final ValueChanged<String> onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: title,
    child: InkWell(
      key: ValueKey('languageOption-$code'),
      onTap: () => onTap(code),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? colors.selected : colors.raised,
                border: Border.all(
                  color: selected ? colors.selected : colors.line,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  color: selected ? colors.onSelected : colors.secondary,
                  fontSize: badge == 'EN' ? 14 : 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    nativeName,
                    style: TextStyle(
                      color: colors.primary,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    style: TextStyle(color: colors.secondary, fontSize: 13),
                  ),
                ],
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: selected
                  ? Icon(
                      Icons.check,
                      key: ValueKey('selected'),
                      color: colors.selected,
                      size: 22,
                    )
                  : Icon(
                      Icons.radio_button_unchecked,
                      key: ValueKey('unselected'),
                      color: colors.tertiary,
                      size: 22,
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PrivacyFooter extends StatelessWidget {
  final _LanguageColors colors;
  const _PrivacyFooter({
    required this.colors,
    required this.strings,
    required this.reduceMotion,
  });
  final AppLocalizations strings;
  final bool reduceMotion;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
    duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 240),
    curve: Curves.easeOutCubic,
    builder: (context, value, child) => Opacity(
      opacity: value,
      child: Transform.translate(
        offset: Offset(0, 8 * (1 - value)),
        child: child,
      ),
    ),
    child: Container(
      key: const Key('languagePrivacyFooter'),
      constraints: const BoxConstraints(minHeight: 72),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: colors.panel,
        border: Border.all(color: colors.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Icon(Icons.shield_outlined, color: colors.secondary, size: 22),
              Icon(Icons.check, color: colors.background, size: 11),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.languagePagePrivacyTitle,
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  strings.languagePagePrivacyDesc,
                  style: TextStyle(
                    color: colors.secondary,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
