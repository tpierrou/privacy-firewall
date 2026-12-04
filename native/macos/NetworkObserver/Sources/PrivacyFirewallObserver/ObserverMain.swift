import Foundation
import NetworkExtension

@main
enum ObserverMain {
  static func main() {
    NEProvider.startSystemExtensionMode()
    dispatchMain()
  }
}
