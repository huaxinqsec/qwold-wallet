import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/core/config/app_version.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:qwold/features/address_book/presentation/address_book_screen.dart';
import 'package:qwold/features/onboarding/domain/wallet_setup_flow.dart';
import 'package:qwold/features/onboarding/presentation/wallet_setup_screen.dart';
import 'package:qwold/features/security/presentation/app_lock_gate.dart';
import 'package:qwold/features/wallet/presentation/change_card_password_screen.dart';
import 'package:qwold/features/wallet/presentation/faq_screen.dart';
import 'package:qwold/features/wallet/presentation/language_screen.dart';
import 'package:qwold/features/wallet/presentation/reset_card_screen.dart';
import 'package:qwold/features/wallet/presentation/terms_of_service_screen.dart';
import 'package:qwold/features/wallet/presentation/theme_screen.dart';
import 'package:qwold/features/wallet/presentation/unblock_card_screen.dart';
import 'package:qwold/features/wallet/presentation/wallet_management_screen.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class _SettingsColors {
  const _SettingsColors({
    required this.background,
    required this.surface,
    required this.surfaceMuted,
    required this.primary,
    required this.secondary,
    required this.outline,
    required this.accent,
    required this.brandLogo,
  });

  final Color background;
  final Color surface;
  final Color surfaceMuted;
  final Color primary;
  final Color secondary;
  final Color outline;
  final Color accent;
  final Color brandLogo;

  static const dark = _SettingsColors(
    background: Color(0xFF0B0B0B),
    surface: Color(0xFF181818),
    surfaceMuted: Color(0xFF111111),
    primary: Color(0xFFF5F5F5),
    secondary: Color(0xFFA4A4A4),
    outline: Color(0xFF292929),
    accent: Color(0xFFF5F5F5),
    brandLogo: Color(0xFFD1D6DB),
  );

  static const light = _SettingsColors(
    background: Color(0xFFF4F4F4),
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF0F0F0),
    primary: Color(0xFF000000),
    secondary: Color(0xFF525252),
    outline: Color(0xFFE3E3E3),
    accent: Color(0xFF000000),
    brandLogo: Color(0xFF000000),
  );
}

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  _SettingsColors get _colors =>
      ref.read(appThemeProvider) == AppThemeChoice.light
      ? _SettingsColors.light
      : _SettingsColors.dark;

  @override
  Widget build(BuildContext context) {
    ref.watch(appThemeProvider);
    final strings = AppLocalizations.of(context);
    final locale =
        ref.watch(localeControllerProvider) ?? Localizations.localeOf(context);
    final language = locale.languageCode == 'en'
        ? 'English'
        : locale.countryCode == 'TW'
        ? '繁體中文'
        : '简体中文';
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final version = ref
        .watch(appVersionProvider)
        .when(
          data: (info) => '${info.version} (${info.buildNumber})',
          loading: () => '…',
          error: (_, _) => '—',
        );
    return ColoredBox(
      color: _colors.background,
      child: SafeArea(
        bottom: false,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: reduceMotion ? 1 : 0, end: 1),
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          builder: (context, value, child) => Opacity(
            opacity: value,
            child: Transform.translate(
              offset: Offset(0, 8 * (1 - value)),
              child: child,
            ),
          ),
          child: ListView(
            key: const PageStorageKey('settingsScroll'),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          walletText(
                            context,
                            zh: '应用设置',
                            en: 'APP SETTINGS',
                            zhTw: '應用設定',
                          ),
                          style: TextStyle(
                            color: _colors.secondary,
                            fontSize: 10,
                            letterSpacing: 1.5,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          strings.walletSettings,
                          style: TextStyle(
                            color: _colors.primary,
                            fontSize: 24,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    child: Image.asset(
                      'assets/native_wallet/hqwallet_logo.png',
                      width: 48,
                      height: 48,
                      fit: BoxFit.contain,
                      color: _colors.brandLogo,
                      colorBlendMode: BlendMode.srcIn,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              _section(
                walletText(context, zh: '钱包', en: 'Wallets', zhTw: '錢包'),
                [
                  _item(
                    Icons.account_balance_wallet_outlined,
                    walletText(
                      context,
                      zh: '钱包管理',
                      en: 'Manage wallets',
                      zhTw: '錢包管理',
                    ),
                    key: const Key('walletManagementItem'),
                    onTap: () => openWalletManagement(context),
                  ),
                  _item(
                    Icons.contact_page_outlined,
                    walletText(
                      context,
                      zh: '地址簿',
                      en: 'Address book',
                      zhTw: '地址簿',
                    ),
                    key: const Key('addressBookItem'),
                    description: walletText(
                      context,
                      zh: '管理所有钱包共用的本机收款地址',
                      en: 'Local recipients shared across your wallets',
                      zhTw: '管理所有錢包共用的本機收款地址',
                    ),
                    onTap: () => _open(const AddressBookScreen()),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              _section(
                walletText(
                  context,
                  zh: '应用偏好',
                  en: 'Preferences',
                  zhTw: '應用偏好',
                ),
                [
                  _item(
                    Icons.language,
                    strings.language,
                    key: const Key('languageItem'),
                    trailing: language,
                    onTap: () => _open(const LanguageScreen()),
                  ),
                  _item(
                    Icons.palette_outlined,
                    walletText(context, zh: '主题', en: 'Theme', zhTw: '主題'),
                    key: const Key('themeItem'),
                    onTap: () => _open(const ThemeScreen()),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              _section(strings.settingsWalletSecurity, [
                _item(
                  Icons.fingerprint_rounded,
                  walletText(
                    context,
                    zh: 'App 安全锁',
                    en: 'App lock',
                    zhTw: 'App 安全鎖',
                  ),
                  key: const Key('appLockSettingsItem'),
                  description: walletText(
                    context,
                    zh: '使用生物识别或手机锁屏密码保护 App',
                    en: 'Protect the app with biometrics or your device screen lock',
                    zhTw: '使用生物辨識或手機鎖定密碼保護 App',
                  ),
                  onTap: () => _open(const AppLockSettingsScreen(), dark: true),
                ),
                _item(
                  Icons.password_outlined,
                  strings.settingsChangeWalletPassword,
                  key: const Key('changeCardPasswordItem'),
                  description: walletText(
                    context,
                    zh: '验证旧密码后，依次更新三张钱包卡',
                    en: 'Verify the current password, then update all three cards',
                    zhTw: '驗證舊密碼後，依次更新三張錢包卡',
                  ),
                  onTap: () => _open(const ChangeCardPasswordScreen()),
                ),
                _item(
                  Icons.lock_open_outlined,
                  strings.settingsUnblockCardPin,
                  key: const Key('unblockCardItem'),
                  onTap: () => _open(const UnblockCardScreen()),
                ),
                _item(
                  Icons.key_outlined,
                  strings.settingsRecoverLostCard,
                  key: const Key('recoverLostCardItem'),
                  onTap: () => _open(
                    const WalletSetupScreen(
                      kind: WalletSetupKind.lostCardRecovery,
                    ),
                    dark: true,
                  ),
                ),
                _item(
                  Icons.restart_alt,
                  strings.settingsResetCard,
                  key: const Key('resetCardItem'),
                  description: walletText(
                    context,
                    zh: '清除卡片数据，请谨慎操作',
                    en: 'Erases card data. Proceed with care.',
                    zhTw: '清除卡片資料，請謹慎操作',
                  ),
                  onTap: () => _open(const ResetCardScreen()),
                ),
              ]),
              const SizedBox(height: 28),
              _section(strings.settingsSupport, [
                _item(
                  Icons.help_outline,
                  strings.settingsFaq,
                  key: const Key('faqItem'),
                  onTap: () => _open(const FaqScreen()),
                ),
                _item(
                  Icons.description_outlined,
                  strings.settingsTermsOfService,
                  key: const Key('termsOfServiceItem'),
                  onTap: () => _open(const TermsOfServiceScreen()),
                ),
                _item(
                  Icons.privacy_tip_outlined,
                  walletText(
                    context,
                    zh: '隐私政策',
                    en: 'Privacy Policy',
                    zhTw: '隱私政策',
                  ),
                  key: const Key('privacyPolicyItem'),
                  onTap: () => _open(const TermsOfServiceScreen.privacy()),
                ),
                _item(
                  Icons.info_outline,
                  strings.settingsVersion,
                  key: const Key('appVersionItem'),
                  trailing: version,
                  chevron: false,
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  void _open(Widget page, {bool dark = false}) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: _colors.background,
            ),
        child: page,
      ),
    ),
  );

  Widget _section(String title, List<Widget> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          title,
          style: TextStyle(
            color: _colors.secondary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      Material(
        color: _colors.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var index = 0; index < items.length; index++) ...[
              if (index > 0)
                Divider(
                  height: 1,
                  indent: 52,
                  endIndent: 16,
                  color: _colors.outline,
                ),
              items[index],
            ],
          ],
        ),
      ),
    ],
  );

  Widget _item(
    IconData icon,
    String title, {
    Key? key,
    String? trailing,
    String? description,
    bool chevron = true,
    VoidCallback? onTap,
  }) => ConstrainedBox(
    key: key,
    constraints: const BoxConstraints(minHeight: 60),
    child: InkWell(
      onTap: onTap,
      splashColor: ref.watch(appThemeProvider) == AppThemeChoice.dark
          ? DarkButtonStyle.overlay
          : _colors.surfaceMuted,
      highlightColor: _colors.surfaceMuted,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        child: Row(
          children: [
            Icon(icon, color: _colors.secondary, size: 20),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: _colors.primary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                    ),
                  ),
                  if (description != null) ...[
                    const SizedBox(height: 5),
                    Text(
                      description,
                      style: TextStyle(
                        color: _colors.secondary,
                        fontSize: 12,
                        height: 1.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              SizedBox(
                width: 76,
                child: Text(
                  trailing,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: TextStyle(color: _colors.secondary, fontSize: 13),
                ),
              ),
            ],
            if (chevron)
              Padding(
                padding: EdgeInsets.only(left: 8),
                child: Icon(
                  Icons.chevron_right,
                  color: _colors.secondary,
                  size: 20,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
