import Foundation
import TabularData

/// Keep only exact primary website hosts. No contact fields, descriptions,
/// guessed subsidiaries, wildcard ownership or enforcement rules.
public struct BrokerRegistry: Sendable {
  public static let url = URL(string: "https://cppa.ca.gov/data_broker_registry/registry.csv")!
  public let names: [String: String]
  public init(names: [String: String] = [:]) { self.names = names }

  public init(csv: Data) throws {
    let nameColumn = "Data broker name:"
    let siteColumn = "Data broker primary website:"
    let fields = [nameColumn, siteColumn]
    guard csv.count <= 4_000_000 else { throw ListError.invalidRegistry }
    let frame = try DataFrame(
      csvData: csv, columns: fields, types: [nameColumn: .string, siteColumn: .string])
    guard frame.rows.count <= 10_000, Set(frame.columns.map(\.name)) == Set(fields)
    else { throw ListError.invalidRegistry }
    var sites: [String: String] = [:]
    var ambiguous = Set<String>()
    for row in frame.rows {
      guard
        let text = row[siteColumn, String.self]?.trimmingCharacters(in: .whitespacesAndNewlines),
        let name = row[nameColumn, String.self]?.trimmingCharacters(in: .whitespacesAndNewlines),
        !name.isEmpty, name.count <= 100, name.rangeOfCharacter(from: .controlCharacters) == nil,
        let url = URL(string: text.contains("://") ? text : "https://" + text),
        ["https", "http"].contains(url.scheme?.lowercased()), url.user == nil,
        let host = url.host, let domain = try? Hostname(host).value
      else { continue }
      if let other = sites[domain], other != name { ambiguous.insert(domain) }
      sites[domain] = name
    }
    for host in ambiguous { sites.removeValue(forKey: host) }
    guard !sites.isEmpty else { throw ListError.invalidRegistry }
    names = sites
  }

  func evidence(for host: String) -> FlagRule? {
    guard let name = names[host] else { return nil }
    return try? FlagRule(
      id: "registry:" + String(host.prefix(90)), pattern: host, name: name, category: "Data broker",
      reason:
        "This exact website appears in California’s registry. This does not show that the company collected or sold your data. Registration alone never blocks a connection.",
      sourceURL: "https://cppa.ca.gov/data_broker_registry/", origin: "registry",
      includesSubdomains: false)
  }
}
