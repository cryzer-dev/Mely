import AppKit
import SwiftUI
import Observation
import OSLog
import MelyCore
import MelyUI

private let logger = Logger(subsystem: "dev.mely.app", category: "authenticator")

/// 2FA / TOTP codes (compatible with Google Authenticator): stored in macOS Keychain,
/// shown in the «Коды 2FA» tab, and copied on demand via a global shortcut (`⌃⌥K`).
@MainActor
@Observable
final class AuthenticatorIntegration: Integration {
    let id = "authenticator"
    let displayName = "Коды 2FA"
    let summary = "Одноразовые коды Google Authenticator в челке и по горячей клавише"
    private(set) var status: IntegrationStatus = .off

    let store = AuthenticatorStore()
    @ObservationIgnored let settings = AuthenticatorSettings()
    /// Preview under the notch when copying via the global shortcut.
    @ObservationIgnored var peek: ((PeekContent) -> Void)?

    @ObservationIgnored private var hotKey: GlobalHotKey?
    @ObservationIgnored private var settingsWindow: NSWindow?

    var actions: [IntegrationAction] {
        guard status != .off else { return [] }
        return [IntegrationAction(id: "settings", title: "Коды 2FA…") { [weak self] in self?.showSettings() }]
    }

    func start() async {
        guard status == .off else { return }
        store.load()
        store.onChange = { [weak self] in self?.refreshStatus() }
        settings.changed = { [weak self] in self?.registerHotKey() }
        refreshStatus()
        registerHotKey()
        logger.info("authenticator started with \(self.store.accounts.count) accounts")
    }

    func stop() async {
        hotKey = nil
        store.onChange = nil
        settings.changed = nil
        settingsWindow?.close()
        settingsWindow = nil
        store.unload()
        status = .off
        logger.info("authenticator stopped")
    }

    /// Copies `account`'s live TOTP code to the clipboard (and optionally peeks under the notch).
    func copy(_ account: AuthenticatorAccount, announcePeek: Bool = false) {
        let now = Date()
        guard let code = store.code(for: account, at: now) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(code, forType: .string)
        SoundEngine.shared.play(.pop)
        if announcePeek {
            let remaining = TOTP.remainingSeconds(at: now, period: account.period)
            peek?(AuthenticatorPeeks.copied(account: account, code: code,
                                            remainingSeconds: remaining, hidesCode: settings.hidesCodes))
        }
    }

    /// Copies the pinned (or first) account when the global shortcut fires.
    func copyPrimary() {
        guard status != .off else { return }
        if let primary = store.primaryAccount {
            copy(primary, announcePeek: true)
        } else {
            peek?(AuthenticatorPeeks.empty())
        }
    }

    /// Handles QR image files dropped onto the notch while the «Коды 2FA» tab is open.
    /// Returns `true` if at least one QR code was decoded and handled.
    func handleDroppedFiles(_ urls: [URL]) -> Bool {
        guard status != .off else { return false }
        var accounts: [OTPAuthImport] = []
        for url in urls {
            for payload in QRCodeReader.payloads(from: url) {
                if let result = try? OTPAuthURI.parse(payload) {
                    accounts.append(contentsOf: result.accounts)
                }
            }
        }
        guard !accounts.isEmpty else { return false }
        SoundEngine.shared.play(.drop)
        if accounts.count == 1, let single = accounts.first {
            do {
                _ = try store.add(single)
                peek?(PeekContent(id: "authenticator-imported", symbol: "key.fill", tint: .green,
                                  title: "Ключ добавлен", subtitle: single.displayTitle))
            } catch {
                showSettings()
            }
        } else {
            showSettings(pendingImport: accounts)
        }
        return true
    }

    func showSettings(pendingImport: [OTPAuthImport] = []) {
        settingsWindow?.close()
        let view = AuthenticatorSettingsView(store: store, settings: settings, pendingImport: pendingImport) { [weak self] in
            self?.settingsWindow?.close()
            self?.settingsWindow = nil
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Mely — коды 2FA"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        settingsWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func refreshStatus() {
        status = store.accounts.isEmpty ? .needsSetup("Добавь ключ в настройках") : .running
    }

    private func registerHotKey() {
        guard status != .off, settings.hotKeyEnabled else {
            hotKey = nil
            return
        }
        let code = settings.hotKeyCode, modifiers = settings.hotKeyModifiers
        if let hotKey, hotKey.keyCode == code, hotKey.modifiers == modifiers { return }
        hotKey = nil
        hotKey = GlobalHotKey(keyCode: code, modifiers: modifiers) { [weak self] in self?.copyPrimary() }
    }
}
