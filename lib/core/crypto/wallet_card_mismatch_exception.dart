/// The scanned card public key differs from the selected wallet public key.
/// Presentation layers must localize this error instead of showing diagnostics.
class WalletCardMismatchException implements Exception {
  const WalletCardMismatchException();

  @override
  String toString() => 'WalletCardMismatchException';
}
