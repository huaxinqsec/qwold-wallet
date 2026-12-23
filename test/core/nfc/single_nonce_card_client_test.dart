import 'dart:typed_data';

import 'package:qwold/core/nfc/platform/wallet_nfc_platform.dart';
import 'package:qwold/core/nfc/protocol/apdu.dart';
import 'package:qwold/core/nfc/protocol/hex_codec.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_card_client.dart';
import 'package:qwold/core/nfc/protocol/single_nonce_models.dart';
import 'package:qwold/core/nfc/protocol/wallet_secure_channel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('forwards successful card operation when closing the session', () async {
    final transport = _ScriptedTransport([]);

    await SingleNonceCardClient(transport)
        .close(successful: true, successMessage: NfcSuccessMessage.read);

    expect(transport.stopped, isTrue);
    expect(transport.stopSuccessful, isTrue);
    expect(transport.stopSuccessMessage, NfcSuccessMessage.read);
  });

  test(
    'connect initializes and accepts protocol-v17 production card',
    () async {
      final transport = _ScriptedTransport([
        hexToBytes('9000'),
        hexToBytes('11202060000000019000'),
        for (var step = 1; step <= 5; step++)
          Uint8List.fromList([step, 0x90, 0]),
      ]);

      final session = await SingleNonceCardClient(
        transport,
        secureChannelEstablisher: (_) async =>
            _PlaintextTestMessenger(transport),
      ).connectAndSelect();

      expect(session.identifier, '0102');
      expect(bytesToHex(transport.commands[0]), '00A404000768756178696E01');
      expect(bytesToHex(transport.commands[1]), '8010000000');
      expect(bytesToHex(transport.commands[6]), '8070050000');
      expect(transport.stopped, isFalse);
    },
  );

  test('connect closes session when capability validation fails', () async {
    final transport = _ScriptedTransport([
      hexToBytes('9000'),
      hexToBytes('0B202040010103019000'),
    ]);

    await expectLater(
      SingleNonceCardClient(transport).connectAndSelect(),
      throwsStateError,
    );
    expect(transport.stopped, isTrue);
  });

  test('card status word becomes a typed protocol exception', () async {
    final transport = _ScriptedTransport([hexToBytes('63C39000')]);
    // Remove the success status so the raw response is exactly 63C3.
    transport.responses[0] = hexToBytes('63C3');

    await expectLater(
      _testClient(transport).sendRaw(ApduCommand(instruction: 0x22)),
      throwsA(
        isA<CardStatusException>()
            .having((error) => error.statusWord, 'statusWord', '63C3')
            .having((error) => error.instruction, 'instruction', '22'),
      ),
    );
  });

  test(
    'wallet, recovery and rotation responses use byte-exact offsets',
    () async {
      final wallet = [2, 0, 7, ...List<int>.generate(32, (i) => i)];
      final recovery = [
        3,
        0,
        9,
        ...List<int>.filled(32, 0x11),
        ...List<int>.filled(33, 0x22),
        ...List<int>.filled(32, 0x33),
      ];
      final rotation = [
        1,
        ...List<int>.filled(32, 0x44),
        0,
        9,
        0,
        10,
        1,
        1,
        2,
        3,
        4,
      ];
      final transport = _ScriptedTransport([
        Uint8List.fromList([...wallet, 0x90, 0]),
        Uint8List.fromList([...recovery, 0x90, 0]),
        Uint8List.fromList([...rotation, 0x90, 0]),
      ]);
      final client = _testClient(transport);

      final walletInfo = await client.getWalletInfo();
      final share = await client.getRecoveryShare(9);
      final status = await client.getRotationStatus();

      expect(walletInfo.cardIndex, 2);
      expect(walletInfo.keyVersion, 7);
      expect(
        bytesToHex(walletInfo.publicKey),
        bytesToHex(List.generate(32, (i) => i)),
      );
      expect(share.cardIndex, 3);
      expect(share.secp256k1PublicKey.length, 33);
      expect(status.inactiveVersion, 10);
      expect(bytesToHex(status.rotationId), '01020304');
    },
  );

  test('recovery v2 uses two-card ticket and grant APDUs', () async {
    final prepared = <int>[
      1,
      0,
      7,
      ...List<int>.filled(16, 0x11),
      ...List<int>.filled(32, 0x22),
      ...List<int>.filled(32, 0x33),
      ...List<int>.filled(32, 0x44),
    ];
    final completed = <int>[
      2,
      0,
      7,
      ...List<int>.filled(16, 0x55),
      ...List<int>.filled(32, 0x66),
      ...List<int>.filled(33, 0x02),
      ...List<int>.filled(32, 0x77),
      ...List<int>.filled(32, 0x88),
      ...List<int>.filled(32, 0x99),
      ...List<int>.filled(32, 0xaa),
    ];
    Uint8List success(List<int> data) => Uint8List.fromList([...data, 0x90, 0]);
    final transport = _ScriptedTransport([
      success(prepared),
      success(completed),
      success(const []),
    ]);
    final client = _testClient(transport);
    final sessionId = List<int>.filled(16, 1);
    final appNonce = List<int>.filled(32, 2);

    final ticket = await client.prepareRecoveryV2(
      sessionId: sessionId,
      appNonce: appNonce,
      keyVersion: 7,
    );
    final authorization = await client.completeRecoveryV2(
      sessionId: sessionId,
      appNonce: appNonce,
      firstCard: ticket,
    );
    await client.authorizeRecoveryGrant(
      sessionId: sessionId,
      appNonce: appNonce,
      keyVersion: 7,
      grant: authorization.grant,
    );

    expect(ticket.cardIndex, 1);
    expect(authorization.cardIndex, 2);
    expect(authorization.recoveryAuthKey.length, 32);
    expect(bytesToHex(transport.commands[0]).substring(0, 10), '802C000032');
    expect(bytesToHex(transport.commands[1]).substring(0, 10), '802D000063');
    expect(bytesToHex(transport.commands[2]).substring(0, 10), '802E000052');
  });

  test('PIN commands match Kotlin byte layout and parse status', () async {
    final creationStatus = [
      ..._cardStatus(walletState: 2, cardIndex: 1),
      1,
      0,
      2,
      ...List<int>.filled(32, 0x11),
      1,
      0,
      2,
      ...List<int>.filled(33, 0x02),
      2,
      1,
      0,
      5,
      0,
      0,
      2,
    ];
    final transport = _ScriptedTransport([
      Uint8List.fromList([...creationStatus, 0x90, 0]),
      hexToBytes('9000'),
      hexToBytes('0101050000029000'),
      hexToBytes('9000'),
      hexToBytes('0101050000039000'),
    ]);
    final client = _testClient(transport);
    final unblockKey = Uint8List.fromList(List.filled(32, 0xaa));

    await client.setPin('123456', unblockKey, version: 2);
    final verified = await client.verifyPin('123456');
    final changed = await client.changePin('654321', 3);

    expect(
      bytesToHex(transport.commands[0]),
      '8021000029000206313233343536${List.filled(32, 'AA').join()}',
    );
    expect(bytesToHex(transport.commands[1]), '8022000006313233343536');
    expect(bytesToHex(transport.commands[2]), '8020000000');
    expect(verified.validated, isTrue);
    expect(verified.retriesRemaining, 5);
    expect(verified.version, 2);
    expect(bytesToHex(transport.commands[3]), '8023000009000306363534333231');
    expect(bytesToHex(transport.commands[4]), '8020000000');
    expect(changed.version, 3);
  });

  test('resetCard sends the WIPE instruction', () async {
    final transport = _ScriptedTransport([hexToBytes('9000')]);
    final client = _testClient(transport);

    await client.resetCard();

    expect(bytesToHex(transport.commands[0]), '8050000000');
  });

  test('PIN commands reject weak input before NFC', () async {
    final client = SingleNonceCardClient(_ScriptedTransport([]));
    await expectLater(client.verifyPin('12345'), throwsArgumentError);
    await expectLater(
      client.setPin('123456', Uint8List(31)),
      throwsArgumentError,
    );
    await expectLater(client.changePin('12345', 2), throwsArgumentError);
  });

  test('card password commands accept printable ASCII characters', () async {
    final transport = _ScriptedTransport([
      hexToBytes('9000'),
      hexToBytes('0101050000029000'),
      hexToBytes('9000'),
      hexToBytes('0101050000029000'),
    ]);
    final client = _testClient(transport);

    await client.verifyPin('Ab12!@');
    await client.changePin('New#1234', 2);

    expect(bytesToHex(transport.commands[0]), '8022000006416231322140');
    expect(bytesToHex(transport.commands[1]), '8020000000');
    expect(
      bytesToHex(transport.commands[2]),
      '802300000B0002084E65772331323334',
    );
    expect(bytesToHex(transport.commands[3]), '8020000000');
  });

  test('creation APDUs match current protocol byte layout', () async {
    final init = <int>[
      0x12,
      0x34,
      1,
      0,
      1,
      ...List<int>.filled(32, 0x11),
      ...List<int>.filled(32, 0x22),
      ...List<int>.filled(32, 0x33),
      ...List<int>.filled(32, 0x44),
      ...List<int>.filled(32, 0x55),
    ];
    final walletInfo = [2, 0, 1, ...List<int>.filled(32, 0x22)];
    final secpPackage = <int>[
      0x56,
      0x78,
      2,
      0,
      1,
      ...List<int>.filled(33, 0x02),
      ...List<int>.filled(32, 0x55),
      ...List<int>.filled(32, 0x66),
      ...List<int>.filled(32, 0x77),
    ];
    final secpInfo = [2, 0, 1, ...List<int>.filled(33, 0x02), 2];
    Uint8List success(List<int> data) => Uint8List.fromList([...data, 0x90, 0]);
    final transport = _ScriptedTransport([
      success(init),
      success(const []),
      success(walletInfo),
      success(secpPackage),
      success(const []),
      success(secpInfo),
      success(secpInfo),
      success(const []),
    ]);
    final client = _testClient(transport);

    final initialized = await client.initWallet();
    await client.acknowledgeInit(initialized.initSession);
    await client.importWalletPackage(
      cardIndex: 2,
      keyVersion: 1,
      cardShareLe: List.filled(32, 0x11),
      publicKey: List.filled(32, 0x22),
      recoveryShareLe: List.filled(32, 0x33),
      recoveryAuthKey: List.filled(32, 0x55),
    );
    final package = await client.getPendingSecp256k1(2);
    await client.acknowledgeSecp256k1Init(package.initSession);
    await client.importSecp256k1(
      cardIndex: 2,
      keyVersion: 1,
      publicKey: List.filled(33, 0x02),
      cardShareD1Be: List.filled(32, 0x55),
    );
    await client.getSecp256k1Info();
    await client.syncUnblockKey(List.filled(32, 0xaa));

    expect(bytesToHex(transport.commands[0]), '8060010000');
    expect(bytesToHex(transport.commands[1]), '80620000021234');
    expect(bytesToHex(transport.commands[2]).substring(0, 10), '8066020082');
    expect(bytesToHex(transport.commands[3]), '8072020000');
    expect(bytesToHex(transport.commands[4]), '80730000025678');
    expect(bytesToHex(transport.commands[5]).substring(0, 10), '8074020043');
    expect(bytesToHex(transport.commands[6]), '8075000000');
    expect(
      bytesToHex(transport.commands[7]),
      '8027000020${List.filled(32, 'AA').join()}',
    );
  });

  test(
    'creation status and finalization use merged protocol commands',
    () async {
      final status = [
        ..._cardStatus(walletState: 2, cardIndex: 1),
        1,
        0,
        1,
        ...List<int>.filled(32, 0x11),
        1,
        0,
        1,
        ...List<int>.filled(33, 0x02),
        2,
        1,
        0,
        5,
        0,
        0,
        1,
      ];
      final transport = _ScriptedTransport([
        Uint8List.fromList([...status, 0x90, 0]),
        Uint8List.fromList([...status, 0x90, 0]),
      ]);
      final client = _testClient(transport);

      final read = await client.getCreationStatus();
      final finalized = await client.finalizeCreation(
        initSession: const [0x12, 0x34],
        secpInitSession: const [0x56, 0x78],
        pin: '123456',
        unblockKey: Uint8List.fromList(List.filled(32, 0xaa)),
      );

      expect(read.card.walletState, SingleNonceWalletState.ready);
      expect(finalized.pin.initialized, isTrue);
      expect(bytesToHex(transport.commands[0]), '807A000000');
      expect(
        bytesToHex(transport.commands[1]),
        '807B00002D12345678000106313233343536${List.filled(32, 'AA').join()}',
      );
    },
  );
}

