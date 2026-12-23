enum LaunchDestination { terms, privacy, welcome, wallet }

class LaunchDestinationResolver {
  const LaunchDestinationResolver({
    required this.readTermsAccepted,
    required this.readPrivacyAccepted,
    required this.hasCurrentWallet,
  });

  final Future<bool> Function() readTermsAccepted;
  final Future<bool> Function() readPrivacyAccepted;
  final Future<bool> Function() hasCurrentWallet;

  Future<LaunchDestination> resolve() async {
    if (!await readTermsAccepted()) {
      return LaunchDestination.terms;
    }
    if (!await readPrivacyAccepted()) return LaunchDestination.privacy;
    return await hasCurrentWallet()
        ? LaunchDestination.wallet
        : LaunchDestination.welcome;
  }
}
