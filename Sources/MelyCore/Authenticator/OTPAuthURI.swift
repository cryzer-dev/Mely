import Foundation

/// One account decoded from an `otpauth://` URI, a Google Authenticator export QR code, or manual entry.
public struct OTPAuthImport: Equatable, Sendable {
    public let issuer: String
    public let label: String
    public let secret: Data
    public let algorithm: TOTP.Algorithm
    public let digits: Int
    public let period: Int

    public init(issuer: String, label: String, secret: Data,
                algorithm: TOTP.Algorithm = .sha1, digits: Int = 6, period: Int = 30) {
        self.issuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.secret = secret
        self.algorithm = algorithm
        self.digits = digits
        self.period = period
    }

    public var displayTitle: String {
        if !issuer.isEmpty { return issuer }
        if !label.isEmpty { return label }
        return "2FA"
    }

    public var displaySubtitle: String? {
        if !issuer.isEmpty, !label.isEmpty, label != issuer { return label }
        return nil
    }
}

public struct OTPAuthParseResult: Equatable, Sendable {
    public let accounts: [OTPAuthImport]
    /// Accounts in a batch export that could not be imported (e.g. HOTP or MD5).
    public let skippedUnsupported: Int

    public init(accounts: [OTPAuthImport], skippedUnsupported: Int = 0) {
        self.accounts = accounts
        self.skippedUnsupported = skippedUnsupported
    }
}

public enum OTPAuthParseError: Error, Equatable, LocalizedError {
    case invalidURI
    case unsupportedType(String)
    case missingSecret
    case invalidSecret
    case invalidMigrationPayload
    case noSupportedAccounts

    public var errorDescription: String? {
        switch self {
        case .invalidURI:
            "Не удалось распознать ссылку otpauth:// или экспорт Google Authenticator"
        case .unsupportedType(let type):
            "Тип «\(type)» не поддерживается — поддерживаются только коды TOTP"
        case .missingSecret:
            "В ссылке нет секретного ключа"
        case .invalidSecret:
            "Секретный ключ не похож на корректный Base32"
        case .invalidMigrationPayload:
            "Не удалось расшифровать QR-код экспорта Google Authenticator"
        case .noSupportedAccounts:
            "В этом QR-коде не найдено поддерживаемых TOTP-аккаунтов"
        }
    }
}

