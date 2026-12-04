import 'package:flutter_test/flutter_test.dart';
import 'package:privacy_firewall/domain/blocking/domain_matcher.dart';

void main() {
  group('normalizeDomain', () {
    test('normalizes case, whitespace, and a trailing dot', () {
      expect(normalizeDomain('  Ads.Example.COM. '), 'ads.example.com');
    });

    test('rejects URLs and invalid labels', () {
      expect(
        () => normalizeDomain('https://example.com'),
        throwsFormatException,
      );
      expect(() => normalizeDomain('-bad.example'), throwsFormatException);
      expect(() => normalizeDomain('localhost'), throwsFormatException);
    });
  });

  group('domainMatches', () {
    test('matches an exact domain and its subdomains', () {
      expect(
        domainMatches(candidate: 'example.com', ruleDomain: 'example.com'),
        isTrue,
      );
      expect(
        domainMatches(
          candidate: 'ads.cdn.example.com',
          ruleDomain: 'example.com',
        ),
        isTrue,
      );
    });

    test('does not match a deceptive suffix', () {
      expect(
        domainMatches(candidate: 'notexample.com', ruleDomain: 'example.com'),
        isFalse,
      );
    });
  });
}
