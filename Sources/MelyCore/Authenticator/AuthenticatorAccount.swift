import Foundation

/// Public metadata for a saved 2FA account. The TOTP secret itself never lives here — it is
/// stored exclusively in the login Keychain (`KeychainStore.authenticatorSecrets`).
public struct AuthenticatorAccount: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var issuer: String
    public var label: String
    public let algorithm: TOTP.Algorithm
    public let digits: Int
    public let period: Int
    /// Pinned account: shown first and copied by the global shortcut.
    public var isPinned: Bool

    public init(id: String = UUID().uuidString, issuer: String, label: String = "",
                algorithm: TOTP.Algorithm = .sha1, digits: Int = 6, period: Int = 30,
                isPinned: Bool = false) {
        self.id = id
        self.issuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.algorithm = algorithm
        self.digits = digits
        self.period = period
        self.isPinned = isPinned
    }

    /// Primary name shown in the row (issuer if present, otherwise account label).
    public var displayTitle: String {
        if !issuer.isEmpty { return issuer }
        if !label.isEmpty { return label }
        return "2FA"
    }

    /// Optional second line (account email/username when distinct from the issuer).
    public var displaySubtitle: String? {
        if !issuer.isEmpty, !label.isEmpty, label != issuer { return label }
        return nil
    }
}
