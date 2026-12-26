// Run after reviewing build/blocklists/Sources. Never include the private key in a release.
import CryptoKit
import Foundation

umask(0o077)
let directory = URL(fileURLWithPath: "build/blocklists", isDirectory: true)
if CommandLine.arguments.dropFirst().first == "--verify" {
  let key = try Curve25519.Signing.PublicKey(
    rawRepresentation: Data(contentsOf: directory.appendingPathComponent("public.key")))
  let data = try Data(contentsOf: directory.appendingPathComponent("rules.pfl"))
  let sources = directory.appendingPathComponent("Sources")
  struct Source: Decodable { let sha256: String }
  struct Manifest: Decodable {
    let sha256: String
    let sources: [String: Source]
  }
  let manifest = try JSONDecoder().decode(
    Manifest.self, from: Data(contentsOf: sources.appendingPathComponent("manifest.json")))
  func hash(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
  guard key.isValidSignature(data.prefix(64), for: data.dropFirst(64)),
    hash(data.dropFirst(64)) == manifest.sha256
  else { throw CocoaError(.fileReadCorruptFile) }
  for name in ["pro", "adguard", "AdGuard-LICENSE", "HaGeZi-LICENSE"] {
    guard
      try hash(Data(contentsOf: sources.appendingPathComponent(name)))
        == manifest.sources[name]?.sha256
    else { throw CocoaError(.fileReadCorruptFile) }
  }
  print("Verified list signature and matching source files.")
  exit(0)
}
let keyDirectory = FileManager.default.homeDirectoryForCurrentUser
  .appendingPathComponent("Library/Application Support/Privacy Firewall Signing")
try FileManager.default.createDirectory(at: keyDirectory, withIntermediateDirectories: true)
let keyFile = keyDirectory.appendingPathComponent("list-signing-key")
if CommandLine.arguments.dropFirst().first == "--initialize" {
  try Curve25519.Signing.PrivateKey().rawRepresentation.write(
    to: keyFile, options: .withoutOverwriting)
}
let key = try Curve25519.Signing.PrivateKey(rawRepresentation: Data(contentsOf: keyFile))
let payload = try Data(contentsOf: directory.appendingPathComponent("rules.txt"))
let signed = try key.signature(for: payload) + payload
try key.publicKey.rawRepresentation.write(
  to: directory.appendingPathComponent("public.key"), options: .atomic)
try signed.write(to: directory.appendingPathComponent("rules.pfl"), options: .atomic)
