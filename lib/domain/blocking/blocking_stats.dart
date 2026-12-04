class BlockingStats {
  const BlockingStats({
    this.totalBlocked,
    required this.isAvailable,
    required this.explanation,
  });

  const BlockingStats.unavailable(String explanation)
    : this(totalBlocked: null, isAvailable: false, explanation: explanation);

  final int? totalBlocked;
  final bool isAvailable;
  final String explanation;
}
