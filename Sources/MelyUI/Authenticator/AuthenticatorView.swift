import SwiftUI
import MelyCore

/// The «Коды 2FA» tab inside the expanded island: live TOTP codes with countdown rings;
/// one click copies the code to the clipboard.
public struct AuthenticatorView: View {
    let store: AuthenticatorStore
    let settings: AuthenticatorSettings
    /// Optional fixed timestamp for deterministic snapshots and layout checks.
    let fixedNow: Date?
    let copy: (AuthenticatorAccount) -> Void
    let openSettings: () -> Void
    /// Account whose row shows «Скопировано» right now.
    @State private var copiedId: String?
    @State private var clearCopiedTask: Task<Void, Never>?

    public init(store: AuthenticatorStore, settings: AuthenticatorSettings,
                fixedNow: Date? = nil, copiedId: String? = nil,
                copy: @escaping (AuthenticatorAccount) -> Void,
                openSettings: @escaping () -> Void) {
        self.store = store
        self.settings = settings
        self.fixedNow = fixedNow
        _copiedId = State(initialValue: copiedId)
        self.copy = copy
        self.openSettings = openSettings
    }

    public var body: some View {
        let accounts = store.orderedAccounts
        Group {
            if accounts.isEmpty {
                emptyState
            } else {
                listState(accounts)
            }
        }
        .foregroundStyle(.white)
        .onDisappear { clearCopiedTask?.cancel() }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "key.fill")
                .font(.system(size: 18))
                .foregroundStyle(.white.opacity(MelyInk.tertiary))
            Text("Нет ключей 2FA")
                .font(.system(size: MelyType.title, weight: .medium))
                .foregroundStyle(.white.opacity(MelyInk.secondary))
                .lineLimit(1)
            Text("Перетащи QR-код из Google Authenticator или добавь ключ вручную")
                .font(.system(size: MelyType.caption))
                .foregroundStyle(.white.opacity(MelyInk.tertiary))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: { MelyHaptics.tap(); openSettings() }) {
                Text("Добавить ключ")
                    .font(.system(size: MelyType.footnote, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(.white.opacity(MelyFill.selected), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .layoutProbe("authenticator.empty", inside: "content")
        .islandPart()
    }

    private func listState(_ accounts: [AuthenticatorAccount]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let now = fixedNow ?? context.date
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(accounts) { account in
                            let code = store.code(for: account, at: now) ?? String(repeating: "0", count: account.digits)
                            let progress = TOTP.progress(at: now, period: account.period)
                            let remaining = TOTP.remainingSeconds(at: now, period: account.period)
                            let expiring = TOTP.isExpiringSoon(at: now, period: account.period)
                            AuthenticatorRow(
                                account: account,
                                code: code,
                                progress: progress,
                                remainingSeconds: remaining,
                                expiring: expiring,
                                showPinBadge: accounts.count > 1 && account.isPinned,
                                hidesCode: settings.hidesCodes,
                                justCopied: copiedId == account.id
                            ) {
                                copy(account)
                                flashCopied(account.id)
                            }
                            .layoutProbe("authenticator.row.\(account.id)", inside: "authenticator.list")
                        }
                    }
                    .background(GeometryReader { geo in
                        Color.clear.preference(key: IslandPartHeightKey.self,
                                               value: Self.listHeight(rows: geo.size.height, count: accounts.count))
                    })
                }
                .layoutProbe("authenticator.list", inside: "content", scrolls: true)
            }
            footer(primary: accounts.first)
        }
    }

    private func footer(primary: AuthenticatorAccount?) -> some View {
        HStack(spacing: 8) {
            if settings.hotKeyEnabled, let primary {
                Text("\(settings.hotKey.label) — \(primary.displayTitle)")
                    .font(.system(size: MelyType.caption))
                    .foregroundStyle(.white.opacity(MelyInk.tertiary))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button("Настроить", action: { MelyHaptics.tap(); openSettings() })
                .buttonStyle(.plain)
                .font(.system(size: MelyType.caption, weight: .medium))
                .foregroundStyle(.white.opacity(MelyInk.secondary))
                .fixedSize()
        }
        .layoutProbe("authenticator.footer", inside: "content")
        .islandPart(spacing: 6)
    }

    private func flashCopied(_ id: String) {
        withAnimation(MelyMotion.hover) { copiedId = id }
        clearCopiedTask?.cancel()
        clearCopiedTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(MelyMotion.hover) {
                if copiedId == id { copiedId = nil }
            }
        }
    }

    /// Room for up to 3.4 rows before scrolling so the island grows naturally with the list.
    static func listHeight(rows height: CGFloat, count: Int) -> CGFloat {
        guard count > 0 else { return height }
        let spacing: CGFloat = 6
        let row = (height + spacing) / CGFloat(count)
        let shown: CGFloat = count <= 3 ? CGFloat(count) : 3.4
        return row * shown - spacing
    }
}

private struct AuthenticatorRow: View {
    let account: AuthenticatorAccount
    let code: String
    let progress: Double
    let remainingSeconds: Int
    let expiring: Bool
    let showPinBadge: Bool
    let hidesCode: Bool
    let justCopied: Bool
    let copy: () -> Void
    @State private var hovering = false

    private var shownCode: String {
        if hidesCode && !hovering {
            return account.digits == 8 ? "•••• ••••" : "••• •••"
        }
        return TOTP.format(code)
    }

    var body: some View {
        Button(action: { MelyHaptics.tap(); copy() }) {
            HStack(spacing: 10) {
                CountdownRing(progress: progress, seconds: remainingSeconds, expiring: expiring)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(account.displayTitle)
                            .font(.system(size: MelyType.title, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if showPinBadge {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(MelyInk.tertiary))
                        }
                    }
                    if let subtitle = account.displaySubtitle {
                        Text(subtitle)
                            .font(.system(size: MelyType.caption))
                            .foregroundStyle(.white.opacity(MelyInk.secondary))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 8)
                if justCopied {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: MelyType.footnote, weight: .semibold))
                        Text("Скопировано")
                            .font(.system(size: MelyType.footnote, weight: .semibold))
                    }
                    .foregroundStyle(MelyTint.done)
                    .fixedSize()
                } else {
                    HStack(spacing: 6) {
                        Text(shownCode)
                            .font(.system(size: MelyType.headline, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(expiring ? MelyTint.approval : .white.opacity(MelyInk.primary))
                            .fixedSize()
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: MelyType.caption, weight: .medium))
                            .foregroundStyle(.white.opacity(hovering ? MelyInk.primary : MelyInk.tertiary))
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.white.opacity(hovering ? MelyFill.raised : MelyFill.card),
                        in: RoundedRectangle(cornerRadius: MelyRadius.large))
            .contentShape(RoundedRectangle(cornerRadius: MelyRadius.large))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(MelyMotion.hover, value: hovering)
        .help("Скопировать код \(account.displayTitle)")
        .accessibilityLabel("\(account.displayTitle), код \(TOTP.format(code)), осталось \(remainingSeconds) секунд")
        .accessibilityHint("Нажмите, чтобы скопировать код")
    }
}

private struct CountdownRing: View {
    let progress: Double
    let seconds: Int
    let expiring: Bool

    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.12), lineWidth: 2.2)
            Circle()
                .trim(from: 0, to: CGFloat(progress))
                .stroke(expiring ? MelyTint.approval : MelyTint.done,
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(seconds)")
                .font(.system(size: MelyType.micro, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(expiring ? MelyTint.approval : .white.opacity(MelyInk.strong))
        }
        .frame(width: 26, height: 26)
        .fixedSize()
    }
}
