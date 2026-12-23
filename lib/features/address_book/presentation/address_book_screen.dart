import 'dart:async';

import 'package:qwold/core/di/providers.dart';
import 'package:qwold/core/security/app_lock_controller.dart';
import 'package:qwold/features/address_book/data/address_book_network.dart';
import 'package:qwold/features/address_book/data/address_book_store.dart';
import 'package:qwold/features/wallet/presentation/asset_flow_theme.dart';
import 'package:qwold/features/wallet/presentation/qr_code_scanner_screen.dart';
import 'package:qwold/features/wallet/presentation/transfer_form_screen.dart';
import 'package:qwold/l10n/app_text.dart';
import 'package:qwold/shared/widgets/wallet_top_tip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String _t(BuildContext c, String zh, String en, String tw) =>
    walletText(c, zh: zh, en: en, zhTw: tw);

class AddressBookScreen extends StatelessWidget {
  const AddressBookScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const _AddressBookTheme(child: _AddressBookContent());
}

/// Use the shared dual-theme surface with neutral form and error states.
class _AddressBookTheme extends StatelessWidget {
  const _AddressBookTheme({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => AssetFlowTheme(
    child: Builder(
      builder: (context) {
        final theme = Theme.of(context);
        final border = OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: assetColor(context, 0xFF626262)),
        );
        return Theme(
          data: theme.copyWith(
            colorScheme: theme.colorScheme.copyWith(
              error: assetColor(context, 0xFFF5F5F5),
            ),
            appBarTheme: theme.appBarTheme.copyWith(
              surfaceTintColor: Colors.transparent,
              titleTextStyle: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: assetColor(context, 0xFFF5F5F5),
              ),
            ),
            inputDecorationTheme: theme.inputDecorationTheme.copyWith(
              filled: true,
              fillColor: assetColor(context, 0xFF181818),
              enabledBorder: border,
              border: border,
              disabledBorder: border,
              focusedBorder: border.copyWith(
                borderSide: BorderSide(color: assetColor(context, 0xFFF5F5F5)),
              ),
              errorBorder: border,
              focusedErrorBorder: border,
              labelStyle: TextStyle(color: assetColor(context, 0xFFA4A4A4)),
              errorStyle: TextStyle(color: assetColor(context, 0xFFF5F5F5)),
            ),
          ),
          child: child,
        );
      },
    ),
  );
}

class _AddressBookContent extends ConsumerStatefulWidget {
  const _AddressBookContent();
  @override
  ConsumerState<_AddressBookContent> createState() => _AddressBookState();
}

class _AddressBookState extends ConsumerState<_AddressBookContent> {
  late final AppLockController _lock;
  List<AddressBookEntry> _entries = [];
  bool _legacyUnsigned = false;
  final _search = TextEditingController();
  bool _loading = true, _failed = false, _writing = false;
  int _generation = 0;
  bool _accessible = false;
  bool get _canRead => _lock.ready && (!_lock.enabled || _lock.unlocked);

  @override
  void initState() {
    super.initState();
    _lock = ref.read(appLockProvider)..addListener(_lockChanged);
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    await _lock.initialize();
    if (mounted && _canRead && !_accessible) _lockChanged();
  }

