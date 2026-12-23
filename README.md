# Qwold Wallet App

Qwold is a Flutter-based multi-chain wallet application for iOS and Android. This repository is made public for security auditing and transparency purposes only. All rights reserved. Commercial use is strictly prohibited without explicit written permission.

## Features

- Create and recover wallets using supported Qwold NFC hardware-card workflows.
- View balances and assets across supported blockchain networks.
- Manage tokens and switch between mainnet and testnet where supported.
- Prepare, review, and submit cryptocurrency transfers, including QR-code address scanning.
- Receive assets with QR codes and manage saved receiving addresses.
- Browse transaction history and transaction details.
- Use supported swap and earn experiences.
- Protect access with app lock and biometric authentication where available.
- English and Chinese localization.

Feature availability depends on the selected network, hardware, operating system, and connected Qwold services. Some functionality requires network access and a compatible Qwold card.

## Build and run

### Requirements

- Flutter 3.47.2 with Dart 3.13.2, or a Flutter SDK compatible with `pubspec.yaml`.
- Xcode on macOS with the iOS SDK and an installed simulator runtime.
- Android Studio or Android SDK, and JDK 17 or a newer version supported by the Android Gradle plugin.
- A physical device or simulator/emulator. NFC card operations require supported physical hardware.

Check the toolchain and install dependencies:

```bash
flutter doctor
flutter pub get
```

Run on a connected device or simulator/emulator:

```bash
flutter devices
flutter run -d <device-id>
```

Build debug artifacts:

```bash
flutter build apk --debug
flutter build ios --debug --simulator
flutter build ios --debug --no-codesign  # Unsigned device build
```

Run analysis and tests:

```bash
flutter analyze
flutter test
```

For an iOS device build, open `ios/Runner.xcworkspace` in Xcode, select your development team under Signing & Capabilities, and configure a bundle identifier and entitlements for your team. For a signed Android release build, create a local `android/key.properties` with `storeFile`, `storePassword`, `keyAlias`, and `keyPassword` for your own keystore. Keep these credentials and iOS signing material outside version control.

Network-backed features require a compatible HTTPS wallet service. The default `https://wallet.invalid` is a placeholder. Supply your own test endpoint when running or building.

```bash
flutter run --dart-define=API_BASE_URL=https://your-api.example.com
```

## License and permitted use

This source is provided for personal learning, security auditing, research, and non-commercial testing. You may inspect the source and report security issues. You may not use it in production for commercial purposes or commercial advantage, including issuing a competing wallet, distributing a competing wallet, operating a competing wallet service, or packaging this code for customers, without explicit written permission from Huaxin.

See [LICENSE](LICENSE) for the complete terms. Third-party dependencies, bundled SDKs, and assets remain subject to their respective licenses. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Organization

Huaxin — [hxqsec.com](https://hxqsec.com)
