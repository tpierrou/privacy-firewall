String normalizeDomain(String input) {
  var domain = input.trim().toLowerCase();
  if (domain.endsWith('.')) {
    domain = domain.substring(0, domain.length - 1);
  }

  if (domain.isEmpty || domain.length > 253) {
    throw const FormatException(
      'Domain must contain between 1 and 253 characters.',
    );
  }

  final labels = domain.split('.');
  if (labels.length < 2 || labels.any((label) => !_isValidLabel(label))) {
    throw FormatException('Invalid domain: $input');
  }
  return domain;
}

bool domainMatches({required String candidate, required String ruleDomain}) {
  final normalizedCandidate = normalizeDomain(candidate);
  final normalizedRule = normalizeDomain(ruleDomain);
  return normalizedCandidate == normalizedRule ||
      normalizedCandidate.endsWith('.$normalizedRule');
}

bool _isValidLabel(String label) {
  if (label.isEmpty || label.length > 63) return false;
  if (label.startsWith('-') || label.endsWith('-')) return false;
  return RegExp(r'^[a-z0-9-]+$').hasMatch(label);
}
