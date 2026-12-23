import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Appearance only: each page/modal subscribes without replacing its state.
class AssetAppearance extends ThemeExtension<AssetAppearance> {
  const AssetAppearance();
  @override
  AssetAppearance copyWith() => this;
  @override
  AssetAppearance lerp(covariant AssetAppearance? other, double t) => this;
}

bool assetScoped(BuildContext context) =>
    Theme.of(context).extension<AssetAppearance>() != null;
Color assetScopedColor(BuildContext context, Color color) =>
    assetScoped(context) ? assetColor(context, color.toARGB32()) : color;

class AssetFlowTheme extends StatelessWidget {
  const AssetFlowTheme({required this.child, this.camera = false, super.key});
  final Widget child;
  final bool camera;

  @override
  Widget build(BuildContext context) => CardFlowThemeScope(
    child: Builder(
      builder: (context) {
        final light = assetLight(context) && !camera;
        final inherited = Theme.of(context);
        final base = inherited.copyWith(
          extensions: [
            ...inherited.extensions.values.where((e) => e is! AssetAppearance),
            const AssetAppearance(),
          ],
        );
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: light ? Brightness.dark : Brightness.light,
            statusBarBrightness: light ? Brightness.light : Brightness.dark,
            systemNavigationBarColor: light
                ? const Color(0xFFF4F4F4)
                : const Color(0xFF0B0B0B),
            systemNavigationBarIconBrightness: light
                ? Brightness.dark
                : Brightness.light,
          ),
          child: Theme(
            data: light
                ? base.copyWith(
                    brightness: Brightness.light,
                    colorScheme: AppTheme.light.colorScheme,
                    textTheme: base.textTheme.apply(
                      bodyColor: Colors.black,
                      displayColor: Colors.black,
                    ),
                    iconTheme: base.iconTheme.copyWith(
                      color: const Color(0xFF525252),
                    ),
                    textSelectionTheme: const TextSelectionThemeData(
                      cursorColor: Color(0xFF000000),
                      selectionColor: Color(0x66BDBDBD),
                      selectionHandleColor: Color(0xFF000000),
                    ),
                    snackBarTheme: base.snackBarTheme.copyWith(
                      backgroundColor: const Color(0xFF181818),
                      contentTextStyle: const TextStyle(color: Colors.white),
                    ),
                  )
                : base.copyWith(
                    brightness: Brightness.dark,
                    colorScheme: const ColorScheme.dark(
                      primary: Color(0xFFF5F5F5),
                      onPrimary: Color(0xFF0B0B0B),
                      surface: Color(0xFF181818),
                      onSurface: Color(0xFFF5F5F5),
                    ),
                    textTheme: base.textTheme.apply(
                      bodyColor: const Color(0xFFF5F5F5),
                      displayColor: const Color(0xFFF5F5F5),
                    ),
                    iconTheme: base.iconTheme.copyWith(
                      color: const Color(0xFFA4A4A4),
                    ),
                  ),
            child: child,
          ),
        );
      },
    ),
  );
}

bool assetLight(BuildContext context) => recoveryLight(context);

Color assetColor(BuildContext context, int dark) {
  if (!assetLight(context)) return Color(dark);
  return switch (dark) {
    0xFF151515 => Colors.white,
    0xFF111111 => Colors.white,
    0xFF303030 || 0xFF202020 => const Color(0xFFE3E3E3),
    0xFFE6E6E6 => Colors.black,
    0xFFBDBDBD => const Color(0xFF525252),
    0xFF464646 => const Color(0x66BDBDBD),
    0xFFFF5C65 => const Color(0xFFB42332),
    0xFF241417 => const Color(0xFFFFEEF0),
    0x0FFFFFFF || 0x221F1F1F => const Color(0x33BDBDBD),
    _ => recoveryColor(context, dark),
  };
}
