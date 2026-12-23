import 'package:qwold/core/di/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('maps supported language codes like the native helper', () {
    expect(LocaleController.localeForLanguage('en'), const Locale('en'));
    expect(LocaleController.localeForLanguage('zh'), const Locale('zh'));
    expect(
      LocaleController.localeForLanguage('zh-TW'),
      const Locale('zh', 'TW'),
    );
    expect(LocaleController.localeForLanguage('fr'), isNull);
  });
}
