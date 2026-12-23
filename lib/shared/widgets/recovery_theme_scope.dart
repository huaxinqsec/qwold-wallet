import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/core/di/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Opt-in appearance for card management flows, including captured modal themes.
class RecoveryAppearance extends ThemeExtension<RecoveryAppearance> {
  const RecoveryAppearance(this.light);
  final bool light;
  @override
  RecoveryAppearance copyWith({bool? light}) =>
      RecoveryAppearance(light ?? this.light);
  @override
  RecoveryAppearance lerp(covariant RecoveryAppearance? other, double t) =>
      t < .5 ? this : other ?? this;
}

class CardFlowThemeScope extends ConsumerWidget {
  const CardFlowThemeScope({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final light = ref.watch(appThemeProvider) == AppThemeChoice.light;
    return Theme(
      data: AppTheme.buttonAppearance(Theme.of(context), light: light).copyWith(
        extensions: [
          ...Theme.of(context).extensions.values
              .where((e) => e is! RecoveryAppearance),
          RecoveryAppearance(light),
        ],
      ),
      child: child,
    );
  }
}

/// Existing recovery entry point shares the same card-flow palette.
class RecoveryThemeScope extends CardFlowThemeScope {
  const RecoveryThemeScope({required super.child, super.key});
}

bool recoveryLight(BuildContext context) =>
    Theme.of(context).extension<RecoveryAppearance>()?.light ?? false;

Color recoveryColor(BuildContext context, int dark) {
  return recoveryColorValue(recoveryLight(context), dark);
}

Color recoveryColorValue(bool light, int dark) {
  if (!light) return Color(dark);
  return Color(
    const {
          0xFF0B0B0B: 0xFFF4F4F4,
          0xFF111111: 0xFFF0F0F0,
          0xFF181818: 0xFFFFFFFF,
          0xFF1A1A1A: 0xFF000000,
          0xFF222222: 0xFFE3E3E3,
          0xFF292929: 0xFFE3E3E3,
          0xFF3A3A3A: 0xFFBDBDBD,
          0xFF333333: 0xFFE3E3E3,
          0xFF454545: 0xFFBDBDBD,
          0xFF777777: 0xFF525252,
          0xFF626262: 0xFF525252,
          0xFF929292: 0xFF525252,
          0xFFA4A4A4: 0xFF525252,
          0xFFF5F5F5: 0xFF000000,
        }[dark] ??
        dark,
  );
}

Widget recoveryModalTheme(BuildContext context, Widget child) =>
    Theme.of(context).extension<RecoveryAppearance>() == null
    ? child
    : CardFlowThemeScope(child: child);
