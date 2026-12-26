import Foundation
import PrivacyFirewallCore
import XCTest

@testable import PrivacyFirewallObserver

/// Anonymous XPC exercises the real serialization path without changing DNS.
private final class TestListener: NSObject, NSXPCListenerDelegate {
  let endpoint: ClientEndpoint
  init(key: Data) {
    endpoint = ClientEndpoint(uid: 501, buffer: PerUserObservationBuffer(), publicKey: key)
  }
  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection)
    -> Bool
  {
    connection.exportedInterface = NSXPCInterface(with: ObservationXPC.self)
    connection.exportedObject = endpoint
    connection.resume()
    return true
  }
}

final class PolicyTransferTests: XCTestCase {
  func testTimeoutAndIdentityCanOnlyResumeOnce() {
    let pending = PendingVerdict()
    XCTAssertTrue(pending.claim())
    XCTAssertFalse(pending.claim())
  }

  func testReleaseIndexOverXPCAndStop() throws {
    guard let path = ProcessInfo.processInfo.environment["PF_TEST_LISTS"] else {
      throw XCTSkip("Set PF_TEST_LISTS to test the signed release.")
    }
    let folder = URL(fileURLWithPath: path)
    let key = try Data(contentsOf: folder.appendingPathComponent("public.key"))
    let data = try Data(contentsOf: folder.appendingPathComponent("rules.pfl"))
    let delegate = TestListener(key: key)
    let listener = NSXPCListener.anonymous()
    listener.delegate = delegate
    listener.resume()
    let connection = NSXPCConnection(listenerEndpoint: listener.endpoint)
    connection.remoteObjectInterface = NSXPCInterface(with: ObservationXPC.self)
    connection.resume()
    let service = ObservationService.shared
    service.dnsStarted()
    defer {
      connection.invalidate()
      listener.invalidate()
      service.dnsStopped()
    }
    let remote = try XCTUnwrap(
      connection.remoteObjectProxyWithErrorHandler { error in
        XCTFail("XPC failed: \\(error)")
      } as? ObservationXPC)
    let ready = expectation(description: "Signed index received")
    var settings = ListSettings()
    settings.allow = ["safe.doubleclick.net"]
    remote.configurePolicy(try JSONEncoder().encode(settings), signedIndex: data) { accepted in
      XCTAssertTrue(accepted)
      remote.renewBlockingLease { active, _, _ in
        XCTAssertTrue(active)
        ready.fulfill()
      }
    }
    wait(for: [ready], timeout: 4)
    let policy = try XCTUnwrap(service.blockingPolicy())
    XCTAssertTrue(policy.decision("ad.doubleclick.net").blocks)
    XCTAssertEqual(policy.decision("safe.doubleclick.net"), .allow)
    XCTAssertNil(service.blockingPolicy(for: 502))
    XCTAssertFalse(service.renew(UUID(), uid: 502, blocking: true))
    let rule = try AppBlock(app: "org.example", destination: "shop.example")
    func update(_ data: Data, expected: Bool) {
      let applied = expectation(description: "App block update")
      remote.updateAppBlocks(data) { accepted in
        XCTAssertEqual(accepted, expected)
        applied.fulfill()
      }
      wait(for: [applied], timeout: 2)
    }
    update(try JSONEncoder().encode([rule]), expected: true)
    update(Data("broken".utf8), expected: false)
    XCTAssertTrue(
      service.blockingPolicy(for: 501)?.appBlocks.blocks(app: rule.app, host: rule.destination)
        == true)
    XCTAssertNil(service.blockingPolicy(for: 502))
    update(Data("[]".utf8), expected: true)
    XCTAssertEqual(service.blockingPolicy()?.appBlocks.rules, [])
    delegate.endpoint.close()
    XCTAssertNil(service.blockingPolicy())
  }
}
