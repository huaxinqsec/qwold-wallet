import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/material.dart';

/// A solid confirmation surface above a dimmed, non-interactive swap page.
Future<bool> showSwapConfirmationDialog(
  BuildContext context, {
  required String title,
  required String details,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: const Color(0xB8000000),
      builder: (context) => recoveryModalTheme(
        context,
        Builder(
          builder: (context) {
            final light = recoveryLight(context);
            final foreground = recoveryColor(context, 0xFFF5F5F5);
            return AlertDialog(
              backgroundColor: recoveryColor(context, 0xFF181818),
              surfaceTintColor: Colors.transparent,
              elevation: 12,
              shadowColor: const Color(0x66000000),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: recoveryColor(context, 0xFF333333)),
              ),
              constraints: const BoxConstraints(maxWidth: 440),
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 24,
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
              title: Text(title),
              titleTextStyle: TextStyle(
                color: foreground,
                fontSize: 20,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
              contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              content: SingleChildScrollView(child: Text(details)),
              contentTextStyle: TextStyle(
                color: recoveryColor(context, 0xFFA4A4A4),
                fontSize: 14,
                height: 1.65,
              ),
              actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              actionsOverflowButtonSpacing: 8,
              actions: [
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: recoveryColor(context, 0xFFA4A4A4),
                    minimumSize: const Size(88, 48),
                  ),
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(
                    walletText(context, zh: '取消', en: 'Cancel', zhTw: '取消'),
                  ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: light
                        ? const Color(0xFF000000)
                        : const Color(0xFF292929),
                    foregroundColor: const Color(0xFFF5F5F5),
                    minimumSize: const Size(112, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(
                    walletText(context, zh: '确认', en: 'Confirm', zhTw: '確認'),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ) ??
    false;
