import SwiftUI

/// Page Paramètres : police de l'heure, personnage de l'avatar, son des notifications, démarrage automatique.
struct SettingsPage: View {
    let settings: AppSettings
    let sessions: SessionStore
    let usage: UsageModel
    @Environment(\.t) private var t
    /// The mascot picker is showing instead of the settings (a cast this size would crowd the page).
    @State private var pickingMascot = Self.debugShelf != nil
    /// The picker's shelf on screen.
    @State private var shelf: MascotGroup = Self.debugShelf ?? .desktop

    #if DEBUG
    /// Snapshots open the picker on a shelf with CLAWDIO_PICKER=movies.
    private static let debugShelf = ProcessInfo.processInfo.environment["CLAWDIO_PICKER"].flatMap(MascotGroup.init(rawValue:))
    #else
    private static let debugShelf: MascotGroup? = nil
    #endif

    var body: some View {
        ScrollIfLive {
            if pickingMascot { mascotPicker } else { content }
        }
    }

    // MARK: Mascot

    /// One row in Settings: the current mascot, and the way into the picker.
    private var mascotRow: some View {
        HStack(spacing: 12) {
            preview(settings.avatar, unit: 1.6)
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(t(.avatarTitle))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Text(settings.avatar.name)
                    .font(.system(size: 13, weight: .semibold))
            }
            Spacer()
            HStack(spacing: 4) {
                Text(t(.mascotCount, AvatarCharacter.allCases.count))
                Image(systemName: "chevron.right")
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            shelf = settings.avatar.group
            withAnimation(.snappy(duration: 0.25)) { pickingMascot = true }
        }
    }

