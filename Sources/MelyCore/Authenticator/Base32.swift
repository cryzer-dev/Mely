import Foundation

/// RFC 4648 Base32 codec used by `otpauth://` TOTP secrets.
public enum Base32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)

    /// Decodes a Base32 string, ignoring whitespace, hyphens and optional `=` padding.
    /// Returns `nil` when empty or containing characters outside the Base32 alphabet.
    public static func decode(_ string: String) -> Data? {
        var cleaned: [UInt8] = []
        cleaned.reserveCapacity(string.utf8.count)
        var sawPadding = false
        for byte in string.utf8 {
            switch byte {
            case 0x20, 0x09, 0x0A, 0x0D, 0x2D: // space, tab, LF, CR, '-'
                continue
            case 0x3D: // '='
                sawPadding = true
                continue
            default:
                if sawPadding { return nil }
                cleaned.append(byte)
            }
        }
        guard !cleaned.isEmpty else { return nil }

        var output = Data()
        output.reserveCapacity((cleaned.count * 5) / 8)
        var buffer: UInt32 = 0
        var bitsLeft = 0

        for byte in cleaned {
            let value: UInt32
            switch byte {
            case 0x41...0x5A: value = UInt32(byte - 0x41)       // A-Z
            case 0x61...0x7A: value = UInt32(byte - 0x61)       // a-z
            case 0x32...0x37: value = UInt32(byte - 0x32 + 26)  // 2-7
            default: return nil
            }
            buffer = (buffer << 5) | value
            bitsLeft += 5
            if bitsLeft >= 8 {
                bitsLeft -= 8
                output.append(UInt8((buffer >> bitsLeft) & 0xFF))
            }
        }
        // Remaining trailing bits (if any) must be zero in valid Base32.
        if bitsLeft > 0, (buffer & ((1 << bitsLeft) - 1)) != 0 {
            return nil
        }
        return output.isEmpty ? nil : output
    }

    /// Encodes bytes as unpadded uppercase RFC 4648 Base32.
    public static func encode(_ data: Data) -> String {
        guard !data.isEmpty else { return "" }
        var out: [UInt8] = []
        out.reserveCapacity((data.count * 8 + 4) / 5)
        var buffer: UInt32 = 0
        var bitsLeft = 0
        for byte in data {
            buffer = (buffer << 8) | UInt32(byte)
            bitsLeft += 8
            while bitsLeft >= 5 {
                bitsLeft -= 5
                let index = Int((buffer >> bitsLeft) & 0x1F)
                out.append(alphabet[index])
            }
        }
        if bitsLeft > 0 {
            let index = Int((buffer << (5 - bitsLeft)) & 0x1F)
            out.append(alphabet[index])
        }
        return String(decoding: out, as: UTF8.self)
    }
}
