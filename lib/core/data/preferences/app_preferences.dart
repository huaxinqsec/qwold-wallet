import 'package:shared_preferences/shared_preferences.dart';

abstract final class AppPreferenceKeys {
  static const termsAccepted = 'terms_of_service_state';
  static const privacyAccepted = 'privacy_policy_state';
  static const selectedLanguage = 'selected_language';
  static const languageSource = 'language_source';
  static const languageSourceUser = 'user';
  static const currentNetwork = 'current_network';
  static const lastRefreshTime = 'lastRefreshTime';
  static const mainnetDefaultCoinListVersion =
      'mainnet_default_coin_list_version';
  static const appTheme = 'app_theme';
  static const aaveEarnCatalog = 'aave_earn_catalog_v2';

  static const nonSecretKeys = {
    termsAccepted,
    privacyAccepted,
    selectedLanguage,
    languageSource,
    currentNetwork,
    lastRefreshTime,
    mainnetDefaultCoinListVersion,
    appTheme,
    aaveEarnCatalog,
    'addressJson',
    'addressJson_0',
  };

  // Old preferences mapped into SQLite repositories instead of preferences.
  static const migratedToDatabase = {
    'currentAccount',
    'addressJson',
    'addressJson_<accountIndex>',
    'price_json',
    'price_json_last_time',
    'coin_id_list_<network>',
    'all_coin_list_<network>',
    'cardNo1',
    'cardNo2',
    'cardNo3',
  };

  // Old encrypted checkpoints are not imported across application IDs.
  static const replacedBySecureStorage = {
    'singlenonce_creation_session/encrypted_payload',
    'singlenonce_recovery_packages',
    'pin_change_sync',
  };
}

class AppPreferences {
  AppPreferences({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _preferences;

  Future<void> setBool(String key, bool value) {
    _requireAllowed(key);
    return _preferences.setBool(key, value);
  }

  Future<bool?> getBool(String key) {
    _requireAllowed(key);
    return _preferences.getBool(key);
  }

  Future<void> setString(String key, String value) {
    _requireAllowed(key);
    return _preferences.setString(key, value);
  }

  Future<String?> getString(String key) {
    _requireAllowed(key);
    return _preferences.getString(key);
  }

  Future<void> setInt(String key, int value) {
    _requireAllowed(key);
    return _preferences.setInt(key, value);
  }

  Future<int?> getInt(String key) {
    _requireAllowed(key);
    return _preferences.getInt(key);
  }

  Future<void> remove(String key) {
    _requireAllowed(key);
    return _preferences.remove(key);
  }

  static void _requireAllowed(String key) {
    if (!AppPreferenceKeys.nonSecretKeys.contains(key)) {
      throw ArgumentError.value(
        key,
        'key',
        'Only catalogued non-secret preferences are allowed.',
      );
    }
  }
}
