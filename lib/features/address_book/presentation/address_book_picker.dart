import 'dart:async';

import 'package:qwold/core/security/app_lock_controller.dart';
import 'package:qwold/features/address_book/data/address_book_network.dart';
import 'package:qwold/features/address_book/data/address_book_store.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String _t(BuildContext c, String zh, String en, String tw) =>
    walletText(c, zh: zh, en: en, zhTw: tw);

Future<AddressBookEntry?> showAddressBookPicker(
  BuildContext context, {
  required String networkIdentity,
  required String networkName,
}) => showModalBottomSheet<AddressBookEntry>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: (_) => AssetFlowTheme(
    child: _AddressBookPicker(
      networkIdentity: networkIdentity,
      networkName: networkName,
    ),
  ),
);

class _AddressBookPicker extends ConsumerStatefulWidget {
  const _AddressBookPicker({
    required this.networkIdentity,
    required this.networkName,
  });
  final String networkIdentity, networkName;
  @override
  ConsumerState<_AddressBookPicker> createState() => _AddressBookPickerState();
}

class _AddressBookPickerState extends ConsumerState<_AddressBookPicker> {
  late final AppLockController _lock;
  final _search = TextEditingController();
  List<AddressBookEntry> _entries = [];
  bool _loading = true, _failed = false, _closing = false;
  int _generation = 0;
  bool get _accessible => _lock.ready && (!_lock.enabled || _lock.unlocked);
  @override
  void initState() {
    super.initState();
    _lock = ref.read(appLockProvider)..addListener(_lockChanged);
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    await _lock.initialize();
    if (mounted) await _load();
  }

