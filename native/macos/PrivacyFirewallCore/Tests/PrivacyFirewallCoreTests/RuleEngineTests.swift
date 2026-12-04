import XCTest

@testable import PrivacyFirewallCore

final class RuleEngineTests: XCTestCase {
  func testNormalizesCaseWhitespaceAndTrailingDot() throws {
    XCTAssertEqual(try Hostname("  Ads.Example.COM. \n").value, "ads.example.com")
  }

  func testRejectsURLsIPsUnicodeAndMalformedNames() {
    for value in [
      "", "localhost", "https://example.com/path", "example.com:443",
      "example.com/", "user@example.com", "a..com", "-a.com", "a-.com",
      "example.com..", "127.0.0.1", "::1", "täst.example", "K.example", "a_b.com",
      String(repeating: "a", count: 64) + ".com",
    ] {
      XCTAssertThrowsError(try Hostname(value), value)
    }
  }

  func testAcceptsPunycode() throws {
    XCTAssertEqual(try Hostname("xn--tst-qla.example").value, "xn--tst-qla.example")
  }

  func testBlocksExactDomainAndSubdomains() throws {
    let engine = try makeEngine()
    for hostname in ["example.com", "ads.cdn.example.com"] {
      XCTAssertEqual(engine.evaluate(hostname: hostname).action, .block)
      XCTAssertEqual(engine.evaluate(hostname: hostname).ruleID, "test-block-com")
    }
  }

  func testDoesNotMatchDeceptiveSuffix() throws {
    let verdict = try makeEngine().evaluate(hostname: "notexample.com")
    XCTAssertEqual(verdict.action, .allow)
    XCTAssertEqual(verdict.reason, .noMatchingRule)
    XCTAssertNil(verdict.ruleID)
  }

  func testExplicitAllowOverridesBlockRegardlessOfInputOrder() throws {
    let rules = try DiagnosticPolicy.rules()
    for orderedRules in [rules, Array(rules.reversed())] {
      let verdict = try RuleEngine(rules: orderedRules).evaluate(hostname: "safe.example.com")
      XCTAssertEqual(verdict.action, .allow)
      XCTAssertEqual(verdict.reason, .matchedAllowRule)
      XCTAssertEqual(verdict.ruleID, "test-allow-safe")
    }
  }

  func testUnknownAndInvalidHostnamesAreNotGuessed() throws {
    let engine = try makeEngine()
    XCTAssertEqual(engine.evaluate(hostname: nil).reason, .hostnameUnavailable)
    XCTAssertEqual(engine.evaluate(hostname: "127.0.0.1").reason, .invalidHostname)
    XCTAssertEqual(engine.evaluate(hostname: nil).action, .allow)
    XCTAssertNil(engine.evaluate(hostname: "bad host").hostname)
  }

  func testEmptyPolicyAllowsWithoutClaimingAMatch() throws {
    let verdict = try RuleEngine(rules: []).evaluate(hostname: "example.com")
    XCTAssertEqual(verdict.reason, .noMatchingRule)
    XCTAssertEqual(verdict.action, .allow)
  }

  func testExactOnlyRuleDoesNotIncludeSubdomains() throws {
    let rule = try DomainRule(
      id: "exact", hostname: Hostname("example.com"), action: .block, includesSubdomains: false
    )
    let engine = try RuleEngine(rules: [rule])
    XCTAssertEqual(engine.evaluate(hostname: "example.com").action, .block)
    XCTAssertEqual(engine.evaluate(hostname: "ads.example.com").action, .allow)
  }

  func testMostSpecificRuleAndStableIDBreakTies() throws {
    let broad = try DomainRule(id: "broad", hostname: Hostname("example.com"), action: .block)
    let narrow = try DomainRule(id: "z", hostname: Hostname("ads.example.com"), action: .block)
    let stable = try DomainRule(id: "a", hostname: Hostname("ads.example.com"), action: .block)
    let engine = try RuleEngine(rules: [broad, narrow, stable])
    XCTAssertEqual(engine.evaluate(hostname: "cdn.ads.example.com").ruleID, "a")
  }

  func testRejectsDuplicateOrEmptyRuleIDs() throws {
    let rule = try DomainRule(id: "same", hostname: Hostname("example.com"), action: .block)
    XCTAssertThrowsError(try RuleEngine(rules: [rule, rule]))
    let empty = try DomainRule(id: " ", hostname: Hostname("example.com"), action: .allow)
    XCTAssertThrowsError(try RuleEngine(rules: [empty]))
  }

  private func makeEngine() throws -> RuleEngine {
    try RuleEngine(rules: DiagnosticPolicy.rules())
  }
}
