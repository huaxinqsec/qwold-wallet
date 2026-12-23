import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/data/models/wallet_models.dart';
import 'package:qwold/core/network/wallet_address_sync_client.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final entry in [
    (platform: TargetPlatform.android, source: 'A', agent: 'Android'),
    (platform: TargetPlatform.iOS, source: 'I', agent: 'iPhone'),
  ]) {
    test(
      '${entry.platform.name} registration sends signed platform and readable UA',
      () async {
        debugDefaultTargetPlatformOverride = entry.platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final handling = server.first.then((request) async {
          expect(request.uri.path, '/api/nova-app-client/register');
          expect(
            request.headers.value(HttpHeaders.userAgentHeader),
            'Qwold ${entry.agent}',
          );
          final params = Uri.splitQueryString(
            await utf8.decoder.bind(request).join(),
          );
          expect(params['sourceApp'], entry.source);
          expect(params['network'], 'mainnet');
          final keys = params.keys.toList()..sort();
          String sign(Map<String, String> values) => sha1
              .convert(
                utf8.encode(
                  base64Encode(
                    utf8.encode(
                      '${keys.map((key) => values[key]!).join()}s2fnect',
                    ),
                  ),
                ),
              )
              .toString();
          expect(request.headers.value('token'), sign(params));
          expect(
            sign({...params, 'sourceApp': entry.source == 'A' ? 'I' : 'A'}),
            isNot(sign(params)),
          );
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"code":200}');
          await request.response.close();
        });
        final client = HttpWalletAddressSyncClient(
          AppConfig(
            environment: AppEnvironment.development,
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}/api/'),
            network: 'mainnet',
          ),
        );
        await client.registerWallet(
          walletId: 'wallet12345678',
          publicKey: 'public-key',
          network: WalletNetwork.mainnet,
          addressPayload: {'eth': '0x123'},
        );
        await handling;
      },
    );
  }
}
