enum BlockingCategory { advertising, tracking, malware }

class BlockRule {
  const BlockRule({
    required this.domain,
    required this.category,
    required this.source,
    this.companyId,
    this.enabled = true,
  });

  final String domain;
  final BlockingCategory category;
  final String source;
  final String? companyId;
  final bool enabled;
}
