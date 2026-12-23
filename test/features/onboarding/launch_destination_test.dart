import 'package:qwold/features/onboarding/domain/launch_destination.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('terms take precedence over wallet state', () async {
    final resolver = LaunchDestinationResolver(
      readTermsAccepted: () async => false,
      readPrivacyAccepted: () async => false,
      hasCurrentWallet: () async => true,
    );
    expect(await resolver.resolve(), LaunchDestination.terms);
  });

  test('accepted terms without wallet routes to welcome', () async {
    final resolver = LaunchDestinationResolver(
      readTermsAccepted: () async => true,
      readPrivacyAccepted: () async => true,
      hasCurrentWallet: () async => false,
    );
    expect(await resolver.resolve(), LaunchDestination.welcome);
  });

  test('accepted terms with current wallet routes to wallet', () async {
    final resolver = LaunchDestinationResolver(
      readTermsAccepted: () async => true,
      readPrivacyAccepted: () async => true,
      hasCurrentWallet: () async => true,
    );
    expect(await resolver.resolve(), LaunchDestination.wallet);
  });
}
