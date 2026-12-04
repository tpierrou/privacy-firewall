import '../../domain/blocking/block_rule.dart';

/// A deliberately tiny list made only from IANA-reserved example domains.
/// It proves the filtering path without shipping a third-party dataset.
const pocRules = <BlockRule>[
  BlockRule(
    domain: 'example.com',
    category: BlockingCategory.advertising,
    source: 'Privacy Firewall synthetic POC list v1',
  ),
  BlockRule(
    domain: 'example.org',
    category: BlockingCategory.tracking,
    source: 'Privacy Firewall synthetic POC list v1',
  ),
  BlockRule(
    domain: 'example.net',
    category: BlockingCategory.malware,
    source: 'Privacy Firewall synthetic POC list v1',
  ),
];
