import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Installation-scoped storage. Native implementations exclude it from backups.
final addressBookStoreProvider = Provider<AddressBookStore>(
  (ref) => AddressBookStore(),
);

class AddressBookStore {
  static const channel = MethodChannel(
    'com.huaxin.wallet.qwold/address_book',
  );

  Future<List<AddressBookEntry>> read() async {
    final bytes = await channel.invokeMethod<Uint8List>('read');
    if (bytes == null) return [];
    final document = jsonDecode(utf8.decode(bytes));
    if (document is! Map ||
        document['version'] != 1 ||
        document['entries'] is! List) {
      throw const FormatException('Invalid address book');
    }
    final entries = (document['entries'] as List)
        .map(
          (e) => AddressBookEntry.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
    if (entries.map((e) => e.id).toSet().length != entries.length) {
      throw const FormatException('Duplicate address book IDs');
    }
    return entries;
  }

  Future<void> write(List<AddressBookEntry> entries) =>
      channel.invokeMethod<void>('write', {
        'data': Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'version': 1,
              'entries': entries.map((e) => e.toJson()).toList(),
            }),
          ),
        ),
      });

  /// Explicitly trust unsigned v1 data after review and native authentication.
  Future<void> migrateLegacy() => channel.invokeMethod<void>('migrateLegacy');
  Future<bool> authenticate(String reason) async =>
      await channel.invokeMethod<bool>('authenticate', {'reason': reason}) ??
      false;
  Future<void> clear() => channel.invokeMethod<void>('clear');
  Future<void> endSession() => channel.invokeMethod<void>('endSession');
}

class AddressBookEntry {
  const AddressBookEntry({
    required this.id,
    required this.name,
    required this.address,
    required this.chain,
    this.memo = '',
  });
  final String id, name, address, chain, memo;
  static String newId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  factory AddressBookEntry.fromJson(Map<String, dynamic> value) {
    final entry = AddressBookEntry(
      id: value['id'] as String,
      name: value['name'] as String,
      address: value['address'] as String,
      chain: value['chain'] as String,
      memo: value['memo'] as String? ?? '',
    );
    if (entry.id.isEmpty ||
        entry.name.trim().isEmpty ||
        entry.name.length > 60 ||
        entry.address.isEmpty ||
        entry.address.length > 512 ||
        entry.chain.isEmpty ||
        entry.memo.length > 128) {
      throw const FormatException('Invalid address book entry');
    }
    return entry;
  }
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'address': address,
    'chain': chain,
    'memo': memo,
  };
  bool sameDestination(AddressBookEntry other) =>
      chain == other.chain &&
      (chain.startsWith('EVM:') || chain == 'ETC'
          ? address.toLowerCase() == other.address.toLowerCase()
          : address == other.address) &&
      memo == other.memo;
}
