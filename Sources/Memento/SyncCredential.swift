import Foundation
import Security

enum SyncCredential {
  private static func query(_ id: Int) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "io.github.excoriate.Memento.github",
      kSecAttrAccount as String: String(id),
    ]
  }

  static func save(_ token: String, for id: Int) throws {
    let attributes = [kSecValueData as String: Data(token.utf8)]
    var item = query(id).merging(attributes) { _, value in value }
    item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    item[kSecAttrLabel as String] = "Memento · GitHub"
    let status = SecItemAdd(item as CFDictionary, nil)
    if status == errSecDuplicateItem {
      try check(SecItemUpdate(query(id) as CFDictionary, attributes as CFDictionary))
    } else {
      try check(status)
    }
  }

  static func read(_ id: Int) throws -> String {
    var item = query(id)
    item[kSecReturnData as String] = true
    var value: CFTypeRef?
    try check(SecItemCopyMatching(item as CFDictionary, &value))
    guard let bytes = value as? Data, let token = String(data: bytes, encoding: .utf8) else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecDecode))
    }
    return token
  }

  static func remove(_ id: Int) throws {
    let status = SecItemDelete(query(id) as CFDictionary)
    if status != errSecItemNotFound { try check(status) }
  }

  private static func check(_ status: OSStatus) throws {
    guard status == errSecSuccess else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
  }
}
