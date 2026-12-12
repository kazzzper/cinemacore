import Foundation

/// The gateway identity's device id: one 32-hex value per install.
///
/// The provider filters on this field, so a shared constant made every copy of
/// the app the same device — and an identity it has filtered is answered 406.
/// The id is not a secret, so `UserDefaults` is the right store.
public enum DeviceIdentity {
    public static let key = "moviebox.device_id"

    /// The stored id, created on first use.
    public static var current: String {
        if let stored = UserDefaults.standard.string(forKey: key), isValid(stored) {
            return stored
        }
        let id = generate()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    /// 32 lowercase hex, which is what a UUID with its dashes removed is.
    public static func generate() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    public static func isValid(_ value: String) -> Bool {
        value.count == 32 && value.allSatisfy(\.isHexDigit) && value == value.lowercased()
    }
}
