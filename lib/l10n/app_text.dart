import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';

String walletText(
  BuildContext context, {
  required String zh,
  required String en,
  String? zhTw,
}) {
  if (Localizations.of<AppLocalizations>(context, AppLocalizations) == null) {
    return zh;
  }
  final locale = Localizations.localeOf(context);
  if (locale.languageCode == 'en') return en;
  if (locale.countryCode == 'TW') return zhTw ?? zh;
  return zh;
}
