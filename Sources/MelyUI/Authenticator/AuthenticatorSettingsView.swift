import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MelyCore

/// The «Коды 2FA…» settings window: import from Google Authenticator QR codes (file, drag-and-drop,
/// or clipboard screenshot), manual secret entry, account pinning/removal, and global copy shortcut.
public struct AuthenticatorSettingsView: View {
    let store: AuthenticatorStore
    @Bindable var settings: AuthenticatorSettings
    /// Optional fixed timestamp for deterministic snapshots.
    let fixedNow: Date?
    let close: () -> Void

    @State private var isDropTargeted = false
    @State private var showManualEntry = false
    @State private var manualIssuer = ""
    @State private var manualLabel = ""
    @State private var manualSecretOrURI = ""
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    /// Accounts decoded from a multi-account Google Authenticator export QR, awaiting selection.
    @State private var pendingImport: [PendingAccount] = []

    public init(store: AuthenticatorStore, settings: AuthenticatorSettings,
                fixedNow: Date? = nil, pendingImport: [OTPAuthImport] = [],
                close: @escaping () -> Void) {
        self.store = store
        self.settings = settings
        self.fixedNow = fixedNow
        self.close = close
        _pendingImport = State(initialValue: pendingImport.map { PendingAccount(item: $0, selected: true) })
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Коды 2FA").font(.title3.weight(.semibold))
                Text("Одноразовые коды Google Authenticator (TOTP). Секретные ключи хранятся только в Связке ключей этого Mac и никуда не отправляются.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            importArea

            if !pendingImport.isEmpty {
                pendingPicker
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let statusMessage {
                Label(statusMessage, systemImage: "checkmark.circle.fill")
                    .font(.callout).foregroundStyle(.green)
                    .fixedSize(horizontal: false, vertical: true)
            }

            accountsSection

            Divider()

            hotKeyAndPrivacySection

            HStack {
                Spacer()
                Button("Готово", action: close).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }

    // MARK: Import area

    private var importArea: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.title2)
                        .foregroundStyle(isDropTargeted ? Color.accentColor : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Перетащи скриншот QR-кода сюда")
                            .font(.callout.weight(.medium))
                        Text("Подходит обычный QR-код сервиса или экспорт из Google Authenticator")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                HStack(spacing: 8) {
                    Button("Выбрать файл…", action: pickImageFile)
                        .controlSize(.small)
                    Button("Вставить из буфера", action: importFromClipboard)
                        .controlSize(.small)
                    Button(showManualEntry ? "Скрыть ручной ввод" : "Ввести вручную") {
                        withAnimation(.easeOut(duration: 0.15)) { showManualEntry.toggle() }
                    }
                    .controlSize(.small)
                    Spacer()
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isDropTargeted ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.28),
                                  style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
            )
            .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted, perform: handleDrop)

            if showManualEntry {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Название (например, Corp VPN)", text: $manualIssuer)
                        .textFieldStyle(.roundedBorder)
                    TextField("Аккаунт / почта (необязательно)", text: $manualLabel)
                        .textFieldStyle(.roundedBorder)
                    TextField("Секретный ключ Base32 или ссылка otpauth://…", text: $manualSecretOrURI)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Spacer()
                        Button("Добавить", action: addManual)
                            .disabled(manualSecretOrURI.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var pendingPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Найдено в Google Authenticator: \(pendingImport.count)")
                    .font(.callout.weight(.semibold))
                Spacer()
                let allSelected = pendingImport.allSatisfy(\.selected)
                Button(allSelected ? "Снять все" : "Выбрать все") {
                    for i in pendingImport.indices { pendingImport[i].selected = !allSelected }
                }
                .buttonStyle(.link)
                .font(.caption)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach($pendingImport) { $entry in
                        Toggle(isOn: $entry.selected) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.item.displayTitle).font(.callout.weight(.medium))
                                if let sub = entry.item.displaySubtitle {
                                    Text(sub).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 130)
            HStack {
                Button("Отмена") { pendingImport = [] }
                    .controlSize(.small)
                Spacer()
                let count = pendingImport.filter(\.selected).count
                Button("Импортировать (\(count))", action: confirmPendingImport)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(count == 0)
            }
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 1))
    }

    // MARK: Saved accounts

