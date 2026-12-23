import 'dart:convert';

import 'package:qwold/core/network/zero_x_signed_response_verifier.dart';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'accepts a fresh signed response bound to the full request URL',
    () async {
      final fixture = await _signedFixture();
      final result = await verifyZeroXSignedResponse(
        fixture.envelope,
        trustedKeys: {'test-key': fixture.publicKey},
        now: fixture.now,
      );
      expect(result['quotes'], isA<List<Object?>>());
    },
  );

  test('rejects body and request query tampering', () async {
    final fixture = await _signedFixture();
    final response = Map<String, Object?>.from(
      fixture.envelope['response']! as Map,
    )..['body'] = '{"quotes":[]}';
    await expectLater(
      verifyZeroXSignedResponse(
        {...fixture.envelope, 'response': response},
        trustedKeys: {'test-key': fixture.publicKey},
        now: fixture.now,
      ),
      throwsA(isA<ZeroXSignedResponseException>()),
    );

    final request = Map<String, Object?>.from(
      fixture.envelope['request']! as Map,
    )..['url'] = '${(fixture.envelope['request']! as Map)['url']}&sellAmount=2';
    await expectLater(
      verifyZeroXSignedResponse(
        {...fixture.envelope, 'request': request},
        trustedKeys: {'test-key': fixture.publicKey},
        now: fixture.now,
      ),
      throwsA(isA<ZeroXSignedResponseException>()),
    );
  });
}

Future<_Fixture> _signedFixture() async {
  final algorithm = Ed25519();
  final keyPair = await algorithm.newKeyPair();
  final publicKey = await keyPair.extractPublicKey();
  final now = DateTime.fromMillisecondsSinceEpoch(1791622800000, isUtc: true);
  final created = now.millisecondsSinceEpoch ~/ 1000;
  const body = '{"quotes":[{"buyAmount":"1"}]}';
  const url =
      'https://api.0x.org/cross-chain/quotes?originChain=1&destinationChain=56&sellAmount=1';
  final digest =
      'sha-256=:${base64.encode(sha256.convert(utf8.encode(body)).bytes)}:';
  final signatureInput =
      'sig=("@status" "content-digest" "@method";req "@authority";req "@path";req "@query";req)'
      ';created=$created;keyid="test-key";alg="ed25519"';
  final signatureBase = [
    '"@status": 200',
    '"content-digest": $digest',
    '"@method";req: GET',
    '"@authority";req: api.0x.org',
    '"@path";req: /cross-chain/quotes',
    '"@query";req: ?originChain=1&destinationChain=56&sellAmount=1',
    '"@signature-params": ${signatureInput.substring(4)}',
  ].join('\n');
  final signature = await algorithm.sign(
    utf8.encode(signatureBase),
    keyPair: keyPair,
  );
  return _Fixture(
    now: now,
    publicKey: base64Url.encode(publicKey.bytes).replaceAll('=', ''),
    envelope: {
      'request': {
        'method': 'GET',
        'url': url,
        'headers': {'accept-signature': 'sig=()'},
      },
      'response': {
        'status': 200,
        'headers': {
          'content-type': 'application/json',
          'content-digest': digest,
          'signature-input': signatureInput,
          'signature': 'sig=:${base64.encode(signature.bytes)}:',
        },
        'body': body,
      },
    },
  );
}

class _Fixture {
  const _Fixture({
    required this.envelope,
    required this.publicKey,
    required this.now,
  });

  final Map<String, Object?> envelope;
  final String publicKey;
  final DateTime now;
}
