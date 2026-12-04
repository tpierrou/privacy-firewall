import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:privacy_firewall/domain/blocking/block_rule.dart';
import 'package:privacy_firewall/domain/blocking/safari_rule_compiler.dart';

void main() {
  const compiler = SafariRuleCompiler();

  test('compiles enabled unique domains into deterministic Safari rules', () {
    final output = compiler.compile(
      rules: const [
        BlockRule(
          domain: 'TRACKER.example.com',
          category: BlockingCategory.tracking,
          source: 'test',
        ),
        BlockRule(
          domain: 'tracker.example.com',
          category: BlockingCategory.tracking,
          source: 'duplicate',
        ),
        BlockRule(
          domain: 'disabled.example.com',
          category: BlockingCategory.advertising,
          source: 'test',
          enabled: false,
        ),
      ],
      allowlistedDomains: const ['allowed.example.com'],
    );

    final rules = jsonDecode(output) as List<Object?>;
    expect(rules, hasLength(2));
    expect((rules.first! as Map<String, Object?>)['action'], {'type': 'block'});
    expect((rules.last! as Map<String, Object?>)['action'], {
      'type': 'ignore-previous-rules',
    });
  });
}
