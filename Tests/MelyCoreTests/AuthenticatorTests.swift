import Testing
import Foundation
@testable import MelyCore

private final class MockVault: SecretVault, @unchecked Sendable {
    var stored: String?
    var shouldThrow = false

    func read() -> String? { stored }
    func save(_ value: String) throws {
        if shouldThrow { throw KeychainError(status: -25291) }
        stored = value
    }
    func delete() { stored = nil }
}

@Suite struct Base32Tests {
    @Test func rfc4648Vectors() {
        #expect(Base32.encode(Data("f".utf8)) == "MY")
        #expect(Base32.encode(Data("fo".utf8)) == "MZXQ")
        #expect(Base32.encode(Data("foo".utf8)) == "MZXW6")
        #expect(Base32.encode(Data("foob".utf8)) == "MZXW6YQ")
        #expect(Base32.encode(Data("fooba".utf8)) == "MZXW6YTB")
        #expect(Base32.encode(Data("foobar".utf8)) == "MZXW6YTBOI")

        #expect(Base32.decode("MZXW6YTBOI======") == Data("foobar".utf8))
        #expect(Base32.decode("mzxw 6ytb-oi") == Data("foobar".utf8))
    }

    @Test func rejectsInvalidInputs() {
        #expect(Base32.decode("") == nil)
        #expect(Base32.decode("   ") == nil)
        #expect(Base32.decode("INVALID0189") == nil)
        #expect(Base32.decode("MZXW=6YT") == nil)
    }
}

@Suite struct TOTPTests {
    // RFC 6238 Appendix B official test vectors (8 digits, period 30s).
    let sha1Secret = Data("12345678901234567890".utf8)
    let sha256Secret = Data("12345678901234567890123456789012".utf8)
    let sha512Secret = Data("1234567890123456789012345678901234567890123456789012345678901234".utf8)

    @Test func rfc6238TestVectors() {
        let cases: [(TimeInterval, String, String, String)] = [
            (59, "94287082", "46119246", "90693936"),
            (1_111_111_109, "07081804", "68084774", "25091201"),
            (1_111_111_111, "14050471", "67062674", "99943326"),
            (1_234_567_890, "89005924", "91819424", "93441116"),
            (2_000_000_000, "69279037", "90698825", "38618901"),
        ]
        for (ts, expected1, expected256, expected512) in cases {
            let date = Date(timeIntervalSince1970: ts)
            #expect(TOTP.code(secret: sha1Secret, at: date, digits: 8, algorithm: .sha1) == expected1)
            #expect(TOTP.code(secret: sha256Secret, at: date, digits: 8, algorithm: .sha256) == expected256)
            #expect(TOTP.code(secret: sha512Secret, at: date, digits: 8, algorithm: .sha512) == expected512)
        }
        // Standard 6-digit truncation matches last 6 digits of RFC 8-digit vector.
        #expect(TOTP.code(secret: sha1Secret, at: Date(timeIntervalSince1970: 59), digits: 6, algorithm: .sha1) == "287082")
    }

    @Test func formattingAndCountdown() {
        #expect(TOTP.format("123456") == "123 456")
        #expect(TOTP.format("12345678") == "1234 5678")
        #expect(TOTP.format("1234567") == "1234567")

        let boundary = Date(timeIntervalSince1970: 1_700_000_010) // 1700000010 % 30 == 0
        #expect(TOTP.remainingSeconds(at: boundary, period: 30) == 30)
        #expect(!TOTP.isExpiringSoon(at: boundary, period: 30))

        let almostOver = Date(timeIntervalSince1970: 1_700_000_036) // 4s left
        #expect(TOTP.remainingSeconds(at: almostOver, period: 30) == 4)
        #expect(TOTP.isExpiringSoon(at: almostOver, period: 30))
        #expect(abs(TOTP.progress(at: almostOver, period: 30) - (4.0 / 30.0)) < 0.001)
    }
}

@Suite struct OTPAuthURITests {
    @Test func parsesStandardTotpURI() throws {
        let uri = "otpauth://totp/Corp%20VPN:ivan@company.ru?secret=JBSWY3DPEHPK3PXP&issuer=Corp%20VPN&algorithm=SHA256&digits=6&period=30"
        let result = try OTPAuthURI.parse(uri)
        #expect(result.skippedUnsupported == 0)
        let item = try #require(result.accounts.first)
        #expect(item.issuer == "Corp VPN")
        #expect(item.label == "ivan@company.ru")
        #expect(item.algorithm == .sha256)
        #expect(item.digits == 6)
        #expect(item.period == 30)
        #expect(Base32.encode(item.secret) == "JBSWY3DPEHPK3PXP")
    }