List<int> _cardStatus({required int walletState, int cardIndex = 0}) => [
  0x11,
  1,
  walletState,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  cardIndex,
  0,
  1,
  0,
  0,
  0,
  0,
];

SingleNonceCardClient _testClient(_ScriptedTransport transport) =>
    SingleNonceCardClient.withSecureMessenger(
      transport,
      _PlaintextTestMessenger(transport),
    );

class _PlaintextTestMessenger implements SecureApduMessenger {
  _PlaintextTestMessenger(this.transport);

  final _ScriptedTransport transport;

  @override
  Future<ApduResponse> send(ApduCommand command) async =>
      ApduResponse.decode(await transport.transceive(command.encode()));

  @override
  void close() {}
}

class _ScriptedTransport implements WalletNfcPlatform {
  _ScriptedTransport(this.responses);

  final List<Uint8List> responses;
  final List<Uint8List> commands = [];
  bool stopped = false;
  bool? stopSuccessful;
  NfcSuccessMessage? stopSuccessMessage;

  @override
  NfcSessionState sessionState = NfcSessionState.idle;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> isEnabled() async => true;

  @override
  Future<NfcCardSession> startSession({Duration? timeout}) async {
    sessionState = NfcSessionState.connected;
    return const NfcCardSession(
      identifier: '0102',
      maxTransceiveLength: 261,
      extendedLengthSupported: false,
    );
  }

  @override
  Future<void> stopSession({
    bool successful = false,
    NfcSuccessMessage successMessage = NfcSuccessMessage.readWrite,
    String? failureReason,
  }) async {
    stopped = true;
    stopSuccessful = successful;
    stopSuccessMessage = successMessage;
    sessionState = NfcSessionState.closed;
  }

  @override
  Future<Uint8List> transceive(Uint8List command) async {
    commands.add(Uint8List.fromList(command));
    return responses.removeAt(0);
  }
}
