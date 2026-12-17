import Foundation
import Security

#if !CPA_KEYCHAIN_TEST || CPA_TESTING
  #error("Requires the disposable QA service")
#endif
@main enum KeychainRoundtrip {
  static func main() {
    let entry: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Vault.service,
      kSecAttrAccount as String: "Local configuration encryption",
      kSecAttrSynchronizable as String: false,
    ]
    guard Vault.service.hasPrefix("ren.aishui.cpa.qa."),
      SecItemCopyMatching(entry as CFDictionary, nil) == errSecItemNotFound
    else { exit(3) }
    var success = false
    do {
      let random = UUID().uuidString
      let sealed = try Vault.seal(random, tag: "qa")
      let reopened = try Vault.open(String.self, sealed, tag: "qa")
      success = (random == reopened)
    } catch { print("Keychain roundtrip failed") }
    let rc = SecItemDelete(entry as CFDictionary)
    guard [errSecSuccess, errSecItemNotFound].contains(rc),
      SecItemCopyMatching(entry as CFDictionary, nil) == errSecItemNotFound
    else {
      print("QA item cleanup failed for", Vault.service)
      exit(2)
    }
    print("QA item deleted and absence verified")
    guard success else { exit(1) }
    print("Keychain protection roundtrip OK")
  }
}