/// Parses standard `otpauth://totp/...` URIs and Google Authenticator `otpauth-migration://offline?data=...` exports.
public enum OTPAuthURI {
    public static func parse(_ raw: String) throws -> OTPAuthParseResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased() else {
            throw OTPAuthParseError.invalidURI
        }
        switch scheme {
        case "otpauth":
            return OTPAuthParseResult(accounts: [try parseStandard(components)])
        case "otpauth-migration":
            return try parseMigration(components)
        default:
            throw OTPAuthParseError.invalidURI
        }
    }

    /// Creates an `OTPAuthImport` from manually typed issuer, optional label and Base32 secret.
    public static func manual(issuer: String, label: String = "", secret base32: String,
                              algorithm: TOTP.Algorithm = .sha1, digits: Int = 6, period: Int = 30) throws -> OTPAuthImport {
        let trimmedSecret = base32.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSecret.isEmpty else { throw OTPAuthParseError.missingSecret }
        guard let secret = Base32.decode(trimmedSecret) else { throw OTPAuthParseError.invalidSecret }
        return OTPAuthImport(issuer: issuer, label: label, secret: secret,
                             algorithm: algorithm, digits: digits, period: period)
    }

    // MARK: Standard otpauth://totp/...

    private static func parseStandard(_ components: URLComponents) throws -> OTPAuthImport {
        let type = (components.host ?? "").lowercased()
        guard type == "totp" else {
            throw type.isEmpty ? OTPAuthParseError.invalidURI : OTPAuthParseError.unsupportedType(type)
        }
        let query = Dictionary(
            (components.queryItems ?? []).map { ($0.name.lowercased(), $0.value ?? "") },
            uniquingKeysWith: { _, last in last }
        )
        guard let secretText = query["secret"], !secretText.isEmpty else {
            throw OTPAuthParseError.missingSecret
        }
        guard let secret = Base32.decode(secretText) else {
            throw OTPAuthParseError.invalidSecret
        }

        let rawPath = components.path.hasPrefix("/") ? String(components.path.dropFirst()) : components.path
        let (pathIssuer, accountLabel) = splitLabel(rawPath)
        let queryIssuer = query["issuer"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let issuer = !queryIssuer.isEmpty ? queryIssuer : pathIssuer

        let algorithm: TOTP.Algorithm
        if let alg = query["algorithm"], !alg.isEmpty {
            algorithm = TOTP.Algorithm(otpAuthName: alg) ?? .sha1
        } else {
            algorithm = .sha1
        }
        let digits = query["digits"].flatMap(Int.init).flatMap { (6...8).contains($0) ? $0 : nil } ?? 6
        let period = query["period"].flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil } ?? 30

        return OTPAuthImport(issuer: issuer, label: accountLabel, secret: secret,
                             algorithm: algorithm, digits: digits, period: period)
    }

    private static func splitLabel(_ raw: String) -> (issuer: String, label: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let colon = trimmed.firstIndex(of: ":") {
            let issuer = String(trimmed[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines)
            let account = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            return (issuer, account)
        }
        return ("", trimmed)
    }

    // MARK: Google Authenticator otpauth-migration://offline?data=...

    private static func parseMigration(_ components: URLComponents) throws -> OTPAuthParseResult {
        guard let dataParam = components.queryItems?.first(where: { $0.name.lowercased() == "data" })?.value,
              !dataParam.isEmpty else {
            throw OTPAuthParseError.invalidMigrationPayload
        }
        // Some QR readers/URL encoders turn '+' into space in query strings; restore before Base64 decoding.
        let normalized = dataParam
            .replacingOccurrences(of: " ", with: "+")
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let padded = normalized.count % 4 == 0
            ? normalized
            : normalized + String(repeating: "=", count: 4 - (normalized.count % 4))
        guard let payload = Data(base64Encoded: padded) else {
            throw OTPAuthParseError.invalidMigrationPayload
        }
        return try decodeMigrationPayload(payload)
    }

    /// Minimal Protobuf wire decoder for Google Authenticator's `MigrationPayload`.
    static func decodeMigrationPayload(_ data: Data) throws -> OTPAuthParseResult {
        var reader = ProtobufReader(data)
        var accounts: [OTPAuthImport] = []
        var skipped = 0

        while !reader.isAtEnd {
            let (fieldNumber, wireType) = try reader.readTag()
            if fieldNumber == 1, wireType == 2 {
                let entryData = try reader.readBytes()
                if let entry = try decodeOtpParameters(entryData) {
                    accounts.append(entry)
                } else {
                    skipped += 1
                }
            } else {
                try reader.skip(wireType: wireType)
            }
        }

        if accounts.isEmpty {
            throw skipped > 0 ? OTPAuthParseError.noSupportedAccounts : OTPAuthParseError.invalidMigrationPayload
        }
        return OTPAuthParseResult(accounts: accounts, skippedUnsupported: skipped)
    }

    private static func decodeOtpParameters(_ data: Data) throws -> OTPAuthImport? {
        var reader = ProtobufReader(data)
        var secret = Data()
        var name = ""
        var issuer = ""
        var algorithmValue: UInt64 = 0
        var digitsValue: UInt64 = 0
        var typeValue: UInt64 = 0

        while !reader.isAtEnd {
            let (fieldNumber, wireType) = try reader.readTag()
            switch (fieldNumber, wireType) {
            case (1, 2): secret = try reader.readBytes()
            case (2, 2): name = try reader.readString()
            case (3, 2): issuer = try reader.readString()
            case (4, 0): algorithmValue = try reader.readVarint()
            case (5, 0): digitsValue = try reader.readVarint()
            case (6, 0): typeValue = try reader.readVarint()
            default: try reader.skip(wireType: wireType)
            }
        }

        // OtpType: 0 = UNSPECIFIED (TOTP), 1 = HOTP (unsupported), 2 = TOTP.
        guard typeValue == 0 || typeValue == 2 else { return nil }
        guard !secret.isEmpty else { return nil }

        // Algorithm: 0 = UNSPECIFIED, 1 = SHA1, 2 = SHA256, 3 = SHA512, 4 = MD5 (unsupported).
        let algorithm: TOTP.Algorithm
        switch algorithmValue {
        case 0, 1: algorithm = .sha1
        case 2: algorithm = .sha256
        case 3: algorithm = .sha512
        default: return nil
        }

        // DigitCount: 0 = UNSPECIFIED (6), 1 = SIX (6), 2 = EIGHT (8).
        let digits: Int
        switch digitsValue {
        case 0, 1: digits = 6
        case 2: digits = 8
        default: return nil
        }

        let (nameIssuer, accountLabel) = splitLabel(name)
        let resolvedIssuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nameIssuer : issuer
        return OTPAuthImport(issuer: resolvedIssuer, label: accountLabel, secret: secret,
                             algorithm: algorithm, digits: digits, period: 30)
    }
}

private struct ProtobufReader {
    private let bytes: [UInt8]
    private var offset = 0

    init(_ data: Data) {
        self.bytes = Array(data)
    }

    var isAtEnd: Bool { offset >= bytes.count }

    mutating func readTag() throws -> (fieldNumber: Int, wireType: Int) {
        let raw = try readVarint()
        let wireType = Int(raw & 0x07)
        let fieldNumber = Int(raw >> 3)
        guard fieldNumber > 0 else { throw OTPAuthParseError.invalidMigrationPayload }
        return (fieldNumber, wireType)
    }

    mutating func readVarint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while offset < bytes.count {
            let byte = bytes[offset]
            offset += 1
            result |= UInt64(byte & 0x7F) << shift
            if (byte & 0x80) == 0 { return result }
            shift += 7
            if shift >= 64 { throw OTPAuthParseError.invalidMigrationPayload }
        }
        throw OTPAuthParseError.invalidMigrationPayload
    }

    mutating func readBytes() throws -> Data {
        let length = try readVarint()
        guard length <= UInt64(bytes.count - offset) else {
            throw OTPAuthParseError.invalidMigrationPayload
        }
        let end = offset + Int(length)
        let slice = Data(bytes[offset..<end])
        offset = end
        return slice
    }

    mutating func readString() throws -> String {
        let data = try readBytes()
        return String(decoding: data, as: UTF8.self)
    }

    mutating func skip(wireType: Int) throws {
        switch wireType {
        case 0:
            _ = try readVarint()
        case 1:
            guard offset + 8 <= bytes.count else { throw OTPAuthParseError.invalidMigrationPayload }
            offset += 8
        case 2:
            _ = try readBytes()
        case 5:
            guard offset + 4 <= bytes.count else { throw OTPAuthParseError.invalidMigrationPayload }
            offset += 4
        default:
            throw OTPAuthParseError.invalidMigrationPayload
        }
    }
}