    @Test func rejectsHotpAndBadSecrets() {
        #expect(throws: OTPAuthParseError.unsupportedType("hotp")) {
            _ = try OTPAuthURI.parse("otpauth://hotp/Test?secret=JBSWY3DPEHPK3PXP&counter=1")
        }
        #expect(throws: OTPAuthParseError.missingSecret) {
            _ = try OTPAuthURI.parse("otpauth://totp/Test")
        }
        #expect(throws: OTPAuthParseError.invalidSecret) {
            _ = try OTPAuthURI.parse("otpauth://totp/Test?secret=NOT-VALID-0189")
        }
    }

    @Test func parsesGoogleAuthenticatorMigrationExport() throws {
        // Build a valid MigrationPayload protobuf with two TOTP accounts and one HOTP (skipped).
        func varint(_ value: UInt64) -> Data {
            var v = value
            var out = Data()
            repeat {
                var byte = UInt8(v & 0x7F)
                v >>= 7
                if v != 0 { byte |= 0x80 }
                out.append(byte)
            } while v != 0
            return out
        }
        func bytesField(_ field: Int, _ payload: Data) -> Data {
            var out = varint(UInt64((field << 3) | 2))
            out.append(varint(UInt64(payload.count)))
            out.append(payload)
            return out
        }
        func varintField(_ field: Int, _ value: UInt64) -> Data {
            var out = varint(UInt64((field << 3) | 0))
            out.append(varint(value))
            return out
        }
        func otpEntry(secret: Data, name: String, issuer: String, alg: UInt64 = 1, digits: UInt64 = 1, type: UInt64 = 2) -> Data {
            var entry = Data()
            entry.append(bytesField(1, secret))
            entry.append(bytesField(2, Data(name.utf8)))
            entry.append(bytesField(3, Data(issuer.utf8)))
            entry.append(varintField(4, alg))
            entry.append(varintField(5, digits))
            entry.append(varintField(6, type))
            return bytesField(1, entry)
        }

        let secret1 = try #require(Base32.decode("JBSWY3DPEHPK3PXP"))
        let secret2 = try #require(Base32.decode("GEZDGNBVGY3TQOJQ"))
        var payload = Data()
        payload.append(otpEntry(secret: secret1, name: "Corp VPN:ivan@company.ru", issuer: "Corp VPN"))
        payload.append(otpEntry(secret: secret2, name: "GitHub:cryzer", issuer: "GitHub", alg: 2, digits: 2, type: 2))
        payload.append(otpEntry(secret: secret1, name: "Legacy HOTP", issuer: "Old", type: 1))
        payload.append(varintField(2, 1)) // version = 1

        let b64 = payload.base64EncodedString()
        // Simulate '+' turned into space in query string as well.
        let encoded = b64.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)!
        let uri = "otpauth-migration://offline?data=\(encoded)"

        let result = try OTPAuthURI.parse(uri)
        #expect(result.skippedUnsupported == 1)
        #expect(result.accounts.count == 2)
        #expect(result.accounts[0].issuer == "Corp VPN")
        #expect(result.accounts[0].label == "ivan@company.ru")
        #expect(result.accounts[0].secret == secret1)
        #expect(result.accounts[1].issuer == "GitHub")
        #expect(result.accounts[1].label == "cryzer")
        #expect(result.accounts[1].algorithm == .sha256)
        #expect(result.accounts[1].digits == 8)
    }
}

@MainActor
@Suite struct AuthenticatorStoreTests {
    private func makeDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "mely-auth-test-\(UUID().uuidString)"))
    }

    @Test func addsPersistsReloadsAndUnloads() throws {
        let defaults = try makeDefaults()
        let vault = MockVault()
        let store = AuthenticatorStore(defaults: defaults, vault: vault)

        let vpn = try OTPAuthURI.manual(issuer: "Corp VPN", label: "ivan@corp.ru", secret: "JBSWY3DPEHPK3PXP")
        let added = try #require(try store.add(vpn))
        #expect(added.isPinned)
        #expect(store.primaryAccount?.id == added.id)
        #expect(vault.stored != nil)

        // Duplicate is ignored.
        #expect(try store.add(vpn) == nil)
        #expect(store.accounts.count == 1)

        // Unloading clears memory without wiping saved data.
        store.unload()
        #expect(store.accounts.isEmpty)
        #expect(store.code(for: added) == nil)

        // Reloading restores account and generates matching code.
        let reloaded = AuthenticatorStore(defaults: defaults, vault: vault)
        reloaded.load()
        #expect(reloaded.accounts.count == 1)
        let restored = try #require(reloaded.accounts.first)
        let at = Date(timeIntervalSince1970: 1_700_000_022)
        #expect(reloaded.code(for: restored, at: at) == TOTP.code(secret: vpn.secret, at: at))
    }

    @Test func pinningAndRemovingUpdatesPrimary() throws {
        let defaults = try makeDefaults()
        let vault = MockVault()
        let store = AuthenticatorStore(defaults: defaults, vault: vault)

        let a = try OTPAuthURI.manual(issuer: "Corp VPN", secret: "JBSWY3DPEHPK3PXP")
        let b = try OTPAuthURI.manual(issuer: "GitHub", secret: "GEZDGNBVGY3TQOJQ")
        #expect(try store.addAll([a, b]) == 2)
        #expect(store.primaryAccount?.displayTitle == "Corp VPN")

        let githubId = try #require(store.accounts.first { $0.issuer == "GitHub" }?.id)
        store.setPinned(id: githubId)
        #expect(store.primaryAccount?.displayTitle == "GitHub")
        #expect(store.orderedAccounts.map(\.displayTitle) == ["GitHub", "Corp VPN"])

        try store.remove(id: githubId)
        #expect(store.accounts.count == 1)
        #expect(store.primaryAccount?.displayTitle == "Corp VPN")
        #expect(store.primaryAccount?.isPinned == true)

        try store.remove(id: try #require(store.primaryAccount?.id))
        #expect(store.accounts.isEmpty)
        #expect(vault.stored == nil)
    }

    @Test func settingsDefaultsAndPersistence() throws {
        let defaults = try makeDefaults()
        let settings = AuthenticatorSettings(defaults: defaults)
        #expect(settings.hotKeyEnabled)
        #expect(settings.hotKey == AuthenticatorSettings.defaultHotKey)
        #expect(settings.hotKey.label == "⌃⌥K")
        #expect(!settings.hidesCodes)

        var notifications = 0
        settings.changed = { notifications += 1 }
        settings.hotKey = FocusHotKey(code: 9, modifiers: FocusHotKey.command | FocusHotKey.option)
        settings.hidesCodes = true
        #expect(notifications == 2)

        let again = AuthenticatorSettings(defaults: defaults)
        #expect(again.hotKey.label == "⌥⌘V")
        #expect(again.hidesCodes)
    }
}