    private var accountsSection: some View {
        let accounts = store.orderedAccounts
        return VStack(alignment: .leading, spacing: 6) {
            Text("Ключи (\(accounts.count))").font(.headline)
            if accounts.isEmpty {
                Text("Пока нет ни одного ключа. Добавь QR-код выше — например, экспорт одного VPN-аккаунта из Google Authenticator.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 6)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let now = fixedNow ?? context.date
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(accounts) { account in
                                let code = store.code(for: account, at: now) ?? String(repeating: "0", count: account.digits)
                                HStack(spacing: 10) {
                                    Button {
                                        store.setPinned(id: account.id)
                                    } label: {
                                        Image(systemName: account.isPinned ? "pin.fill" : "pin")
                                            .foregroundStyle(account.isPinned ? Color.accentColor : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help(account.isPinned ? "Основной ключ для горячей клавиши" : "Сделать основным для горячей клавиши")

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(account.displayTitle).font(.callout.weight(.semibold)).lineLimit(1)
                                        if let sub = account.displaySubtitle {
                                            Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                    Text(TOTP.format(code))
                                        .font(.system(.callout, design: .monospaced).weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                    Button(role: .destructive) {
                                        removeAccount(account)
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Удалить ключ")
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                    .frame(maxHeight: 160)
                }
            }
        }
    }

    // MARK: Hotkey & privacy

    private var hotKeyAndPrivacySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Клавиша и приватность").font(.headline)
            Toggle("Копировать основной код по горячей клавише", isOn: $settings.hotKeyEnabled)
            HStack(spacing: 8) {
                Text("Сочетание клавиш")
                    .foregroundStyle(settings.hotKeyEnabled ? .primary : .secondary)
                HotKeyField(hotKey: $settings.hotKey)
                    .disabled(!settings.hotKeyEnabled)
                if settings.hotKey != AuthenticatorSettings.defaultHotKey {
                    Button("Сбросить") { settings.hotKey = AuthenticatorSettings.defaultHotKey }
                        .buttonStyle(.link)
                        .disabled(!settings.hotKeyEnabled)
                }
            }
            Toggle("Скрывать цифры в челке до наведения", isOn: $settings.hidesCodes)
        }
    }

    // MARK: Actions

    private func pickImageFile() {
        clearMessages()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "Выбери скриншот или фото QR-кода (обычного или экспорта из Google Authenticator)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importFromURL(url)
    }

    private func importFromClipboard() {
        clearMessages()
        let pasteboard = NSPasteboard.general
        if let image = NSImage(pasteboard: pasteboard) {
            let payloads = QRCodeReader.payloads(from: image)
            if !payloads.isEmpty {
                importPayloads(payloads)
                return
            }
        }
        if let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            importText(text)
            return
        }
        errorMessage = "В буфере обмена нет картинки с QR-кодом или ссылки otpauth://"
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        clearMessages()
        var accepted = false
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.isFileURL else { return }
                    Task { @MainActor in importFromURL(url) }
                }
            } else if provider.canLoadObject(ofClass: NSImage.self) {
                accepted = true
                _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
                    guard let image = object as? NSImage else { return }
                    Task { @MainActor in
                        let payloads = QRCodeReader.payloads(from: image)
                        importPayloads(payloads)
                    }
                }
            }
        }
        return accepted
    }

    private func importFromURL(_ url: URL) {
        let payloads = QRCodeReader.payloads(from: url)
        importPayloads(payloads)
    }

    private func importPayloads(_ payloads: [String]) {
        guard !payloads.isEmpty else {
            errorMessage = "QR-код на изображении не найден"
            return
        }
        var found: [OTPAuthImport] = []
        var skipped = 0
        var lastError: Error?
        for payload in payloads {
            do {
                let result = try OTPAuthURI.parse(payload)
                found.append(contentsOf: result.accounts)
                skipped += result.skippedUnsupported
            } catch {
                lastError = error
            }
        }
        if found.isEmpty {
            errorMessage = lastError?.localizedDescription ?? OTPAuthParseError.invalidURI.localizedDescription
            return
        }
        handleParsedAccounts(found, skipped: skipped)
    }

    private func importText(_ text: String) {
        do {
            let result = try OTPAuthURI.parse(text)
            handleParsedAccounts(result.accounts, skipped: result.skippedUnsupported)
        } catch {
            // Fall back to pre-filling the manual Base32 form if it looks like a raw Base32 secret.
            if Base32.decode(text) != nil {
                manualSecretOrURI = text
                showManualEntry = true
                statusMessage = "Ключ вставлен — укажи название и нажми «Добавить»"
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func addManual() {
        clearMessages()
        let raw = manualSecretOrURI.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.lowercased().hasPrefix("otpauth://") || raw.lowercased().hasPrefix("otpauth-migration://") {
            importText(raw)
            if errorMessage == nil {
                manualIssuer = ""
                manualLabel = ""
                manualSecretOrURI = ""
            }
            return
        }
        do {
            let name = manualIssuer.trimmingCharacters(in: .whitespacesAndNewlines)
            let item = try OTPAuthURI.manual(issuer: name.isEmpty ? "2FA" : name,
                                             label: manualLabel,
                                             secret: raw)
            if try store.add(item) != nil {
                statusMessage = "Добавлено: \(item.displayTitle)"
                manualIssuer = ""
                manualLabel = ""
                manualSecretOrURI = ""
                showManualEntry = false
            } else {
                statusMessage = "Этот ключ уже добавлен"
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleParsedAccounts(_ items: [OTPAuthImport], skipped: Int) {
        if items.count == 1, let single = items.first {
            do {
                if try store.add(single) != nil {
                    statusMessage = "Добавлено: \(single.displayTitle)"
                        + (skipped > 0 ? " (пропущено неподдерживаемых: \(skipped))" : "")
                } else {
                    statusMessage = "Ключ «\(single.displayTitle)» уже добавлен"
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            pendingImport = items.map { PendingAccount(item: $0, selected: true) }
            statusMessage = skipped > 0 ? "Выбери нужные аккаунты (пропущено HOTP: \(skipped))" : nil
        }
    }

    private func confirmPendingImport() {
        clearMessages()
        let chosen = pendingImport.filter(\.selected).map(\.item)
        guard !chosen.isEmpty else { return }
        do {
            let added = try store.addAll(chosen)
            pendingImport = []
            statusMessage = added > 0 ? "Импортировано ключей: \(added)" : "Выбранные ключи уже добавлены"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeAccount(_ account: AuthenticatorAccount) {
        clearMessages()
        do {
            try store.remove(id: account.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func clearMessages() {
        statusMessage = nil
        errorMessage = nil
    }
}

private struct PendingAccount: Identifiable {
    let id = UUID()
    let item: OTPAuthImport
    var selected: Bool
}
