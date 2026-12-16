import Foundation
import Observation

/// Minimal secret storage abstraction so `AuthenticatorStore` can be tested without touching
/// the real macOS Keychain.
public protocol SecretVault: Sendable {
    func read() -> String?
    func save(_ value: String) throws
    func delete()
}

extension KeychainStore: SecretVault {
    /// TOTP secrets JSON map (`[accountId: base32Secret]`) for the 2FA integration.
    public static let authenticatorSecrets = KeychainStore(
        service: "dev.mely.app.authenticator",
        account: "totp-secrets"
    )
}

/// Owns saved 2FA accounts (metadata in `UserDefaults`, secrets in `SecretVault` / Keychain).
/// When the integration is turned off, `unload()` drops everything from memory.
@MainActor
@Observable
public final class AuthenticatorStore {
    public private(set) var accounts: [AuthenticatorAccount] = []
    @ObservationIgnored private var secrets: [String: Data] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let vault: any SecretVault
    @ObservationIgnored public var onChange: (() -> Void)?

    private static let accountsKey = "authenticatorAccounts"

    public init(defaults: UserDefaults = .standard, vault: any SecretVault = KeychainStore.authenticatorSecrets) {
        self.defaults = defaults
        self.vault = vault
    }

    /// Accounts in display order: pinned first, then insertion order.
    public var orderedAccounts: [AuthenticatorAccount] {
        let pinned = accounts.filter(\.isPinned)
        let rest = accounts.filter { !$0.isPinned }
        return pinned + rest
    }

    /// The account copied by the global hotkey: pinned account if set, otherwise the first one.
    public var primaryAccount: AuthenticatorAccount? {
        orderedAccounts.first
    }

    /// Loads account metadata and secrets into memory.
    public func load() {
        let loadedAccounts: [AuthenticatorAccount]
        if let data = defaults.data(forKey: Self.accountsKey),
           let decoded = try? JSONDecoder().decode([AuthenticatorAccount].self, from: data) {
            loadedAccounts = decoded
        } else {
            loadedAccounts = []
        }

        var loadedSecrets: [String: Data] = [:]
        if let raw = vault.read(), let data = raw.data(using: .utf8),
           let map = try? JSONDecoder().decode([String: String].self, from: data) {
            for (id, base32) in map {
                if let secret = Base32.decode(base32) {
                    loadedSecrets[id] = secret
                }
            }
        }

        // Only keep accounts whose secret actually exists in the vault.
        accounts = loadedAccounts.filter { loadedSecrets[$0.id] != nil }
        secrets = loadedSecrets
    }

    /// Drops in-memory state when the integration is disabled. Saved data stays intact on disk/Keychain.
    public func unload() {
        accounts = []
        secrets = [:]
    }

    /// Generates the current TOTP code for `account`.
    public func code(for account: AuthenticatorAccount, at date: Date = Date()) -> String? {
        guard let secret = secrets[account.id] else { return nil }
        return TOTP.code(secret: secret, at: date, period: account.period,
                         digits: account.digits, algorithm: account.algorithm)
    }

    /// True if an identical account (same secret and display title) is already saved.
    public func contains(_ item: OTPAuthImport) -> Bool {
        accounts.contains { account in
            secrets[account.id] == item.secret
                && account.issuer.caseInsensitiveCompare(item.issuer) == .orderedSame
                && account.label.caseInsensitiveCompare(item.label) == .orderedSame
        }
    }

    /// Adds one imported account, persisting its secret to Keychain first. Returns `nil` if already present.
    @discardableResult
    public func add(_ item: OTPAuthImport, pinIfFirst: Bool = true) throws -> AuthenticatorAccount? {
        guard !contains(item) else { return nil }
        let shouldPin = pinIfFirst && accounts.isEmpty
        let account = AuthenticatorAccount(
            issuer: item.issuer,
            label: item.label,
            algorithm: item.algorithm,
            digits: item.digits,
            period: item.period,
            isPinned: shouldPin
        )
        var nextSecrets = secrets
        nextSecrets[account.id] = item.secret
        try persistSecrets(nextSecrets)
        secrets = nextSecrets
        accounts.append(account)
        persistAccounts()
        onChange?()
        return account
    }

    /// Adds multiple accounts atomically (e.g. from a Google Authenticator export), skipping duplicates.
    /// Returns how many new accounts were added.
    @discardableResult
    public func addAll(_ items: [OTPAuthImport]) throws -> Int {
        var nextSecrets = secrets
        var added: [AuthenticatorAccount] = []
        for item in items {
            let duplicateInExisting = contains(item)
            let duplicateInBatch = added.contains { existing in
                nextSecrets[existing.id] == item.secret
                    && existing.issuer.caseInsensitiveCompare(item.issuer) == .orderedSame
                    && existing.label.caseInsensitiveCompare(item.label) == .orderedSame
            }
            guard !duplicateInExisting && !duplicateInBatch else { continue }
            let pin = accounts.isEmpty && added.isEmpty
            let account = AuthenticatorAccount(
                issuer: item.issuer,
                label: item.label,
                algorithm: item.algorithm,
                digits: item.digits,
                period: item.period,
                isPinned: pin
            )
            nextSecrets[account.id] = item.secret
            added.append(account)
        }
        guard !added.isEmpty else { return 0 }
        try persistSecrets(nextSecrets)
        secrets = nextSecrets
        accounts.append(contentsOf: added)
        persistAccounts()
        onChange?()
        return added.count
    }

    /// Renames an account's issuer and optional label.
    public func rename(id: String, issuer: String, label: String) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].issuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        accounts[index].label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        persistAccounts()
        onChange?()
    }

    /// Pins `id` as the primary account (unpinning others). If already pinned, leaves it pinned unless `toggle` is true.
    public func setPinned(id: String, toggle: Bool = false) {
        guard let target = accounts.first(where: { $0.id == id }) else { return }
        let willPin = toggle ? !target.isPinned : true
        for i in accounts.indices {
            accounts[i].isPinned = (accounts[i].id == id) ? willPin : false
        }
        persistAccounts()
        onChange?()
    }

    /// Removes one account and deletes its secret from Keychain.
    public func remove(id: String) throws {
        guard accounts.contains(where: { $0.id == id }) else { return }
        var nextSecrets = secrets
        nextSecrets.removeValue(forKey: id)
        if nextSecrets.isEmpty {
            vault.delete()
        } else {
            try persistSecrets(nextSecrets)
        }
        secrets = nextSecrets
        accounts.removeAll { $0.id == id }
        // If the pinned account was deleted and others remain, keep the first one pinned for the hotkey.
        if !accounts.isEmpty, !accounts.contains(where: \.isPinned) {
            accounts[0].isPinned = true
        }
        persistAccounts()
        onChange?()
    }

    /// Removes all saved accounts and deletes the Keychain entry.
    public func clearAll() {
        accounts = []
        secrets = [:]
        defaults.removeObject(forKey: Self.accountsKey)
        vault.delete()
        onChange?()
    }

    private func persistAccounts() {
        if let data = try? JSONEncoder().encode(accounts) {
            defaults.set(data, forKey: Self.accountsKey)
        }
    }

    private func persistSecrets(_ map: [String: Data]) throws {
        let encodedMap = map.mapValues { Base32.encode($0) }
        let data = try JSONEncoder().encode(encodedMap)
        let string = String(decoding: data, as: UTF8.self)
        try vault.save(string)
    }
}
