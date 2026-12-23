enum AppEnvironment { development, staging, production }

class AppConfig {
  const AppConfig({
    required this.environment,
    required this.apiBaseUri,
    required this.network,
  });

  factory AppConfig.fromEnvironment() {
    const environmentValue = String.fromEnvironment(
      'APP_ENV',
      defaultValue: 'development',
    );
    const apiBaseUrl = String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'https://wallet.invalid',
    );

    return AppConfig(
      environment: AppEnvironment.values.firstWhere(
        (value) => value.name == environmentValue,
        orElse: () => AppEnvironment.development,
      ),
      apiBaseUri: _parseHttpsUri(apiBaseUrl),
      network: 'mainnet',
    );
  }

  final AppEnvironment environment;
  final Uri apiBaseUri;
  final String network;

  Uri get realtimeWebSocketUri {
    final scheme = apiBaseUri.scheme == 'https' ? 'wss' : 'ws';
    return apiBaseUri.replace(
      scheme: scheme,
      path:
          '${apiBaseUri.path.replaceFirst(RegExp(r'/+$'), '')}/nova-stream/ws',
    );
  }

  bool get isProduction => environment == AppEnvironment.production;
  bool get isMainnet => network == 'mainnet';

  static Uri _parseHttpsUri(String value) {
    final uri = Uri.parse(value);
    if (!uri.isAbsolute || uri.scheme != 'https' || uri.host.isEmpty) {
      throw FormatException('API_BASE_URL must be an absolute HTTPS URL.');
    }
    return uri;
  }
}
