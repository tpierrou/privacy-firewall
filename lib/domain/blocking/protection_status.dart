enum ProtectionState { enabled, disabled, unsupported, error }

class ProtectionStatus {
  const ProtectionStatus({
    required this.state,
    required this.scope,
    required this.detail,
  });

  const ProtectionStatus.unsupported(String detail)
    : this(
        state: ProtectionState.unsupported,
        scope: 'Not available on this platform',
        detail: detail,
      );

  final ProtectionState state;
  final String scope;
  final String detail;

  bool get isEnabled => state == ProtectionState.enabled;
}