    /// The picker: the shelves as tabs, the current shelf's mascots, and Done (back to Settings).
    private var mascotPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(t(.avatarTitle))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
                Button {
                    withAnimation(.snappy(duration: 0.25)) { pickingMascot = false }
                } label: {
                    Text(t(.done))
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .background(.white.opacity(0.14), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
            }
            HStack(spacing: 6) {
                ForEach(MascotGroup.allCases) { group in
                    let selected = shelf == group
                    Text(t(group.title))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(selected ? 1 : 0.55))
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(.white.opacity(selected ? 0.16 : 0.05), in: Capsule())
                        .overlay(alignment: .topTrailing) {
                            // Where the current mascot lives.
                            if group == settings.avatar.group {
                                Circle().fill(ClawdFigure.coral).frame(width: 5, height: 5).offset(x: -3, y: 3)
                            }
                        }
                        .contentShape(Capsule())
                        .onTapGesture { withAnimation(.snappy(duration: 0.2)) { shelf = group } }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(shelf.members) { option in
                    avatarChip(option)
                }
            }
            .id(shelf)
            .transition(.opacity)
        }
    }

    /// A mascot standing still, at `unit` points per grid unit.
    @ViewBuilder
    private func preview(_ option: AvatarCharacter, unit: CGFloat) -> some View {
        switch option {
        case .clawd: ClawdFigure(pose: ClawdPose(), unit: unit)
        case .clippy: ClippyFigure(pose: ClippyPose(), unit: unit)
        default: MascotFigure(character: option, scene: .still(unit: unit))
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            if settings.agents.claude {
                VStack(alignment: .leading, spacing: 8) {
                    signInRow
                    passRow
                }
            }

            agentsRow
            limitStyleRow
            if settings.limitStyle == .rings { ringLeadRow } else { notchBarRow }

            VStack(alignment: .leading, spacing: 8) {
                Text(t(.fontTitle))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                HStack(spacing: 8) {
                    ForEach(TimeFont.allCases) { option in
                        fontChip(option)
                    }
                }
            }

            mascotRow
            brightnessRow
            awdlRow
            updatesRow

            toggleRow(t(.soundToggle), isOn: sessions.soundEnabled) {
                sessions.setSoundEnabled($0)
            }
            toggleRow(t(.launchToggle), isOn: settings.launchAtLogin) {
                settings.setLaunchAtLogin($0)
            }
            toggleRow("Mascot talks (start, work, done, needs you)", isOn: sessions.bubbleEnabled) {
                sessions.setBubbleEnabled($0)
            }
            toggleRow(t(.haloToggle), isOn: settings.haloEnabled) {
                settings.setHaloEnabled($0)
            }
            toggleRow(t(.timerToggle), isOn: settings.taskTimer) {
                settings.setTaskTimer($0)
            }
            if settings.taskTimer, settings.limitStyle == .rings, usage.notchRings(lead: settings.ringLead).count > 1 {
                Text(t(.timerOnHover))
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.top, -8)
            }
            launchRow
            sideRow
            styleRow
            hoverRow
            if let error = settings.launchError {
                Text(error).font(.system(size: 10)).foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
        }
    }

    private func fontChip(_ option: TimeFont) -> some View {
        let selected = settings.timeFont == option
        return VStack(spacing: 5) {
            Text("20:00")
                .font(option.font(size: 13))
                .foregroundStyle(.white)
            Text(option.label(t))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.white.opacity(selected ? 0.9 : 0.45))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .background(.white.opacity(selected ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.white.opacity(selected ? 0.5 : 0), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.snappy(duration: 0.25)) { settings.setTimeFont(option) } }
    }

    /// Même carte que les polices : le personnage en taille notch, immobile, et son nom.
    private func avatarChip(_ option: AvatarCharacter) -> some View {
        let selected = settings.avatar == option
        return VStack(spacing: 4) {
            preview(option, unit: 1.75)
            Text(option.name)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.white.opacity(selected ? 0.9 : 0.45))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 58)
        .background(.white.opacity(selected ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.white.opacity(selected ? 0.5 : 0), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.snappy(duration: 0.25)) { settings.setAvatar(option) } }
    }

    private func toggleRow(_ title: String, isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
        HStack {
            Text(title).font(.system(size: 12))
            Spacer()
            Toggle("", isOn: Binding(get: { isOn }, set: set))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
        .frame(height: 22)
    }

    /// Extra brightness on the XDR display: the switch, what it does right now, and how strong (up to 2×).
    private var brightnessRow: some View {
        let boost = ExtraBrightness.shared
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t(.brightnessToggle)).font(.system(size: 12))
                    Text(brightnessDetail)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(2)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { boost.enabled }, set: { boost.setEnabled($0) }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
                    .disabled(!boost.supported && !boost.enabled)
            }
            if boost.enabled {
                HStack(spacing: 8) {
                    Image(systemName: "sun.min")
                    Slider(value: Binding(get: { boost.strength }, set: { boost.setStrength($0) }), in: 0.1...1)
                        .controlSize(.mini)
                        .tint(ExtraBrightness.tint)
                    Image(systemName: "sun.max.fill")
                    Text(Self.times(1 + (ExtraBrightness.maxBoost - 1) * boost.strength, locale: t.locale))
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .frame(width: 30, alignment: .trailing)
                }
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private var brightnessDetail: String {
        let boost = ExtraBrightness.shared
        if !boost.supported { return t(.brightnessUnsupported) }
        guard boost.enabled else { return t(.brightnessOff) }
        guard boost.appliedBoost > 1.005 else { return t(.brightnessStarting) }
        return t(boost.heldAtCeiling ? .brightnessHeld : .brightnessNow, Self.times(boost.appliedBoost, locale: t.locale, sign: false))
    }

    /// Ping guard: AWDL (the AirDrop / AirPlay radio) off, against Wi-Fi lag spikes while cloud gaming.
    private var awdlRow: some View {
        let guardian = AWDLGuard.shared
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(t(.awdlTitle)).font(.system(size: 12))
                Text(awdlDetail)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(2)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { guardian.enabled }, set: { guardian.setEnabled($0) }))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
                .disabled((!guardian.supported && !guardian.enabled) || guardian.installing)
        }
    }

    private var awdlDetail: String {
        let guardian = AWDLGuard.shared
        if !guardian.supported && !guardian.enabled { return t(.awdlUnsupported) }
        if guardian.installing { return t(.awdlStarting) }
        guard guardian.enabled else { return t(guardian.installFailed ? .awdlFailed : .awdlOff) }
        return t(guardian.blocked ? .awdlActive : .awdlStarting)
    }

    private var updatesRow: some View {
        let updater = AppUpdater.shared
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Updates").font(.system(size: 12))
                    Text("v\(updater.currentVersion) · \(updateDetail(updater))")
                        .font(.system(size: 10))
                        .foregroundStyle(updateDetailColor(updater))
                        .lineLimit(2)
                }
                Spacer()
                updateActionButton(updater)
            }
            toggleRow("Automatic updates", isOn: updater.autoUpdate) {
                updater.setAutoUpdate($0)
            }
        }
    }

    @ViewBuilder
    private func updateActionButton(_ updater: AppUpdater) -> some View {
        switch updater.status {
        case .checking, .downloading, .installing:
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.75)
                Text(updater.status == .checking ? "Checking…" : updater.status == .downloading ? "Downloading…" : "Installing…")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(.white.opacity(0.06), in: Capsule())
        case .available(let manifest), .readyToInstall(let manifest, _):
            Button {
                Task { await updater.installPending() }
            } label: {
                Text("Install v\(manifest.version)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .frame(height: 22)
                    .background(UsageLevel.calm.color, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        default:
            Button {
                Task { await updater.check(userInitiated: true) }
            } label: {
                Text("Check")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 22)
                    .background(.white.opacity(0.06), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!updater.isConfigured)
        }
    }

    private func updateDetail(_ updater: AppUpdater) -> String {
        if !updater.isConfigured { return "Not configured" }
        switch updater.status {
        case .idle:
            if let last = updater.lastChecked {
                return "Checked \(AgeText.phrase(from: last, to: .now, t: t))"
            }
            return updater.autoUpdate ? "Auto-check on" : "Manual check"
        case .checking: return "Checking GitHub Releases…"
        case .upToDate: return "Up to date"
        case .available(let manifest): return "v\(manifest.version) available"
        case .downloading: return "Downloading & verifying…"
        case .readyToInstall(let manifest, _): return "v\(manifest.version) verified & ready"
        case .installing: return "Replacing & relaunching…"
        case .failed(let message): return message
        }
    }

    private func updateDetailColor(_ updater: AppUpdater) -> Color {
        switch updater.status {
        case .available, .readyToInstall: UsageLevel.calm.color
        case .failed: .orange
        default: .white.opacity(0.5)
        }
    }

    /// "1.6×" in the interface's language (decimal comma in French and German).
    private static func times(_ value: Double, locale: Locale, sign: Bool = true) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(locale)) + (sign ? "×" : "")
    }

    /// Claude Code's sign-in — what the live usage numbers rely on: how long it is valid, and a button to redo it.
    private var signInRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Claude Code sign-in").font(.system(size: 12))
                Text(signInDetail)
                    .font(.system(size: 10))
                    .foregroundStyle(usage.needsSignIn ? Color.orange : .white.opacity(0.5))
            }
            Spacer()
            Button {
                Task { await usage.signIn() }
            } label: {
                Text(usage.isSigningIn ? "Waiting…" : usage.needsSignIn ? "Sign in" : "Sign in again")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(usage.isSigningIn ? 0.5 : 1))
                    .padding(.horizontal, 10)
                    .frame(height: 22)
                    .background(.white.opacity(usage.needsSignIn ? 0.18 : 0.06), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(usage.isSigningIn)
        }
        .frame(height: 30)
    }

    private var signInDetail: String {
        if usage.isSigningIn { return "Approve in your browser…" }
        if usage.needsSignIn { return "Signed out — usage can't be refreshed" }
        if usage.usingPass { return "Signed out — the year pass is covering (updates every 10 min)" }
        guard let end = usage.signInExpiresAt else { return "Signed in" }
        return "Valid until \(end.formatted(.dateTime.day().month(.wide))) · renews its 8-hour token by itself"
    }

    /// Clawdio's year-long pass: what keeps the numbers coming when the sign-in above has ended.
    private var passRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Year pass").font(.system(size: 12))
                Text(passDetail)
                    .font(.system(size: 10))
                    .foregroundStyle(usage.passAccountIssue != nil && !usage.isCreatingPass ? Color.orange : .white.opacity(0.5))
                    .lineLimit(2)
            }
            Spacer()
            Button {
                Task { await usage.setUpYearPass() }
            } label: {
                Text(usage.isCreatingPass ? "Waiting…" : usage.yearPassExpiresAt == nil ? "Set up" : "Renew")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(usage.isCreatingPass ? 0.5 : 1))
                    .padding(.horizontal, 10)
                    .frame(height: 22)
                    .background(.white.opacity(0.06), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(usage.isCreatingPass)
        }
        .frame(height: 30)
    }

    private var passDetail: String {
        if usage.isCreatingPass { return "Approve in your browser…" }
        guard let end = usage.yearPassExpiresAt else { return "Not set up — without it, a sign-in about once a month" }
        if let issue = usage.passAccountIssue { return issue }
        return "Active until \(end.formatted(.dateTime.day().month(.wide).year())) · takes over if the sign-in ends"
    }

    /// Which agents Ditto follows, any of them (their sessions in the notch, their limits in the panel): Claude Code,
    /// Codex, Antigravity. Tapping one turns it on or off; the last one left stays on.
    private var agentsRow: some View {
        let agents = settings.agents
        let options: [(label: String, on: Bool, flip: (inout AgentChoice) -> Void)] = [
            ("Claude", agents.claude, { $0.claude.toggle() }),
            ("Codex", agents.codex, { $0.codex.toggle() }),
            ("Antigravity", agents.antigravity, { $0.antigravity.toggle() }),
        ]
        return HStack {
            Text(t(.agentsTitle)).font(.system(size: 12))
            Spacer()
            HStack(spacing: 4) {
                ForEach(options.indices, id: \.self) { index in
                    let option = options[index]
                    chip(option.label, selected: option.on) {
                        var next = agents
                        option.flip(&next)
                        if next.count > 0 { settings.setAgents(next) }
                    }
                }
            }
        }
        .frame(height: 24)
    }

    /// Which limits the notch's bars show: one or two of Claude's 5 hours and 7 days, Codex's windows, and Gemini's windows.
    private var limitStyleRow: some View {
        HStack {
            Text(t(.limitsTitle)).font(.system(size: 12))
            Spacer()
            HStack(spacing: 4) {
                ForEach(LimitStyle.allCases) { style in
                    chip(style == .rings ? t(.limitsRings) : t(.limitsBars), selected: settings.limitStyle == style) {
                        settings.setLimitStyle(style)
                    }
                }
            }
        }
        .frame(height: 24)
    }

    /// Rings: which window the number and the outer ring show, 5 hours or the week; the other is the thin ring inside.
    /// Every agent followed has its ring, so there is no bar to choose.
    private var ringLeadRow: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack {
                Text(t(.ringLeadTitle)).font(.system(size: 12))
                Spacer()
                HStack(spacing: 4) {
                    ForEach(RingLead.allCases) { lead in
                        chip(lead == .short ? "5h" : t(.quotaWeekly), selected: settings.ringLead == lead) {
                            settings.setRingLead(lead)
                        }
                    }
                }
            }
            .frame(height: 24)
            if settings.agents.codex, usage.codexRows.isEmpty { codexNoReading }
        }
    }

    private var codexNoReading: some View {
        Text(t(.codexNoReading))
            .font(.system(size: 10))
            .foregroundStyle(.white.opacity(0.45))
    }

    private var notchBarRow: some View {
        let codex = usage.codexRows
        let ag = usage.antigravityNotchRows
        let options: [(id: String, label: String)] = (settings.agents.claude ? [("session", "Claude 5h"), ("weekly", "Claude 7d")] : [])
            + codex.map { ($0.id, "Codex " + CodexLimits.shortLabel(ofRow: $0.id)) }
            + ag.map { ($0.id, "Gem " + AntigravityLimits.shortWindowLabel($0.title)) }
        let order = options.map(\.id)
        let picked = UsageModel.notchBarIDs(settings.notchBar).filter(order.contains)
        // Nothing usable chosen (e.g. Codex's window while only Claude is followed): what the notch shows first.
        let selected = picked.isEmpty ? usage.notchBars(choice: settings.notchBar).prefix(1).map(\.id) : picked
        func toggle(_ id: String) {
            var next = selected
            if let index = next.firstIndex(of: id) {
                guard next.count > 1 else { return }
                next.remove(at: index)
            } else {
                if next.count >= 2 { next.removeLast() }
                next.append(id)
            }
            settings.setNotchBar(next.sorted { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }.joined(separator: ","))
        }
        let firstRow = Array(options.prefix(4))
        let secondRow = Array(options.dropFirst(4))
        return VStack(alignment: .trailing, spacing: 4) {
            HStack {
                Text(t(.notchBarTitle)).font(.system(size: 12))
                Spacer()
                HStack(spacing: 4) {
                    ForEach(firstRow, id: \.id) { option in
                        chip(option.label, selected: selected.contains(option.id)) { toggle(option.id) }
                    }
                }
            }
            .frame(height: 24)
            if !secondRow.isEmpty {
                HStack(spacing: 4) {
                    ForEach(secondRow, id: \.id) { option in
                        chip(option.label, selected: selected.contains(option.id)) { toggle(option.id) }
                    }
                }
            }
            if settings.agents.codex, codex.isEmpty { codexNoReading }
        }
    }

    /// How the pill appears when Ditto starts: the burst (island, dust, rings) or the mascot pushing the walls open.
    private var launchRow: some View {
        HStack {
            Text(t(.launchTitle)).font(.system(size: 12))
            Spacer()
            HStack(spacing: 4) {
                ForEach(LaunchStyle.allCases) { style in
                    chip(style == .burst ? t(.launchBurst) : t(.launchPush), selected: settings.launchStyle == style) {
                        settings.setLaunchStyle(style)
                    }
                }
            }
        }
        .frame(height: 24)
    }

    /// A choice among a few, as the rows below draw them.
    private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.white.opacity(selected ? 1 : 0.5))
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(.white.opacity(selected ? 0.18 : 0.06), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(selected ? 0.45 : 0), lineWidth: 1))
            .contentShape(Capsule())
            .onTapGesture { withAnimation(.snappy(duration: 0.25)) { action() } }
    }

    /// Which side of the notch Clawd sits on; the limits take the other. "Right" is the original layout.
    private var sideRow: some View {
        HStack {
            Text("Clawd position").font(.system(size: 12))
            Spacer()
            HStack(spacing: 4) {
                ForEach(ClawdSide.allCases) { option in
                    let selected = settings.clawdSide == option
                    Text(option == .left ? "Left · limits right" : "Right · limits left")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(selected ? 1 : 0.5))
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(.white.opacity(selected ? 0.18 : 0.06), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(selected ? 0.45 : 0), lineWidth: 1))
                        .contentShape(Capsule())
                        .onTapGesture { withAnimation(.snappy(duration: 0.25)) { settings.setClawdSide(option) } }
                }
            }
        }
        .frame(height: 24)
    }

    /// Fond du popup : verre liquide ou noir plein (comme le notch).
    private var styleRow: some View {
        HStack {
            Text(t(.popupStyle)).font(.system(size: 12))
            Spacer()
            HStack(spacing: 4) {
                ForEach(PopupStyle.allCases) { option in
                    let selected = settings.popupStyle == option
                    Text(option == .glass ? t(.styleGlass) : t(.styleBlack))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(selected ? 1 : 0.5))
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(.white.opacity(selected ? 0.18 : 0.06), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(selected ? 0.45 : 0), lineWidth: 1))
                        .contentShape(Capsule())
                        .onTapGesture { withAnimation(.snappy(duration: 0.25)) { settings.setPopupStyle(option) } }
                }
            }
        }
        .frame(height: 24)
    }

    /// Survol du notch : Fixe (rien ne bouge) / Léger / Bouncy.
    private var hoverRow: some View {
        HStack {
            Text(t(.hoverStyle)).font(.system(size: 12))
            Spacer()
            HStack(spacing: 4) {
                ForEach(HoverStyle.allCases) { option in
                    let selected = settings.hoverStyle == option
                    Text(option == .off ? t(.hoverOff) : option == .subtle ? t(.hoverSubtle) : t(.hoverBouncy))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(selected ? 1 : 0.5))
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(.white.opacity(selected ? 0.18 : 0.06), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(selected ? 0.45 : 0), lineWidth: 1))
                        .contentShape(Capsule())
                        .onTapGesture { withAnimation(.snappy(duration: 0.25)) { settings.setHoverStyle(option) } }
                }
            }
        }
        .frame(height: 24)
    }

    #if DEBUG
    /// Compact Ditto card showcasing the live Extra Brightness & Ping Guard controls plus the quick-toggle footer bar.
    var extrasShowcase: some View {
        let boost = ExtraBrightness.shared
        let guardian = AWDLGuard.shared
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t(.brightnessToggle)).font(.system(size: 12))
                            Text(brightnessDetail)
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.5))
                                .lineLimit(2)
                        }
                        Spacer()
                        snapshotSwitch(isOn: boost.enabled, tint: ExtraBrightness.tint)
                    }
                    if boost.enabled {
                        HStack(spacing: 8) {
                            Image(systemName: "sun.min")
                            snapshotSlider(fraction: CGFloat((boost.strength - 0.1) / 0.9), tint: ExtraBrightness.tint)
                            Image(systemName: "sun.max.fill")
                            Text(Self.times(1 + (ExtraBrightness.maxBoost - 1) * boost.strength, locale: t.locale))
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .frame(width: 30, alignment: .trailing)
                        }
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.6))
                    }
                }

                Rectangle().fill(.white.opacity(0.08)).frame(height: 1)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t(.awdlTitle)).font(.system(size: 12))
                        Text(awdlDetail)
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(2)
                    }
                    Spacer()
                    snapshotSwitch(isOn: guardian.enabled, tint: AWDLGuard.tint)
                }
            }
            .padding(14)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(.white.opacity(0.10), lineWidth: 1)
            )

            HStack(spacing: 4) {
                Text("Max · updated just now")
                Spacer()
                TomatoIcon(color: .white.opacity(0.45))
                    .frame(width: 11, height: 11)
                    .frame(width: 20, height: 18)
                Image(systemName: boost.enabled ? "sun.max.fill" : "sun.max")
                    .foregroundStyle(boost.enabled ? AnyShapeStyle(ExtraBrightness.tint) : AnyShapeStyle(.white.opacity(0.45)))
                    .frame(width: 20, height: 18)
                Image(systemName: guardian.enabled ? "gamecontroller.fill" : "gamecontroller")
                    .foregroundStyle(guardian.enabled ? AnyShapeStyle(AWDLGuard.tint) : AnyShapeStyle(.white.opacity(0.45)))
                    .frame(width: 20, height: 18)
                Image(systemName: "speaker.wave.2.fill")
                    .frame(width: 20, height: 18)
                Text(t(.quit))
                    .padding(.leading, 4)
            }
            .font(.system(size: 10))
            .foregroundStyle(.white.opacity(0.45))
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, ExpandedLayout.horizontalPadding)
        .padding(.vertical, 18)
        .frame(width: NotchGeometry.expandedWidth)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.white.opacity(0.12), lineWidth: 1)
        )
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    private func snapshotSwitch(isOn: Bool, tint: Color) -> some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? tint : .white.opacity(0.18))
            Circle()
                .fill(.white)
                .frame(width: 12, height: 12)
                .padding(2)
        }
        .frame(width: 28, height: 16)
    }

    private func snapshotSlider(fraction: CGFloat, tint: Color) -> some View {
        let clamped = max(0, min(1, fraction))
        return GeometryReader { geo in
            let travel = max(0, geo.size.width - 12)
            let fillWidth = max(4, 6 + travel * clamped)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.16))
                    .frame(height: 4)
                Capsule()
                    .fill(tint)
                    .frame(width: fillWidth, height: 4)
                Circle()
                    .fill(.white)
                    .frame(width: 12, height: 12)
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                    .offset(x: travel * clamped)
            }
            .frame(height: geo.size.height)
        }
        .frame(height: 14)
    }
    #endif
}
