import Foundation
import CryptoKit

/// Time-based One-Time Password generator (RFC 6238), compatible with Google Authenticator.
public enum TOTP {
    public enum Algorithm: String, Codable, CaseIterable, Sendable {
        case sha1 = "SHA1"
        case sha256 = "SHA256"
        case sha512 = "SHA512"

        public init?(otpAuthName: String) {
            switch otpAuthName.uppercased() {
            case "SHA1", "SHA-1": self = .sha1
            case "SHA256", "SHA-256": self = .sha256
            case "SHA512", "SHA-512": self = .sha512
            default: return nil
            }
        }
    }

    /// Computes a zero-padded TOTP code for `secret` at `date`.
    public static func code(secret: Data, at date: Date = Date(), period: Int = 30,
                            digits: Int = 6, algorithm: Algorithm = .sha1) -> String {
        let step = max(1, period)
        let digitCount = min(max(digits, 6), 8)
        let timestamp = max(0, Int64(floor(date.timeIntervalSince1970)))
        let counter = UInt64(timestamp / Int64(step))
        var bigEndianCounter = counter.bigEndian
        let counterData = withUnsafeBytes(of: &bigEndianCounter) { Data($0) }

        let digest = hmac(algorithm: algorithm, key: secret, message: counterData)
        guard let lastByte = digest.last else { return String(repeating: "0", count: digitCount) }
        let offset = Int(lastByte & 0x0F)
        guard offset + 3 < digest.count else { return String(repeating: "0", count: digitCount) }

        let binary =
            (UInt32(digest[offset] & 0x7F) << 24) |
            (UInt32(digest[offset + 1]) << 16) |
            (UInt32(digest[offset + 2]) << 8) |
            UInt32(digest[offset + 3])

        let modulo: UInt32 = switch digitCount {
        case 6: 1_000_000
        case 7: 10_000_000
        default: 100_000_000
        }
        let otp = binary % modulo
        return String(format: "%0\(digitCount)u", otp)
    }

    /// Inserts a thin grouping space for readability (`123456` → `123 456`, `12345678` → `1234 5678`).
    public static func format(_ code: String) -> String {
        let count = code.count
        guard count == 6 || count == 8 else { return code }
        let mid = code.index(code.startIndex, offsetBy: count / 2)
        return "\(code[..<mid]) \(code[mid...])"
    }

    /// Seconds left in the current step, in `(0, period]`.
    public static func remaining(at date: Date = Date(), period: Int = 30) -> TimeInterval {
        let step = Double(max(1, period))
        let elapsed = date.timeIntervalSince1970.truncatingRemainder(dividingBy: step)
        let normalized = elapsed < 0 ? elapsed + step : elapsed
        let left = step - normalized
        return left > 0 ? left : step
    }

    /// Whole seconds left for display, in `1...period`.
    public static func remainingSeconds(at date: Date = Date(), period: Int = 30) -> Int {
        let step = max(1, period)
        return min(step, max(1, Int(ceil(remaining(at: date, period: step)))))
    }

    /// Fraction of the current period remaining, in `(0, 1]`.
    public static func progress(at date: Date = Date(), period: Int = 30) -> Double {
        let step = Double(max(1, period))
        return min(1, max(0, remaining(at: date, period: period) / step))
    }

    /// True during the final 5 seconds of a step.
    public static func isExpiringSoon(at date: Date = Date(), period: Int = 30) -> Bool {
        remainingSeconds(at: date, period: period) <= 5
    }

    private static func hmac(algorithm: Algorithm, key: Data, message: Data) -> [UInt8] {
        let symmetricKey = SymmetricKey(data: key)
        switch algorithm {
        case .sha1:
            return Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: symmetricKey))
        case .sha256:
            return Array(HMAC<SHA256>.authenticationCode(for: message, using: symmetricKey))
        case .sha512:
            return Array(HMAC<SHA512>.authenticationCode(for: message, using: symmetricKey))
        }
    }
}
