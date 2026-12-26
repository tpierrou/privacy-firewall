/// Only configuration and counts cross the dashboard channel. The complete
/// domain index stays in native code.
class Blocklists {
  const Blocklists({
    this.version = 0,
    this.proCount = 0,
    this.adguardCount = 0,
    this.brokerCount = 0,
    this.status = '',
    this.custom = false,
    this.pro = true,
    this.adguard = true,
    this.analytics = true,
    this.allow = const [],
    this.block = const [],
    this.online = false,
    this.needsReview = false,
  });

  factory Blocklists.fromMap(Map data, bool online) {
    final settings = data['settings'] as Map;
    return Blocklists(
      version: data['version'] as int,
      proCount: data['proCount'] as int,
      adguardCount: data['adguardCount'] as int,
      brokerCount: data['brokerCount'] as int,
      status: data['status'] as String,
      custom: settings['custom'] as bool,
      pro: settings['pro'] as bool,
      adguard: settings['adguard'] as bool,
      analytics: settings['analytics'] as bool,
      allow: List<String>.from(settings['allow'] as List),
      block: List<String>.from(settings['block'] as List),
      online: online,
      needsReview: data['needsReview'] == true,
    );
  }

  final int version, proCount, adguardCount, brokerCount;
  final bool custom, pro, adguard, analytics, online, needsReview;
  final String status;
  final List<String> allow, block;

  String get level => custom ? 'Custom' : 'Strict';
  bool get available => version > 0;
  bool covers(String category) => switch (category) {
    'Advertising' || 'Tracking' => available && (!custom || adguard),
    'Other listed' => available && (!custom || adguard || pro),
    'Data broker' => brokerCount > 0,
    'User-defined' => block.isNotEmpty,
    _ => false,
  };
}
