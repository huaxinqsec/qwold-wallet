import 'package:qwold/core/di/providers.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_page_scaffold.dart';
import 'package:qwold/shared/widgets/wallet_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ThemeScreen extends ConsumerWidget {
  const ThemeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choice = ref.watch(appThemeProvider);
    final dark = choice == AppThemeChoice.dark;
    final bg = dark ? const Color(0xFF0B0B0B) : const Color(0xFFF4F4F4);
    final fg = dark ? const Color(0xFFF5F5F5) : const Color(0xFF000000);
    final secondary = dark ? const Color(0xFFA4A4A4) : const Color(0xFF525252);
    return WalletPageScaffold(
      backgroundColor: bg,
      topBar: WalletTopBar(
        title: walletText(context, zh: '主题', en: 'Theme', zhTw: '主題'),
        onBack: () => Navigator.of(context).pop(),
        backgroundColor: bg,
        titleColor: fg,
        navigationIconColor: secondary,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            walletText(
              context,
              zh: '选择钱包页面主题',
              en: 'Wallet appearance',
              zhTw: '選擇錢包頁面主題',
            ),
            style: TextStyle(color: secondary, fontSize: 13),
          ),
          const SizedBox(height: 16),
          for (final option in AppThemeChoice.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _ThemeOption(
                choice: option,
                selected: choice == option,
                foreground: fg,
                secondary: secondary,
                background: dark ? const Color(0xFF181818) : Colors.white,
                onTap: () => ref
                    .read(appThemeProvider.notifier)
                    .select(option, ref.read(appPreferencesProvider)),
              ),
            ),
        ],
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.choice,
    required this.selected,
    required this.foreground,
    required this.secondary,
    required this.background,
    required this.onTap,
  });
  final AppThemeChoice choice;
  final bool selected;
  final Color foreground, secondary, background;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(16),
    child: Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? foreground : secondary.withValues(alpha: .25),
        ),
      ),
      child: Row(
        children: [
          Icon(
            choice == AppThemeChoice.dark
                ? Icons.dark_mode_outlined
                : Icons.light_mode_outlined,
            color: foreground,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              choice == AppThemeChoice.dark
                  ? walletText(context, zh: '黑色', en: 'Dark', zhTw: '黑色')
                  : walletText(context, zh: '浅色', en: 'Light', zhTw: '淺色'),
              style: TextStyle(
                color: foreground,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (selected) Icon(Icons.check, color: foreground),
        ],
      ),
    ),
  );
}
