import Foundation

/// When the app's provisioning profile expires. With a free developer account that is 7 days after
/// installing; afterwards the app does not start until it is installed again (`scripts/deploy-device.sh`).
/// Data is kept. `nil` in the simulator and for App Store builds (no embedded profile).
nonisolated enum AppExpiry {
    /// Show a warning this many hours before expiry.
    static let warningHours = 48.0

    static func expirationDate(bundle: Bundle = .main) -> Date? {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return expirationDate(fromProfile: data)
    }

    /// The profile is a signed container with a plain XML plist inside; only that plist is read.
    static func expirationDate(fromProfile data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let plist = data[start.lowerBound..<end.upperBound]
        let object = try? PropertyListSerialization.propertyList(from: plist, format: nil)
        return (object as? [String: Any])?["ExpirationDate"] as? Date
    }

    static func needsWarning(expiresAt: Date?, now: Date = .now) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt.timeIntervalSince(now) < warningHours * 3600
    }
}
