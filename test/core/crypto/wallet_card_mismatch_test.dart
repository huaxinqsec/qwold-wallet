import 'package:qwold/core/crypto/single_nonce_ed25519_signer.dart';
import 'package:qwold/core/crypto/single_nonce_secp256k1_signer.dart';
import 'package:qwold/core/crypto/wallet_card_mismatch_exception.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:qwold/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Ed25519 rejects another wallet card before starting signing', () async {
    final client = _WrongWalletClient();
    await expectLater(
      SingleNonceEd25519Signer.coSign(
        client: client,
        publicKeyHex: '01',
        appSharesLeHex: const {},
        message: const [],
      ),
      throwsA(isA<WalletCardMismatchException>()),
    );
    expect(client.signingStarted, isFalse);
  });

  test('Secp256k1 rejects another wallet before using app shares', () async {
    await expectLater(
      SingleNonceSecp256k1Signer.coSign(
        client: _WrongWalletClient(),
        publicKeyHex: '01',
        appShares: const {},
        digest: const [],
        chainCode: 'ETH',
      ),
      throwsA(isA<WalletCardMismatchException>()),
    );
  });

  test(
    'wrong card instructions are available in every supported locale',
    () async {
      final expected = {
        const Locale('en'): 'This card does not belong to the current wallet. Please use a card from this wallet and try again.',
        const Locale('zh'): '这张卡不属于当前钱包，请换用当前钱包的卡片重试。',
        const Locale('zh', 'CN'): '这张卡不属于当前钱包，请换用当前钱包的卡片重试。',
        const Locale('zh', 'TW'): '這張卡不屬於目前錢包，請換用目前錢包的卡片重試。',
      };
      for (final entry in expected.entries) {
        final l10n = await AppLocalizations.delegate.load(entry.key);
        expect(l10n.wrongWalletCard, entry.value);
      }
    },
  );
}

class _WrongWalletClient implements SingleNonceCardClient {
  bool signingStarted = false;

  @override
  Future<WalletInfo> getWalletInfo() async =>
      WalletInfo(cardIndex: 1, keyVersion: 1, publicKey: const [2]);

  @override
  Future<BeginSignResult> beginSign() async {
    signingStarted = true;
    throw StateError('Wrong card must be rejected before beginSign');
  }

  @override
  Future<Secp256k1BeginSignResult> beginSecp256k1Sign() async =>
      Secp256k1BeginSignResult(
        signSession: const [0, 1],
        cardIndex: 1,
        keyVersion: 1,
        publicKey: const [2],
        q1: const [],
        blindedNonce: const [],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected card call: ${invocation.memberName}');
}
