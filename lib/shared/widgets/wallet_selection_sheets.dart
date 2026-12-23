import 'package:qwold/app/theme/app_theme.dart';
import 'package:qwold/shared/widgets/wallet_bottom_sheet.dart';
import 'package:qwold/shared/widgets/wallet_form_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class WalletAddressOption {
  const WalletAddressOption({
    required this.address,
    required this.type,
    required this.balance,
    required this.fiatBalance,
  });

  final String address;
  final String type;
  final String balance;
  final String fiatBalance;
}

Future<WalletAddressOption?> showWalletAddressSheet({
  required BuildContext context,
  required String title,
  required List<WalletAddressOption> options,
  WalletAddressOption? selected,
  bool showSelection = true,
  ValueChanged<WalletAddressOption>? onCopied,
}) {
  return showWalletBottomSheet<WalletAddressOption>(
    context: context,
    builder: (sheetContext) => WalletBottomSheetFrame(
      title: title,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * .65,
        ),
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: options.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final option = options[index];
            final isSelected = showSelection && option == selected;
            return Material(
              color: AppColors.background,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.small),
                side: BorderSide(
                  color: isSelected
                      ? AppColors.primary
                      : const Color(0xFFDAE0E5),
                ),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadii.small),
                onTap: () => Navigator.of(context).pop(option),
                child: Padding(
                  padding: const EdgeInsets.all(15),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              option.type,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    option.address,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFF616366),
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: option.address),
                                    );
                                    onCopied?.call(option);
                                  },
                                  borderRadius: BorderRadius.circular(4),
                                  child: Container(
                                    width: 20,
                                    height: 20,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF0F3F7),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Icon(Icons.copy, size: 14),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            option.balance,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontSize: 17),
                          ),
                          Text(
                            option.fiatBalance,
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                      if (showSelection) ...[
                        const SizedBox(width: 8),
                        Icon(
                          isSelected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          size: 24,
                          color: isSelected
                              ? AppColors.primary
                              : const Color(0xFF797C80),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

Future<T?> showWalletSearchSelectionSheet<T>({
  required BuildContext context,
  required String title,
  required String placeholder,
  required List<T> options,
  required bool Function(T option, String query) matches,
  required String Function(T option) titleBuilder,
  required bool Function(T option) isSelected,
  Widget Function(T option)? iconBuilder,
  T? leadingOption,
}) {
  return showWalletBottomSheet<T>(
    context: context,
    builder: (_) => _WalletSearchSelectionSheet<T>(
      title: title,
      placeholder: placeholder,
      options: options,
      matches: matches,
      titleBuilder: titleBuilder,
      isSelected: isSelected,
      iconBuilder: iconBuilder,
      leadingOption: leadingOption,
    ),
  );
}

class _WalletSearchSelectionSheet<T> extends StatefulWidget {
  const _WalletSearchSelectionSheet({
    required this.title,
    required this.placeholder,
    required this.options,
    required this.matches,
    required this.titleBuilder,
    required this.isSelected,
    required this.iconBuilder,
    required this.leadingOption,
  });

  final String title;
  final String placeholder;
  final List<T> options;
  final bool Function(T option, String query) matches;
  final String Function(T option) titleBuilder;
  final bool Function(T option) isSelected;
  final Widget Function(T option)? iconBuilder;
  final T? leadingOption;

  @override
  State<_WalletSearchSelectionSheet<T>> createState() =>
      _WalletSearchSelectionSheetState<T>();
}

class _WalletSearchSelectionSheetState<T>
    extends State<_WalletSearchSelectionSheet<T>> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _search.text.isEmpty
        ? widget.options
        : widget.options
              .where((option) => widget.matches(option, _search.text))
              .toList(growable: false);
    final displayed = [?widget.leadingOption, ...filtered];
    return WalletBottomSheetFrame(
      title: widget.title,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          WalletSearchField(
            controller: _search,
            placeholder: widget.placeholder,
            onChanged: (_) => setState(() {}),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .58,
            ),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: displayed.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final option = displayed[index];
                return InkWell(
                  onTap: () => Navigator.of(context).pop(option),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        SizedBox.square(
                          dimension: 32,
                          child:
                              widget.iconBuilder?.call(option) ??
                              const Icon(Icons.public, size: 32),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.titleBuilder(option),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (widget.isSelected(option))
                          const Icon(
                            Icons.check_box,
                            size: 24,
                            color: AppColors.primary,
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
