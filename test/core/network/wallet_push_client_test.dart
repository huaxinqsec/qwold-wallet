import 'dart:convert';
import 'dart:io';

import 'package:qwold/core/config/app_config.dart';
import 'package:qwold/core/network/wallet_address_sync_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final register in [true, false]) {
    final operation = register ? 'register' : 'unregister';
    for (final scenario in [
      (
        status: 502,
        type: ContentType.html,
        body: '<html>private-device-token</html>',
        reason: 'http_error',
      ),
      (
        status: 200,
        type: ContentType.html,
        body: '<html>private-device-token</html>',
        reason: 'invalid_json',
      ),
      (status: 200, type: ContentType.json, body: '', reason: 'invalid_json'),
      (
        status: 200,
        type: ContentType.json,
        body: '[]',
        reason: 'invalid_envelope',
      ),
      (
        status: 200,
        type: ContentType.json,
        body: '{"msg":"missing code"}',
        reason: 'invalid_envelope',
      ),
      (
        status: 200,
        type: ContentType.json,
        body: '{"code":601}',
        reason: 'api_rejected',
      ),
      (status: 200, type: ContentType.json, body: '{"code":200}', reason: null),
    ]) {
      test('$operation handles ${scenario.status} ${scenario.body}', () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final handling = server.first.then((request) async {
          expect(request.uri.path, '/api/nova-push/devices/$operation');
          expect(
            request.headers.value(HttpHeaders.acceptHeader),
            'application/json',
          );
          final params = Uri.splitQueryString(
            await utf8.decoder.bind(request).join(),
          );
          expect(params['walletId'], 'wallet');
          expect(params['deviceToken'], 'private-device-token');
          expect(params['platform'], register ? 'APNS_SANDBOX' : null);
          expect(request.headers.value('token'), isNotEmpty);
          request.response.statusCode = scenario.status;
          request.response.headers.contentType = scenario.type;
          request.response.write(scenario.body);
          await request.response.close();
        });
        final client = HttpWalletAddressSyncClient(
          AppConfig(
            environment: AppEnvironment.development,
            apiBaseUri: Uri.parse('http://127.0.0.1:${server.port}/api/'),
            network: 'testnet',
          ),
        );
        final result = client.updatePushDevice(
          walletId: 'wallet',
          provider: 'APNS_SANDBOX',
          deviceToken: 'private-device-token',
          register: register,
        );
        if (scenario.reason == null) {
          await result;
        } else {
          await expectLater(
            result,
            throwsA(
              isA<PushDeviceSyncException>()
                  .having((error) => error.operation, 'operation', operation)
                  .having(
                    (error) => error.statusCode,
                    'status',
                    scenario.status,
                  )
                  .having(
                    (error) => error.contentType,
                    'content type',
                    scenario.type.mimeType,
                  )
                  .having((error) => error.reason, 'reason', scenario.reason)
                  .having(
                    (error) => error.businessCode,
                    'business code',
                    scenario.reason == 'api_rejected' ? 601 : null,
                  )
                  .having(
                    (error) => error.toString(),
                    'safe error',
                    isNot(contains('private-device-token')),
                  ),
            ),
          );
        }
        await handling;
      });
    }
  }
}