  void _lockChanged() {
    if (!mounted || _accessible || _closing) return;
    _generation++;
    _closing = true;
    _search.clear();
    setState(() => _entries = []);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _load() async {
    final generation = ++_generation;
    if (!_accessible) {
      _lockChanged();
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      // Filter by chain only. The transfer form validates the active environment.
      final all = widget.networkIdentity.isNotEmpty
          ? await ref.read(addressBookStoreProvider).read()
          : <AddressBookEntry>[];
      if (!mounted || !_accessible || generation != _generation) return;
      setState(() {
        _entries =
            all
                .where(
                  (entry) =>
                      addressBookNetworkIdentity(entry.chain) ==
                      widget.networkIdentity,
                )
                .toList()
              ..sort(
                (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
              );
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _failed = true;
        _loading = false;
        _entries = [];
      });
    }
  }

  Future<void> _select(AddressBookEntry entry) async {
    if (!_accessible || _closing || _loading) return;
    final generation = _generation;
    setState(() => _loading = true);
    try {
      final current = await ref.read(addressBookStoreProvider).read();
      final matches = current.where(
        (e) =>
            e.id == entry.id &&
            e.name == entry.name &&
            e.sameDestination(entry),
      );
      if (!mounted || !_accessible || _closing || generation != _generation) {
        return;
      }
      if (matches.length != 1) throw StateError('Recipient changed');
      _closing = true;
      Navigator.pop(context, matches.single);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _entries = [];
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  void dispose() {
    _generation++;
    _lock.removeListener(_lockChanged);
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final secondary = assetColor(context, 0xFFA4A4A4);
    final primary = assetColor(context, 0xFFF5F5F5);
    final query = _search.text.trim().toLowerCase();
    final entries = _entries
        .where(
          (entry) =>
              '${entry.name} ${entry.address}'.toLowerCase().contains(query),
        )
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .76,
        child: Material(
          color: assetColor(context, 0xFF181818),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 12),
                    width: 32,
                    height: 4,
                    decoration: BoxDecoration(
                      color: assetColor(context, 0xFF626262),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _t(context, '选择收款地址', 'Choose recipient', '選擇收款地址'),
                          style: TextStyle(
                            color: primary,
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: _t(context, '关闭', 'Close', '關閉'),
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(Icons.close, color: secondary),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  child: Row(
                    children: [
                      Icon(Icons.hub_outlined, size: 18, color: secondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _t(
                            context,
                            '仅显示 ${widget.networkName} 网络地址',
                            '${widget.networkName} recipients only',
                            '僅顯示 ${widget.networkName} 網路地址',
                          ),
                          style: TextStyle(
                            color: secondary,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!_loading && !_failed && _entries.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: TextField(
                      key: const Key('addressBookPickerSearch'),
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(color: primary),
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: Icon(Icons.search, color: secondary),
                        hintText: _t(
                          context,
                          '搜索名称或地址',
                          'Search name or address',
                          '搜尋名稱或地址',
                        ),
                        hintStyle: TextStyle(color: secondary, fontSize: 14),
                        filled: true,
                        fillColor: assetColor(context, 0xFF111111),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(
                            color: assetColor(context, 0xFF626262),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: primary),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _failed
                      ? _state(
                          Icons.error_outline,
                          _t(
                            context,
                            '无法读取地址簿',
                            'Cannot open address book',
                            '無法讀取地址簿',
                          ),
                          _t(
                            context,
                            '请重新解锁 App 后重试，原数据不会被覆盖。',
                            'Unlock the app again and retry. Existing data will not be overwritten.',
                            '請重新解鎖 App 後重試，原資料不會被覆寫。',
                          ),
                          retry: true,
                        )
                      : entries.isEmpty
                      ? _state(
                          Icons.contact_page_outlined,
                          query.isNotEmpty
                              ? _t(
                                  context,
                                  '没有匹配的地址',
                                  'No matching recipients',
                                  '沒有符合的地址',
                                )
                              : _t(
                                  context,
                                  '暂无可用地址',
                                  'No recipients available',
                                  '暫無可用地址',
                                ),
                          query.isNotEmpty
                              ? _t(
                                  context,
                                  '尝试其他名称或地址',
                                  'Try another name or address',
                                  '嘗試其他名稱或地址',
                                )
                              : _t(
                                  context,
                                  '可前往设置 → 地址簿，添加当前网络的收款地址。',
                                  'Add recipients for this network in Settings → Address book.',
                                  '可前往設定 → 地址簿，新增目前網路的收款地址。',
                                ),
                        )
                      : ListView.separated(
                          key: const Key('addressBookPickerList'),
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                          itemCount: entries.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            color: assetColor(context, 0xFF292929),
                          ),
                          itemBuilder: (c, index) {
                            final entry = entries[index];
                            final selectable = entry.memo.isEmpty;
                            return ListTile(
                              key: ValueKey('pickRecipient-${entry.id}'),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 12,
                              ),
                              onTap: selectable ? () => _select(entry) : null,
                              title: Text(
                                entry.name,
                                style: TextStyle(
                                  color: primary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 8),
                                  Text(
                                    entry.address,
                                    style: TextStyle(
                                      color: secondary,
                                      fontSize: 13,
                                      height: 1.5,
                                    ),
                                  ),
                                  if (!selectable) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      _t(
                                        c,
                                        '需填写 Memo/Tag，当前转账表单暂不支持',
                                        'Requires Memo/Tag, which this transfer form does not support yet',
                                        '需填寫 Memo/Tag，目前轉帳表單暫不支援',
                                      ),
                                      style: TextStyle(
                                        color: secondary,
                                        fontSize: 12,
                                        height: 1.5,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              trailing: Icon(
                                selectable
                                    ? Icons.arrow_forward_rounded
                                    : Icons.info_outline,
                                size: 20,
                                color: secondary,
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _state(
    IconData icon,
    String title,
    String description, {
    bool retry = false,
  }) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(height: 24),
        Icon(icon, size: 40, color: assetColor(context, 0xFFA4A4A4)),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: assetColor(context, 0xFFF5F5F5),
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          description,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: assetColor(context, 0xFFA4A4A4),
            fontSize: 13,
            height: 1.6,
          ),
        ),
        if (retry)
          TextButton(
            onPressed: _load,
            child: Text(_t(context, '重试', 'Retry', '重試')),
          ),
      ],
    ),
  );
}
