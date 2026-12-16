import Foundation
import MelyCore

/// Previews under the notch when copying a 2FA code via the global shortcut.
public enum AuthenticatorPeeks {
    public static let copiedId = "authenticator-copied"
    public static let emptyId = "authenticator-empty"

    /// Shown briefly after pressing the global copy hotkey (e.g. `⌃⌥K`).
    public static func copied(account: AuthenticatorAccount, code: String,
                              remainingSeconds: Int, hidesCode: Bool) -> PeekContent {
        let title = hidesCode ? "Код скопирован" : "Скопировано · \(TOTP.format(code))"
        let subtitle = "\(account.displayTitle) · действует ещё \(remainingSeconds) сек"
        return PeekContent(
            id: copiedId,
            symbol: "key.fill",
            tint: remainingSeconds <= 5 ? .orange : .green,
            title: title,
            subtitle: subtitle
        )
    }

    /// Shown when the shortcut is pressed before any key has been added.
    public static func empty() -> PeekContent {
        PeekContent(
            id: emptyId,
            symbol: "key.fill",
            tint: .orange,
            title: "Нет ключей 2FA",
            subtitle: "Добавь QR-код из Google Authenticator",
            actionTitle: "Настроить"
        )
    }
}
