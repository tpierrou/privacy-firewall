/// Reserved documentation domains only. Never activate this policy as a
/// production tracker list: these destinations are not classified as trackers.
public enum DiagnosticPolicy {
  public static func rules() throws -> [DomainRule] {
    try [
      DomainRule(id: "test-block-com", hostname: Hostname("example.com"), action: .block),
      DomainRule(id: "test-block-org", hostname: Hostname("example.org"), action: .block),
      DomainRule(id: "test-block-net", hostname: Hostname("example.net"), action: .block),
      DomainRule(id: "test-allow-safe", hostname: Hostname("safe.example.com"), action: .allow),
    ]
  }
}
