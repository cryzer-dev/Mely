import Foundation
import Observation

/// Settings for the «Коды 2FA» integration: global copy shortcut and privacy masking.
@MainActor
@Observable
public final class AuthenticatorSettings {
    /// Global shortcut copies the pinned (or first) account's code without opening the notch.
    public var hotKeyEnabled: Bool { didSet { save() } }
    /// Carbon virtual key code and modifiers; ⌃⌥K by default.
    public var hotKeyCode: Int { didSet { save() } }
    public var hotKeyModifiers: Int { didSet { save() } }
    /// Mask digits (`••• •••`) in the notch and peek until hovered or copied (handy during screen sharing).
    public var hidesCodes: Bool { didSet { save() } }
    /// Notified after every change so the integration re-registers the shortcut.
    @ObservationIgnored public var changed: (() -> Void)?

    /// `kVK_ANSI_K` (40), `controlKey | optionKey` (`⌃⌥K`).
    public static let defaultHotKey = FocusHotKey(code: 40, modifiers: FocusHotKey.control | FocusHotKey.option)

    /// Both parts saved at once so the shortcut is never half-updated.
    public var hotKey: FocusHotKey {
        get { FocusHotKey(code: hotKeyCode, modifiers: hotKeyModifiers) }
        set {
            batching = true
            hotKeyCode = newValue.code
            hotKeyModifiers = newValue.modifiers
            batching = false
            save()
        }
    }

    @ObservationIgnored private var batching = false
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "authenticator"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.dictionary(forKey: Self.key)
        hotKeyEnabled = saved?["hotKeyEnabled"] as? Bool ?? true
        hotKeyCode = saved?["keyCode"] as? Int ?? Self.defaultHotKey.code
        hotKeyModifiers = saved?["keyModifiers"] as? Int ?? Self.defaultHotKey.modifiers
        hidesCodes = saved?["hidesCodes"] as? Bool ?? false
    }

    private func save() {
        guard !batching else { return }
        defaults.set([
            "hotKeyEnabled": hotKeyEnabled,
            "keyCode": hotKeyCode,
            "keyModifiers": hotKeyModifiers,
            "hidesCodes": hidesCodes,
        ], forKey: Self.key)
        changed?()
    }
}
