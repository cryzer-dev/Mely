import Foundation
import SwiftUI
import MelyCore
import MelyUI

/// In-memory secret vault for snapshots and layout tests (never touches the real Keychain).
public final class FixtureSecretVault: SecretVault, @unchecked Sendable {
    private var stored: String?
    public init() {}
    public func read() -> String? { stored }
    public func save(_ value: String) throws { stored = value }
    public func delete() { stored = nil }
}

public extension Fixtures {
    /// Fixed timestamp with 18 seconds remaining in a 30s window (`1_700_000_022 % 30 == 12`).
    static let authenticatorNow = Date(timeIntervalSince1970: 1_700_000_022)
    /// Fixed timestamp with 3 seconds remaining (`1_700_000_037 % 30 == 27`) — triggers expiring tint.
    static let authenticatorExpiringNow = Date(timeIntervalSince1970: 1_700_000_037)

    static func authenticatorSettings(hidesCodes: Bool = false) -> AuthenticatorSettings {
        let suite = UserDefaults(suiteName: "mely-fixture-auth-\(UUID().uuidString)")!
        let settings = AuthenticatorSettings(defaults: suite)
        settings.hidesCodes = hidesCodes
        return settings
    }

    static func authenticatorStore(_ samples: [(issuer: String, label: String, secret: String)]) -> AuthenticatorStore {
        let suite = UserDefaults(suiteName: "mely-fixture-auth-store-\(UUID().uuidString)")!
        let store = AuthenticatorStore(defaults: suite, vault: FixtureSecretVault())
        let imports = samples.compactMap { sample -> OTPAuthImport? in
            try? OTPAuthURI.manual(issuer: sample.issuer, label: sample.label, secret: sample.secret)
        }
        _ = try? store.addAll(imports)
        return store
    }

    static func authenticatorPage(store: AuthenticatorStore,
                                  settings: AuthenticatorSettings? = nil,
                                  now: Date = authenticatorNow,
                                  copiedId: String? = nil) -> AuthenticatorView {
        AuthenticatorView(store: store,
                          settings: settings ?? authenticatorSettings(),
                          fixedNow: now,
                          copiedId: copiedId,
                          copy: { _ in },
                          openSettings: {})
    }

    static let sampleAuthenticatorOne: [(issuer: String, label: String, secret: String)] = [
        ("Corp VPN", "d.korolev@company.ru", "JBSWY3DPEHPK3PXP"),
    ]

    static let sampleAuthenticatorMany: [(issuer: String, label: String, secret: String)] = [
        ("Corp VPN", "d.korolev@company.ru", "JBSWY3DPEHPK3PXP"),
        ("GitHub", "cryzer-dev", "GEZDGNBVGY3TQOJQ"),
        ("AWS Production", "admin@company.ru", "MFRGGZDFMZTWQ2LK"),
        ("Cloudflare", "ops@company.ru", "KRSXG5CTMVRXEZLU"),
        ("GitLab", "d.korolev", "NBSWY3DPEB3W64TMMQ"),
    ]

    static let sampleAuthenticatorLong: [(issuer: String, label: String, secret: String)] = [
        ("Corporate Enterprise GlobalProtect VPN Gateway", "dmitry.korolev.engineering@very-long-corporate-domain.example.com", "JBSWY3DPEHPK3PXP"),
        ("Production Kubernetes Cluster Administration Console", "platform-security-admin@internal.example.com", "GEZDGNBVGY3TQOJQ"),
    ]
}
