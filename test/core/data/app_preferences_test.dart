import 'package:qwold/core/data/preferences/app_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('preference catalog separates settings, database data, and secrets', () {
    expect(
      AppPreferenceKeys.nonSecretKeys,
      containsAll({
        'terms_of_service_state',
        'selected_language',
        'current_network',
      }),
    );
    expect(AppPreferenceKeys.migratedToDatabase, contains('currentAccount'));
    expect(AppPreferenceKeys.migratedToDatabase, contains('addressJson'));
    expect(
      AppPreferenceKeys.replacedBySecureStorage,
      contains('singlenonce_creation_session/encrypted_payload'),
    );
    expect(
      AppPreferenceKeys.nonSecretKeys.intersection(
        AppPreferenceKeys.replacedBySecureStorage,
      ),
      isEmpty,
    );
  });
}
