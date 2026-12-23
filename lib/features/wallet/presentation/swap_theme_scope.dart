import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/shared/widgets/recovery_theme_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Live appearance for swap pages and modal routes, including shared card UI.
class SwapThemeScope extends StatelessWidget {
  const SwapThemeScope({
    required this.child,
    this.sheet = false,
    this.preserveDarkTheme = false,
    super.key,
  });

  final Widget child;
  final bool sheet;
  final bool preserveDarkTheme;

  @override
  Widget build(BuildContext context) => CardFlowThemeScope(
    child: Builder(
      builder: (context) {
        final light = recoveryLight(context);
        final foreground = recoveryColor(context, 0xFFF5F5F5);
        final muted = recoveryColor(context, 0xFFA4A4A4);
        final surface = recoveryColor(context, 0xFF181818);
        final theme = !light && preserveDarkTheme
            ? Theme.of(context)
            : Theme.of(context).copyWith(
                brightness: light ? Brightness.light : Brightness.dark,
                colorScheme: light
                    ? AppTheme.light.colorScheme
                    : const ColorScheme.dark(
                        primary: Color(0xFFF5F5F5),
                        surface: Color(0xFF181818),
                        onSurface: Color(0xFFF5F5F5),
                        onPrimary: Color(0xFF0B0B0B),
                      ),
                textButtonTheme: light
                    ? TextButtonThemeData(
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF000000),
                        ),
                      )
                    : Theme.of(context).textButtonTheme,
                textSelectionTheme: light
                    ? const TextSelectionThemeData(
                        cursorColor: Color(0xFF000000),
                        selectionColor: Color(0x66BDBDBD),
                        selectionHandleColor: Color(0xFF000000),
                      )
                    : Theme.of(context).textSelectionTheme,
                listTileTheme: light
                    ? const ListTileThemeData(
                        textColor: Colors.black,
                        iconColor: Color(0xFF525252),
                      )
                    : Theme.of(context).listTileTheme,
                textTheme: Theme.of(context).textTheme
                    .apply(bodyColor: foreground, displayColor: foreground),
                inputDecorationTheme: InputDecorationTheme(
                  filled: true,
                  fillColor: recoveryColor(context, 0xFF111111),
                  hintStyle: TextStyle(color: muted),
                  prefixIconColor: muted,
                  border: const OutlineInputBorder(
                    borderSide: BorderSide.none,
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  ),
                ),
              );
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: light ? Brightness.dark : Brightness.light,
            statusBarBrightness: light ? Brightness.light : Brightness.dark,
          ),
          child: Theme(
            data: theme,
            child: sheet
                ? Material(
                    color: surface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(28),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          label: MaterialLocalizations.of(context)
                              .modalBarrierDismissLabel,
                          button: true,
                          onTap: () => Navigator.of(context).pop(),
                          child: SizedBox(
                            height: 48,
                            child: Center(
                              child: Container(
                                width: 32,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: light
                                      ? const Color(0xFFBDBDBD)
                                      : Theme.of(context)
                                                .bottomSheetTheme
                                                .dragHandleColor ??
                                            Theme.of(context)
                                                .colorScheme
                                                .onSurfaceVariant,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Flexible(child: child),
                      ],
                    ),
                  )
                : child,
          ),
        );
      },
    ),
  );
}
