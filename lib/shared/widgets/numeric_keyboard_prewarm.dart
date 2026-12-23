import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

Future<void> prewarmNumericKeyboard() async {
  final primaryFocus = FocusManager.instance.primaryFocus;
  if (kIsWeb ||
      (defaultTargetPlatform != TargetPlatform.iOS &&
          defaultTargetPlatform != TargetPlatform.android) ||
      (primaryFocus != null && primaryFocus is! FocusScopeNode)) {
    return;
  }
  final connection = TextInput.attach(
    _NumericKeyboardPrewarmClient(),
    const TextInputConfiguration(
      inputType: TextInputType.numberWithOptions(decimal: true),
      autocorrect: false,
      enableSuggestions: false,
      autofillConfiguration: AutofillConfiguration.disabled,
    ),
  );
  try {
    connection.setEditingState(TextEditingValue.empty);
    await WidgetsBinding.instance.endOfFrame;
  } finally {
    if (connection.attached) connection.close();
  }
}

class _NumericKeyboardPrewarmClient with TextInputClient {
  @override
  TextEditingValue get currentTextEditingValue => TextEditingValue.empty;
  @override
  AutofillScope? get currentAutofillScope => null;
  @override
  void updateEditingValue(TextEditingValue value) {}
  @override
  void performAction(TextInputAction action) {}
  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}
  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}
  @override
  void showAutocorrectionPromptRect(int start, int end) {}
  @override
  void connectionClosed() {}
}
