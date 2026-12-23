enum FailureKind { validation, network, storage, nfc, security, unexpected }

class AppFailure implements Exception {
  const AppFailure({
    required this.kind,
    required this.code,
    required this.message,
    this.cause,
  });

  final FailureKind kind;
  final String code;
  final String message;
  final Object? cause;

  @override
  String toString() => 'AppFailure(kind: $kind, code: $code)';
}
