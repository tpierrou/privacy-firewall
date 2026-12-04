import 'dart:convert';

import 'block_rule.dart';
import 'domain_matcher.dart';

class SafariRuleCompiler {
  const SafariRuleCompiler();

  String compile({
    required Iterable<BlockRule> rules,
    Iterable<String> allowlistedDomains = const [],
  }) {
    final compiled = <Map<String, Object>>[];

    final enabledDomains =
        rules
            .where((rule) => rule.enabled)
            .map((rule) => normalizeDomain(rule.domain))
            .toSet()
            .toList()
          ..sort();

    for (final domain in enabledDomains) {
      compiled.add({
        'trigger': {'url-filter': _urlFilter(domain)},
        'action': {'type': 'block'},
      });
    }

    final allowedDomains =
        allowlistedDomains.map(normalizeDomain).toSet().toList()..sort();
    for (final domain in allowedDomains) {
      compiled.add({
        'trigger': {'url-filter': _urlFilter(domain)},
        'action': {'type': 'ignore-previous-rules'},
      });
    }

    return jsonEncode(compiled);
  }

  String _urlFilter(String domain) {
    final escaped = RegExp.escape(domain);
    return '^https?://([^/]+\\.)?$escaped([/:].*)?\$';
  }
}