  void _lockChanged() {
    if (!mounted) return;
    if (!_canRead) {
      _generation++;
      _accessible = false;
      _search.clear();
      setState(() {
        _entries = [];
        _loading = false;
      });
      // Discard editor snapshots and confirmation dialogs when the app locks.
      final ownRoute = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_canRead && ownRoute != null) {
          Navigator.of(context).popUntil((route) => route == ownRoute);
        }
      });
    } else if (!_accessible) {
      _accessible = true;
      unawaited(_load());
    } else {
      setState(() {});
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _failed = false;
      _legacyUnsigned = false;
    });
    try {
      final values = await ref.read(addressBookStoreProvider).read();
      if (!mounted || !_canRead || generation != _generation) return;
      setState(() {
        _entries = values;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      _legacyUnsigned =
          error is PlatformException && error.code == 'ADDRESS_BOOK_LEGACY';
      setState(() {
        _failed = true;
        _loading = false;
        _entries = [];
      });
    }
  }

  Future<void> _retry() async {
    if (!_canRead || _lock.busy) return;
    if (_legacyUnsigned) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(
            _t(context, '迁移旧地址簿', 'Migrate old address book', '遷移舊地址簿'),
          ),
          content: Text(
            _t(
              context,
              '旧明文地址簿没有防篡改记录，无法确认此前是否被修改。迁移后请逐项核对完整收款地址，再用于转账。是否信任并迁移现有记录？',
              'The old plaintext address book has no integrity record, so prior changes cannot be detected. After migration, check every full recipient address before transferring. Trust and migrate these records?',
              '舊明文地址簿沒有防竄改記錄，無法確認此前是否被修改。遷移後請逐項核對完整收款地址，再用於轉帳。是否信任並遷移現有記錄？',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(_t(context, '取消', 'Cancel', '取消')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(_t(context, '信任并迁移', 'Trust & migrate', '信任並遷移')),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted || !_canRead) return;
    }
    final allowed = await _lock.authorizeAddressBookChange(
      _t(
        context,
        '验证身份以重新打开地址簿',
        'Authenticate to reopen your address book',
        '驗證身分以重新開啟地址簿',
      ),
      forceAuthentication: true,
    );
    if (!allowed || !mounted || !_canRead) return;
    try {
      if (_legacyUnsigned) {
        await ref.read(addressBookStoreProvider).migrateLegacy();
      }
      if (mounted && _canRead) await _load();
    } catch (_) {
      if (mounted) {
        _error(
          _t(
            context,
            '无法读取，原数据已保留',
            'Cannot open. Existing data was retained.',
            '無法讀取，原資料已保留',
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    _lock.removeListener(_lockChanged);
    _search.dispose();
    super.dispose();
  }

  Future<void> _edit([AddressBookEntry? entry]) async {
    final generation = _generation;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _AddressBookTheme(
          child: _AddressEditor(
            entry: entry,
            entries: List.unmodifiable(_entries),
            onSave: (updated) async {
              if (!mounted || !_canRead || generation != _generation) {
                return false;
              }
              return _persist([
                for (final e in _entries)
                  if (e.id != updated.id) e,
                updated,
              ]);
            },
          ),
        ),
      ),
    );
  }

  Future<bool> _persist(List<AddressBookEntry> values) async {
    if (_writing || !_canRead || _failed || _loading) return false;
    final generation = _generation;
    setState(() => _writing = true);
    try {
      await ref.read(addressBookStoreProvider).write(values);
      if (mounted && _canRead && generation == _generation) {
        setState(() => _entries = values);
        WalletTopTip.showSuccess(
          context,
          _t(context, '地址簿已更新', 'Address book updated', '地址簿已更新'),
        );
        return true;
      }
      return false;
    } catch (_) {
      if (mounted) {
        _error(
          _t(
            context,
            '保存失败，原记录已保留。请重试。',
            'Could not save. Existing records were retained. Please retry.',
            '儲存失敗，原記錄已保留。請重試。',
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  void _error(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
  Future<void> _delete([AddressBookEntry? entry]) async {
    final generation = _generation;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          entry == null
              ? _t(c, '清空地址簿？', 'Clear address book?', '清空地址簿？')
              : _t(c, '删除收款地址？', 'Delete recipient?', '刪除收款地址？'),
        ),
        content: Text(
          entry == null
              ? _t(
                  c,
                  '将删除本机全部收款地址，无法恢复。不会影响钱包和资产。',
                  'All recipients on this device will be removed permanently. Wallets and assets are unaffected.',
                  '將刪除本機全部收款地址，無法恢復。不會影響錢包和資產。',
                )
              : '${entry.name}\n${addressBookChains[entry.chain] ?? entry.chain}\n\n${entry.address}${entry.memo.isEmpty ? '' : '\nMemo / Tag: ${entry.memo}'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_t(c, '取消', 'Cancel', '取消')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(_t(c, '确认删除', 'Delete', '確認刪除')),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        !_canRead ||
        generation != _generation) {
      return;
    }
    final success = await _lock.authorizeAddressBookChange(
      _t(
        context,
        '验证身份以删除收款地址',
        'Authenticate to delete recipients',
        '驗證身分以刪除收款地址',
      ),
    );
    if (!success || !mounted || !_canRead || generation != _generation) return;
    if (entry == null) {
      setState(() => _writing = true);
      try {
        await ref.read(addressBookStoreProvider).clear();
        if (mounted && _canRead && generation == _generation) await _load();
      } catch (_) {
        if (mounted) {
          _error(
            _t(
              context,
              '清空未完成，请重试',
              'Could not finish clearing. Please retry.',
              '清空未完成，請重試',
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _writing = false);
      }
    } else {
      await _persist(_entries.where((e) => e.id != entry.id).toList());
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = assetColor(context, 0xFFF5F5F5),
        secondary = assetColor(context, 0xFFA4A4A4);
    final query = _search.text.trim().toLowerCase();
    final values =
        _entries
            .where(
              (e) =>
                  '${e.name} ${e.address} ${addressBookChains[e.chain]} ${e.memo}'
                      .toLowerCase()
                      .contains(query),
            )
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    return Scaffold(
      backgroundColor: assetColor(context, 0xFF0B0B0B),
      appBar: AppBar(
        backgroundColor: assetColor(context, 0xFF0B0B0B),
        foregroundColor: fg,
        title: Text(_t(context, '地址簿', 'Address book', '地址簿')),
        actions: [
          IconButton(
            tooltip: _t(context, '本机地址簿说明', 'About local storage', '本機地址簿說明'),
            icon: const Icon(Icons.info_outline),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                title: Text(_t(c, '仅保存在本机', 'Stored on this device', '僅儲存在本機')),
                content: Text(
                  _t(
                    c,
                    '地址簿由所有钱包共享，不随钱包删除，也不会随钱包恢复。卸载或清除 App 数据后无法恢复。',
                    'Your wallets share this address book. Removing or restoring a wallet does not change it. Uninstalling or clearing app data permanently removes it.',
                    '地址簿由所有錢包共用，不隨錢包刪除，也不會隨錢包恢復。解除安裝或清除 App 資料後無法恢復。',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: Text(_t(c, '知道了', 'Got it', '知道了')),
                  ),
                ],
              ),
            ),
          ),
          if (_entries.isNotEmpty && !_failed && _canRead)
            IconButton(
              key: const Key('clearAddressBook'),
              tooltip: _t(context, '清空地址簿', 'Clear address book', '清空地址簿'),
              onPressed: _writing || _lock.busy ? null : () => _delete(),
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _t(context, '常用收款人', 'YOUR RECIPIENTS', '常用收款人'),
                    style: TextStyle(
                      fontSize: 11,
                      letterSpacing: 1.5,
                      color: secondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _t(
                      context,
                      '所有钱包共享 · 仅保存在本机',
                      'Shared across wallets · On this device only',
                      '所有錢包共用 · 僅儲存在本機',
                    ),
                    style: TextStyle(
                      color: secondary,
                      height: 1.6,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: assetColor(context, 0xFF181818),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _lock.enabled
                              ? Icons.lock_outline
                              : Icons.lock_open_outlined,
                          color: secondary,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _lock.enabled
                                ? _t(
                                    context,
                                    '防篡改校验已启用 · 修改时验证身份',
                                    'Integrity protection on · Authenticate to make changes',
                                    '防竄改驗證已啟用 · 修改時驗證身分',
                                  )
                                : _t(
                                    context,
                                    '防篡改校验始终启用 · 联系人以明文保存在本机',
                                    'Integrity protection always on · Contacts stored locally in plaintext',
                                    '防竄改驗證始終啟用 · 聯絡人以明文儲存在本機',
                                  ),
                            style: TextStyle(color: secondary, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_canRead && !_loading && !_failed && _entries.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: _t(
                      context,
                      '搜索名称或地址',
                      'Search name or address',
                      '搜尋名稱或地址',
                    ),
                    border: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : !_canRead
                  ? _state(
                      Icons.lock_outline,
                      _t(context, '地址簿已锁定', 'Address book locked', '地址簿已鎖定'),
                    )
                  : _failed
                  ? _state(
                      Icons.error_outline,
                      _t(
                        context,
                        '无法读取地址簿，原数据不会被覆盖。',
                        'Cannot open address book. Existing data will not be overwritten.',
                        '無法讀取地址簿，原資料不會被覆寫。',
                      ),
                      retry: true,
                    )
                  : values.isEmpty
                  ? _state(
                      Icons.contact_page_outlined,
                      _entries.isEmpty
                          ? _t(
                              context,
                              '还没有收款地址',
                              'No recipients yet',
                              '尚無收款地址',
                            )
                          : _t(
                              context,
                              '没有匹配的地址',
                              'No matching recipients',
                              '沒有符合的地址',
                            ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: values.length,
                      separatorBuilder: (_, _) => Divider(
                        color: assetColor(context, 0xFF292929),
                        height: 1,
                      ),
                      itemBuilder: (c, index) {
                        final e = values[index];
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 12,
                          ),
                          onTap: _writing || _lock.busy ? null : () => _edit(e),
                          title: Text(
                            e.name,
                            style: TextStyle(
                              color: fg,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 6),
                              Text(
                                addressBookChains[e.chain] ?? e.chain,
                                style: TextStyle(
                                  color: secondary,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                e.address,
                                style: TextStyle(
                                  color: secondary,
                                  fontSize: 13,
                                  height: 1.5,
                                ),
                              ),
                              if (e.memo.isNotEmpty)
                                Text(
                                  'Memo / Tag: ${e.memo}',
                                  style: TextStyle(
                                    color: secondary,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                          trailing: IconButton(
                            tooltip: _t(c, '删除', 'Delete', '刪除'),
                            onPressed: _writing || _lock.busy
                                ? null
                                : () => _delete(e),
                            icon: Icon(Icons.delete_outline, color: secondary),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: FilledButton.icon(
                key: const Key('addRecipient'),
                onPressed:
                    !_canRead || _loading || _failed || _writing || _lock.busy
                    ? null
                    : () => _edit(),
                icon: _writing
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add),
                label: Text(_t(context, '添加收款地址', 'Add recipient', '新增收款地址')),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: assetLight(context)
                      ? Colors.black
                      : const Color(0xFF1A1A1A),
                  foregroundColor: const Color(0xFFF5F5F5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _state(IconData icon, String title, {bool retry = false}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: assetColor(context, 0xFFA4A4A4)),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: assetColor(context, 0xFFA4A4A4),
              height: 1.6,
            ),
          ),
          if (retry)
            TextButton(
              onPressed: _retry,
              child: Text(
                _t(context, '验证并重试', 'Authenticate & retry', '驗證並重試'),
              ),
            ),
        ],
      ),
    ),
  );
}

class _AddressEditor extends ConsumerStatefulWidget {
  const _AddressEditor({
    this.entry,
    required this.entries,
    required this.onSave,
  });
  final Future<bool> Function(AddressBookEntry) onSave;
  final AddressBookEntry? entry;
  final List<AddressBookEntry> entries;
  @override
  ConsumerState<_AddressEditor> createState() => _AddressEditorState();
}

class _AddressEditorState extends ConsumerState<_AddressEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name, _address, _memo;
  late final AppLockController _lock;
  late String _chain;
  bool _saving = false;
  int _generation = 0;
  bool get _canRead => _lock.ready && (!_lock.enabled || _lock.unlocked);
  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _name = TextEditingController(text: entry?.name);
    _address = TextEditingController(text: entry?.address);
    _memo = TextEditingController(text: entry?.memo);
    _chain = entry?.chain ?? 'EVM:1';
    _lock = ref.read(appLockProvider)..addListener(_lockChanged);
  }

  void _lockChanged() {
    if (!mounted) return;
    if (!_canRead) {
      _generation++;
      _name.clear();
      _address.clear();
      _memo.clear();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _lock.removeListener(_lockChanged);
    _name.dispose();
    _address.dispose();
    _memo.dispose();
    super.dispose();
  }

  bool get _hasMemo => {'XRP', 'STELLAR', 'COSMOS', 'TON'}.contains(_chain);
  Future<void> _save() async {
    if (_saving || !_canRead || !_form.currentState!.validate()) return;
    final generation = _generation;
    final entry = AddressBookEntry(
      id: widget.entry?.id ?? AddressBookEntry.newId(),
      name: _name.text.trim(),
      address: _address.text.trim(),
      chain: _chain,
      memo: _hasMemo ? _memo.text.trim() : '',
    );
    if (widget.entries.any(
      (e) => e.id != entry.id && e.sameDestination(entry),
    )) {
      _error(
        _t(
          context,
          '该网络下已保存相同地址和 Memo/Tag',
          'This address and Memo/Tag are already saved for this network',
          '該網路下已儲存相同地址和 Memo/Tag',
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      // Address-book entries have no environment. Accept a valid address in
      // either environment; the transfer form validates the actual destination.
      final sdk = ref.read(blockchainSdkApiProvider);
      final responses = await Future.wait([
        for (final network in ['mainnet', 'testnet'])
          sdk.call('verifyCommonAddress', {
            'code': sdkChainCode(entry.chain, ''),
            'address': entry.address,
            'network': network,
          }),
      ]);
      if (!mounted || !_canRead || generation != _generation) return;
      if (!responses.any(
        (response) => response['data'] == true || response['valid'] == true,
      )) {
        _error(
          _t(
            context,
            '地址与所选网络不匹配，请核对',
            'Address does not match the selected network',
            '地址與所選網路不符，請核對',
          ),
        );
        return;
      }
      final old = widget.entry;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(_t(c, '确认收款信息', 'Confirm recipient', '確認收款資訊')),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (old != null && !old.sameDestination(entry)) ...[
                  Text(_t(c, '原收款信息', 'Previous destination', '原收款資訊')),
                  const SizedBox(height: 8),
                  Text(
                    '${addressBookChains[old.chain] ?? old.chain}\n${old.address}${old.memo.isEmpty ? '' : '\nMemo / Tag: ${old.memo}'}',
                  ),
                  const Divider(),
                ],
                Text(entry.name),
                const SizedBox(height: 8),
                Text(addressBookChains[entry.chain] ?? entry.chain),
                const SizedBox(height: 8),
                Text(entry.address),
                if (entry.memo.isNotEmpty) Text('Memo / Tag: ${entry.memo}'),
                const SizedBox(height: 16),
                Text(
                  _t(
                    c,
                    '请通过可信渠道核对地址。保存不代表收款人已通过安全验证。',
                    'Verify the address through a trusted channel. Saving does not verify the recipient’s safety.',
                    '請透過可信管道核對地址。儲存不代表收款人已通過安全驗證。',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(_t(c, '返回核对', 'Review', '返回核對')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(_t(c, '确认保存', 'Save', '確認儲存')),
            ),
          ],
        ),
      );
      if (confirmed != true ||
          !mounted ||
          !_canRead ||
          generation != _generation) {
        return;
      }
      final authorized = await _lock.authorizeAddressBookChange(
        _t(
          context,
          '验证身份以保存收款地址',
          'Authenticate to save this recipient',
          '驗證身分以儲存收款地址',
        ),
      );
      if (!authorized || !mounted || !_canRead || generation != _generation) {
        return;
      }
      final saved = await widget.onSave(entry);
      if (saved && mounted && _canRead && generation == _generation) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        _error(
          _t(
            context,
            '暂时无法校验地址，请重试。未保存任何更改。',
            'Could not validate the address. Retry; no changes were saved.',
            '暫時無法校驗地址，請重試。未儲存任何變更。',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _error(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
  Future<void> _scan() async {
    final generation = _generation;
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) =>
            QrCodeScannerScreen(networkName: addressBookChains[_chain]!),
      ),
    );
    if (value == null || !mounted || !_canRead || generation != _generation) {
      return;
    }
    // Accept raw addresses only; never silently interpret payment URI parameters.
    _address.text = value.trim();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: assetColor(context, 0xFF0B0B0B),
    appBar: AppBar(
      backgroundColor: assetColor(context, 0xFF0B0B0B),
      foregroundColor: assetColor(context, 0xFFF5F5F5),
      title: Text(
        widget.entry == null
            ? _t(context, '添加收款地址', 'Add recipient', '新增收款地址')
            : _t(context, '编辑收款地址', 'Edit recipient', '編輯收款地址'),
      ),
    ),
    body: SafeArea(
      child: !_canRead
          ? Center(
              child: Text(
                _t(context, '地址簿已锁定', 'Address book locked', '地址簿已鎖定'),
              ),
            )
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    _t(
                      context,
                      '保存前，请核对完整地址与网络',
                      'Check the full address and network before saving',
                      '儲存前，請核對完整地址與網路',
                    ),
                    style: TextStyle(
                      color: assetColor(context, 0xFFA4A4A4),
                      height: 1.6,
                    ),
                  ),
                  const SizedBox(height: 24),
                  TextFormField(
                    key: const Key('recipientName'),
                    controller: _name,
                    enabled: !_saving,
                    maxLength: 60,
                    decoration: InputDecoration(
                      labelText: _t(context, '名称', 'Name', '名稱'),
                      border: const OutlineInputBorder(),
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? _t(context, '请输入名称', 'Enter a name', '請輸入名稱')
                        : null,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _chain,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: _t(context, '网络', 'Network', '網路'),
                      border: const OutlineInputBorder(),
                    ),
                    items: addressBookChains.entries
                        .map(
                          (e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(e.value),
                          ),
                        )
                        .toList(),
                    onChanged: _saving
                        ? null
                        : (v) => setState(() {
                            _chain = v!;
                            _memo.clear();
                          }),
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    key: const Key('recipientAddress'),
                    controller: _address,
                    enabled: !_saving,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 512,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: _t(
                        context,
                        '收款地址',
                        'Recipient address',
                        '收款地址',
                      ),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        onPressed: _saving ? null : _scan,
                        tooltip: _t(context, '扫码', 'Scan', '掃碼'),
                        icon: const Icon(Icons.qr_code_scanner_outlined),
                      ),
                    ),
                    validator: (v) =>
                        v == null ||
                            v.trim().isEmpty ||
                            RegExp(r'\s').hasMatch(v.trim())
                        ? _t(
                            context,
                            '请输入有效地址',
                            'Enter a valid address',
                            '請輸入有效地址',
                          )
                        : null,
                  ),
                  if (_hasMemo) ...[
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _memo,
                      enabled: !_saving,
                      maxLength: 128,
                      decoration: InputDecoration(
                        labelText: 'Memo / Tag',
                        helperText: _t(
                          context,
                          '按收款方要求填写；无要求可留空',
                          'Use the recipient’s required memo; otherwise leave blank',
                          '按收款方要求填寫；無要求可留空',
                        ),
                        helperMaxLines: 2,
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          _chain == 'XRP' &&
                              v != null &&
                              v.trim().isNotEmpty &&
                              (int.tryParse(v.trim()) == null ||
                                  int.parse(v.trim()) < 0 ||
                                  int.parse(v.trim()) > 4294967295)
                          ? _t(
                              context,
                              'Tag 必须为 0–4294967295 的整数',
                              'Tag must be an integer from 0 to 4294967295',
                              'Tag 必須為 0–4294967295 的整數',
                            )
                          : null,
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _saving || _lock.busy ? null : _save,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      backgroundColor: assetLight(context)
                          ? Colors.black
                          : const Color(0xFF1A1A1A),
                      foregroundColor: const Color(0xFFF5F5F5),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _saving
                        ? const SizedBox.square(
                            dimension: 20,
                            child: Icon(Icons.more_horiz),
                          )
                        : Text(_t(context, '核对并保存', 'Review & save', '核對並儲存')),
                  ),
                ],
              ),
            ),
    ),
  );
}
