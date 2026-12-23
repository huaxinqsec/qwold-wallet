import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

const zeroXResponseSigningKeys = <String, String>{
  '0x-signing-key-prod-24092026': '19P3C981JsyQsqwVho8Tlabx51rslvdruSH59mGuWn0',
};

class ZeroXSignedResponseException implements Exception {
  const ZeroXSignedResponseException(this.message);

  final String message;

  @override
  String toString() => 'ZeroXSignedResponseException($message)';
}

class _SignatureComponent {
  const _SignatureComponent(this.name, this.request);

  final String name;
  final bool request;

  String get coveredName => request ? '$name;req' : name;
}

Future<Map<String, Object?>> verifyZeroXSignedResponse(
  Map<String, Object?> envelope, {
  Map<String, String> trustedKeys = zeroXResponseSigningKeys,
  DateTime? now,
  Duration maximumAge = const Duration(seconds: 60),
}) async {
  final request = _map(envelope['request'], 'signed request');
  final response = _map(envelope['response'], 'signed response');
  final requestHeaders = _stringMap(request['headers']);
  final responseHeaders = _stringMap(response['headers']);
  final method = request['method']?.toString().toUpperCase() ?? '';
  final uri = Uri.tryParse(request['url']?.toString() ?? '');
  final status = int.tryParse(response['status']?.toString() ?? '');
  final body = response['body']?.toString();
  if (method.isEmpty ||
      uri == null ||
      !uri.hasAuthority ||
      status == null ||
      body == null) {
    throw const ZeroXSignedResponseException(
      'Signed response envelope is incomplete.',
    );
  }

  final signatureInput = responseHeaders['signature-input'];
  final signatureHeader = responseHeaders['signature'];
  if (signatureInput == null || signatureHeader == null) {
    throw const ZeroXSignedResponseException(
      '0x response signature is missing.',
    );
  }
  final inputMatch = RegExp(r'^sig=\(([^)]*)\)(.*)$')
      .firstMatch(signatureInput);
  if (inputMatch == null) {
    throw const ZeroXSignedResponseException(
      '0x Signature-Input is malformed.',
    );
  }
  final components = RegExp(r'"([^"]+)"(;req)?')
      .allMatches(inputMatch.group(1)!)
      .map(
        (match) => _SignatureComponent(match.group(1)!, match.group(2) != null),
      )
      .toList(growable: false);
  final parameters = <String, String>{};
  for (final match in RegExp(
    r';([a-z]+)=(?:"([^"]*)"|(\d+))',
  ).allMatches(inputMatch.group(2)!)) {
    parameters[match.group(1)!] = match.group(2) ?? match.group(3)!;
  }
  final keyId = parameters['keyid'];
  final key = keyId == null ? null : trustedKeys[keyId];
  if (key == null || parameters['alg'] != 'ed25519') {
    throw const ZeroXSignedResponseException(
      '0x signing key or algorithm is not trusted.',
    );
  }
  final created = int.tryParse(parameters['created'] ?? '');
  final currentSeconds = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
  if (created == null ||
      (currentSeconds - created).abs() > maximumAge.inSeconds) {
    throw const ZeroXSignedResponseException('0x response signature is stale.');
  }
  const required = {
    '@status',
    'content-digest',
    '@method;req',
    '@authority;req',
    '@path;req',
    '@query;req',
  };
  final covered = components.map((component) => component.coveredName).toSet();
  if (!covered.containsAll(required)) {
    throw const ZeroXSignedResponseException(
      '0x signature does not cover the full quote request.',
    );
  }
  final digest =
      'sha-256=:${base64.encode(sha256.convert(utf8.encode(body)).bytes)}:';
  if (responseHeaders['content-digest'] != digest) {
    throw const ZeroXSignedResponseException(
      '0x response body digest mismatch.',
    );
  }

  String componentValue(_SignatureComponent component) {
    if (component.request) {
      return switch (component.name) {
        '@method' => method,
        '@authority' =>
          uri.hasPort
              ? '${uri.host.toLowerCase()}:${uri.port}'
              : uri.host.toLowerCase(),
        '@path' => uri.path.isEmpty ? '/' : uri.path,
        '@query' => uri.hasQuery ? '?${uri.query}' : '?',
        _ =>
          requestHeaders[component.name.toLowerCase()] ??
              (throw ZeroXSignedResponseException(
                'Signed request header ${component.name} is missing.',
              )),
      };
    }
    if (component.name == '@status') return status.toString();
    return responseHeaders[component.name.toLowerCase()] ??
        (throw ZeroXSignedResponseException(
          'Signed response header ${component.name} is missing.',
        ));
  }

  final signatureBase = <String>[
    for (final component in components)
      '"${component.name}"${component.request ? ';req' : ''}: ${componentValue(component)}',
    '"@signature-params": ${signatureInput.substring(4)}',
  ].join('\n');
  final signatureMatch = RegExp(r'^sig=:([A-Za-z0-9+/]+=*):$')
      .firstMatch(signatureHeader);
  if (signatureMatch == null) {
    throw const ZeroXSignedResponseException(
      '0x Signature header is malformed.',
    );
  }
  final valid = await Ed25519().verify(
    utf8.encode(signatureBase),
    signature: Signature(
      base64.decode(signatureMatch.group(1)!),
      publicKey: SimplePublicKey(
        _base64UrlDecode(key),
        type: KeyPairType.ed25519,
      ),
    ),
  );
  if (!valid) {
    throw const ZeroXSignedResponseException(
      '0x response signature is invalid.',
    );
  }
  final decoded = jsonDecode(body);
  if (decoded is! Map) {
    throw const ZeroXSignedResponseException(
      'Signed 0x response body is invalid.',
    );
  }
  return decoded.map(
    (key, value) => MapEntry(key.toString(), value as Object?),
  );
}

Map<String, Object?> _map(Object? value, String name) {
  if (value is! Map) throw ZeroXSignedResponseException('$name is missing.');
  return value.map((key, value) => MapEntry(key.toString(), value as Object?));
}

Map<String, String> _stringMap(Object? value) {
  if (value is! Map) return const {};
  return value.map(
    (key, value) =>
        MapEntry(key.toString().toLowerCase(), value.toString().trim()),
  );
}

Uint8List _base64UrlDecode(String value) {
  final normalized = value.replaceAll('-', '+').replaceAll('_', '/');
  return Uint8List.fromList(
    base64.decode(normalized.padRight((normalized.length + 3) ~/ 4 * 4, '=')),
  );
}
