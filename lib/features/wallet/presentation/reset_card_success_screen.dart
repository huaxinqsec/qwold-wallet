import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ResetCardSuccessScreen extends StatelessWidget {
  const ResetCardSuccessScreen({required this.onBackToSettings, super.key});

  final VoidCallback onBackToSettings;

  @override
  Widget build(BuildContext context) => CardFlowThemeScope(
    child: Builder(builder: (context) => _buildPage(context)),
  );

  Widget _buildPage(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          (recoveryLight(context)
                  ? SystemUiOverlayStyle.dark
                  : SystemUiOverlayStyle.light)
              .copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: recoveryColor(context, 0xFF0B0B0B),
                systemNavigationBarIconBrightness: recoveryLight(context)
                    ? Brightness.dark
                    : Brightness.light,
              ),
      child: Scaffold(
        backgroundColor: recoveryColor(context, 0xFF0B0B0B),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 104,
                        height: 104,
                        decoration: BoxDecoration(
                          color: recoveryColor(context, 0xFF181818),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.check,
                          color: recoveryColor(context, 0xFFF5F5F5),
                          size: 58,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        walletText(
                          context,
                          zh: '重置成功',
                          en: 'Reset successful',
                          zhTw: '重置成功',
                        ),
                        style: TextStyle(
                          color: recoveryColor(context, 0xFFF5F5F5),
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Text(
                          walletText(
                            context,
                            zh: '卡片已重置为空白卡。',
                            en: 'The card has been reset to a blank card.',
                            zhTw: '卡片已重置為空白卡。',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: recoveryColor(context, 0xFFA4A4A4),
                            fontSize: 15,
                            height: 22 / 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    key: const Key('resetCardSuccessBackButton'),
                    onPressed: onBackToSettings,
                    style: FilledButton.styleFrom(
                      backgroundColor: recoveryLight(context)
                          ? const Color(0xFF000000)
                          : recoveryColor(context, 0xFF181818),
                      foregroundColor: recoveryLight(context)
                          ? Colors.white
                          : recoveryColor(context, 0xFFF5F5F5),
                      side: BorderSide(
                        color: recoveryColor(context, 0xFF292929),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      walletText(
                        context,
                        zh: '返回设置',
                        en: 'Back to settings',
                        zhTw: '返回設定',
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
