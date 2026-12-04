import Foundation

public enum RuleAction: String, Sendable {
  case allow
  case block
}

public struct DomainRule: Sendable {
  public let id: String
  public let hostname: Hostname
  public let action: RuleAction
  public let includesSubdomains: Bool

  public init(
    id: String, hostname: Hostname, action: RuleAction, includesSubdomains: Bool = true
  ) {
    self.id = id
    self.hostname = hostname
    self.action = action
    self.includesSubdomains = includesSubdomains
  }
}

public struct RuleEvaluation: Equatable, Sendable {
  public enum Reason: String, Sendable {
    case matchedAllowRule
    case matchedBlockRule
    case noMatchingRule
    case hostnameUnavailable
    case invalidHostname
  }

  public let action: RuleAction
  public let reason: Reason
  public let hostname: String?
  public let ruleID: String?
}

/// Immutable and independent of networking. Evaluation does not send a request,
/// enforce a verdict, or generate an activity event. Explicit allow rules win;
/// within each action, the most specific hostname wins, then the rule ID.
public struct RuleEngine: Sendable {
  private let rules: [DomainRule]

  public init(rules: [DomainRule]) throws {
    guard rules.allSatisfy({ !$0.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
      Set(rules.map(\.id)).count == rules.count
    else { throw ConfigurationError.invalidRuleIdentifiers }
    self.rules = rules.sorted {
      if $0.action != $1.action { return $0.action == .allow }
      if $0.hostname.value.count != $1.hostname.value.count {
        return $0.hostname.value.count > $1.hostname.value.count
      }
      return $0.id < $1.id
    }
  }

  public func evaluate(hostname input: String?) -> RuleEvaluation {
    guard let input else {
      return RuleEvaluation(
        action: .allow, reason: .hostnameUnavailable, hostname: nil, ruleID: nil)
    }
    guard let hostname = try? Hostname(input) else {
      return RuleEvaluation(action: .allow, reason: .invalidHostname, hostname: nil, ruleID: nil)
    }
    guard
      let rule = rules.first(where: {
        hostname.matches($0.hostname, includingSubdomains: $0.includesSubdomains)
      })
    else {
      return RuleEvaluation(
        action: .allow, reason: .noMatchingRule, hostname: hostname.value, ruleID: nil
      )
    }
    return RuleEvaluation(
      action: rule.action,
      reason: rule.action == .allow ? .matchedAllowRule : .matchedBlockRule,
      hostname: hostname.value,
      ruleID: rule.id
    )
  }

  public enum ConfigurationError: Error {
    case invalidRuleIdentifiers
  }
}
