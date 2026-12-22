import SwiftUI

enum PomodoroColors {
    static let breakGreen = Color(red: 0.30, green: 0.82, blue: 0.56)
    static let pausedAmber = Color(red: 1.0, green: 0.72, blue: 0.30)

    static func tint(for phase: PomodoroPhase, isPaused: Bool) -> Color {
        if isPaused { return pausedAmber }
        switch phase {
        case .breakTime: return breakGreen
        case .idle, .focus: return .white
        }
    }
}

/// Clean vector tomato silhouette matching Promethee's header & tray glyph.
struct TomatoIcon: View {
    var color: Color = .white

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height

            // Rounded tomato body
            let bodyRect = CGRect(x: w * 0.10, y: h * 0.24, width: w * 0.80, height: h * 0.68)
            let bodyPath = Path(roundedRect: bodyRect, cornerSize: CGSize(width: w * 0.38, height: h * 0.32))
            context.fill(bodyPath, with: .color(color))

            // Subtle calyx / stem on top
            var stem = Path()
            stem.move(to: CGPoint(x: w * 0.50, y: h * 0.28))
            stem.addLine(to: CGPoint(x: w * 0.50, y: h * 0.08))
            stem.move(to: CGPoint(x: w * 0.50, y: h * 0.24))
            stem.addQuadCurve(to: CGPoint(x: w * 0.28, y: h * 0.18), control: CGPoint(x: w * 0.38, y: h * 0.14))
            stem.move(to: CGPoint(x: w * 0.50, y: h * 0.24))
            stem.addQuadCurve(to: CGPoint(x: w * 0.72, y: h * 0.18), control: CGPoint(x: w * 0.62, y: h * 0.14))
            context.stroke(
                stem,
                with: .color(color),
                style: StrokeStyle(lineWidth: max(1.1, w * 0.10), lineCap: .round, lineJoin: .round)
            )
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Promethee-style Pomodoro timer page inside the expanded notch panel.
struct PomodoroPage: View {
    let store: PomodoroStore
    @State private var showPresetMenu: Bool
    @State private var showSettings = false

    init(store: PomodoroStore, initialShowPresetMenu: Bool = false) {
        self.store = store
        _showPresetMenu = State(initialValue: initialShowPresetMenu)
    }

    var body: some View {
        Group {
            if showSettings {
                settingsView
                    .transition(.opacity)
            } else {
                mainTimerView
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.22), value: showSettings)
    }

    // MARK: - Main Timer View

    private var mainTimerView: some View {
        let now = store.now
        let remaining = store.remainingSeconds(at: now)
        let parts = PomodoroFormat.parts(seconds: remaining)
        let accent = PomodoroColors.tint(for: store.phase, isPaused: store.isPaused)

        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                headerRow(accent: accent)
                Spacer().frame(height: 12)
                heroTimerRow(minutes: parts.minutes, seconds: parts.seconds)
                Spacer().frame(height: 12)
                progressSection(now: now, accent: accent)
                Spacer(minLength: 10)
                todayStrip
            }

            if showPresetMenu {
                Color.black.opacity(0.001)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.snappy(duration: 0.18)) { showPresetMenu = false }
                    }

                presetDropdown
                    .padding(.top, 30)
                    .transition(.scale(scale: 0.94, anchor: .topLeading).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.18), value: showPresetMenu)
    }

    private func headerRow(accent: Color) -> some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.snappy(duration: 0.18)) { showPresetMenu.toggle() }
            } label: {
                HStack(spacing: 6) {
                    TomatoIcon(color: store.isActive ? accent : .white.opacity(0.88))
                        .frame(width: 13, height: 13)
                    Text(store.headerLabel)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .rotationEffect(.degrees(showPresetMenu ? 180 : 0))
                }
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(.white.opacity(0.10), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            Button {
                showPresetMenu = false
                withAnimation(.snappy(duration: 0.22)) { showSettings = true }
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .background(.white.opacity(0.09), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.06), lineWidth: 0.5))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Pomodoro settings")
        }
        .frame(height: 26)
    }

    private func heroTimerRow(minutes: Int, seconds: Int) -> some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(String(format: "%02d", minutes))
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .foregroundStyle(store.isActive ? .white : .white.opacity(0.88))
                Text(String(format: ":%02d", seconds))
                    .font(.system(size: 24, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.42))
            }
            .monospacedDigit()
            .contentTransition(.numericText())

            Spacer(minLength: 8)

            if store.isActive {
                HStack(spacing: 8) {
                    Button {
                        store.togglePause()
                    } label: {
                        Image(systemName: store.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(store.isPaused ? .black : .white)
                            .frame(width: 36, height: 36)
                            .background(store.isPaused ? Color.white : Color.white.opacity(0.13), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(store.isPaused ? "Resume" : "Pause")

                    Button {
                        store.stop()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("Stop")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(.white.opacity(0.13), in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Button {
                    store.start()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 10.5, weight: .bold))
                        Text("Start")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 18)
                    .frame(height: 36)
                    .background(.white, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 54)
    }

    private func progressSection(now: Date, accent: Color) -> some View {
        let progress = store.phaseProgress(at: now)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(store.progressCaption)
                Spacer(minLength: 8)
                Text(store.nextTransitionLabel(at: now))
                    .monospacedDigit()
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.50))
            .lineLimit(1)

            HStack(spacing: 6) {
                ForEach(0..<store.totalRounds, id: \.self) { index in
                    segment(index: index, progress: progress, accent: accent)
                }
            }
            .frame(height: 6)
        }
    }

    private func segment(index: Int, progress: Double, accent: Color) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let mark = store.mark(ofRound: index + 1)

            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                if mark == .done {
                    Capsule().fill(.white)
                } else if mark == .active {
                    let fillWidth = max(4, width * max(0.05, progress))
                    Capsule()
                        .fill(store.isPaused ? PomodoroColors.pausedAmber.opacity(0.85) : accent)
                        .frame(width: min(width, fillWidth))
                }
            }
        }
        .frame(height: 6)
    }

    private var todayStrip: some View {
        HStack(spacing: 8) {
            if store.phase == .breakTime {
                Circle()
                    .fill(PomodoroColors.breakGreen)
                    .frame(width: 6, height: 6)
                Text("Break · Step away, no phone")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.78))
            } else {
                HStack(spacing: 5) {
                    Text("Today")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.76))
                    Text("·")
                        .foregroundStyle(.white.opacity(0.35))
                    Text("\(store.todayCompletedRounds) round\(store.todayCompletedRounds == 1 ? "" : "s")")
                        .foregroundStyle(.white.opacity(0.50))
                    if store.todayFocusedSeconds >= 60 {
                        Text("·")
                            .foregroundStyle(.white.opacity(0.35))
                        Text("\(PomodoroFormat.focusedSummary(store.todayFocusedSeconds)) focused")
                            .foregroundStyle(.white.opacity(0.50))
                    }
                }
                .font(.system(size: 11).monospacedDigit())
            }

            Spacer(minLength: 6)

            if store.isActive {
                Button {
                    store.skipPhase()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 9))
                        Text("Skip")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.08), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    // MARK: - Preset Dropdown Overlay

    private var presetDropdown: some View {
        VStack(alignment: .leading, spacing: 2) {
            dropdownRow(
                title: "Off",
                checked: !store.isActive
            ) {
                store.stop()
                showPresetMenu = false
            }

            dropdownRow(
                title: PomodoroPreset.standard25.title,
                checked: store.isActive && store.preset == .standard25
            ) {
                store.selectPreset(.standard25)
                showPresetMenu = false
            }

            dropdownRow(
                title: PomodoroPreset.deep50.title,
                checked: store.isActive && store.preset == .deep50
            ) {
                store.selectPreset(.deep50)
                showPresetMenu = false
            }

            Rectangle()
                .fill(.white.opacity(0.10))
                .frame(height: 0.5)
                .padding(.vertical, 3)

            dropdownRow(
                title: PomodoroPreset.custom.title,
                trailing: "\(store.customFocusMinutes)/\(store.customBreakMinutes)",
                checked: store.isActive && store.preset == .custom
            ) {
                showPresetMenu = false
                withAnimation(.snappy(duration: 0.22)) { showSettings = true }
            }
        }
        .padding(6)
        .frame(width: 222)
        .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
    }

    private func dropdownRow(
        title: String,
        trailing: String? = nil,
        checked: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11.5, weight: checked ? .semibold : .regular))
                    .foregroundStyle(.white.opacity(checked ? 0.96 : 0.80))
                Spacer(minLength: 6)
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.42))
                }
                if checked {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(checked ? .white.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Inline Settings / Customizer View

    private var settingsView: some View {
        ScrollIfLive {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("Pomodoro settings")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                    Spacer(minLength: 0)
                    if store.preset == .custom && !store.isActive {
                        Button {
                            store.start()
                            withAnimation(.snappy(duration: 0.22)) { showSettings = false }
                        } label: {
                            Text("Start \(store.customFocusMinutes)/\(store.customBreakMinutes)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 11)
                                .frame(height: 24)
                                .background(.white, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        withAnimation(.snappy(duration: 0.22)) { showSettings = false }
                    } label: {
                        Text("Done")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 24)
                            .background(.white.opacity(0.14), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .frame(height: 26)

                VStack(spacing: 0) {
                    stepperRow(
                        label: "Focus",
                        value: "\(store.customFocusMinutes) min",
                        canDecrement: store.customFocusMinutes > 1,
                        canIncrement: store.customFocusMinutes < 180,
                        onDecrement: {
                            let step = store.customFocusMinutes <= 10 ? 1 : 5
                            store.updateCustom(
                                focusMinutes: store.customFocusMinutes - step,
                                breakMinutes: store.customBreakMinutes,
                                totalRounds: store.totalRounds
                            )
                        },
                        onIncrement: {
                            let step = store.customFocusMinutes < 10 ? 1 : 5
                            store.updateCustom(
                                focusMinutes: store.customFocusMinutes + step,
                                breakMinutes: store.customBreakMinutes,
                                totalRounds: store.totalRounds
                            )
                        }
                    )
                    dividerLine
                    stepperRow(
                        label: "Break",
                        value: "\(store.customBreakMinutes) min",
                        canDecrement: store.customBreakMinutes > 1,
                        canIncrement: store.customBreakMinutes < 60,
                        onDecrement: {
                            let step = store.customBreakMinutes <= 15 ? 1 : 5
                            store.updateCustom(
                                focusMinutes: store.customFocusMinutes,
                                breakMinutes: store.customBreakMinutes - step,
                                totalRounds: store.totalRounds
                            )
                        },
                        onIncrement: {
                            let step = store.customBreakMinutes < 15 ? 1 : 5
                            store.updateCustom(
                                focusMinutes: store.customFocusMinutes,
                                breakMinutes: store.customBreakMinutes + step,
                                totalRounds: store.totalRounds
                            )
                        }
                    )
                    dividerLine
                    stepperRow(
                        label: "Rounds",
                        value: "\(store.totalRounds)",
                        canDecrement: store.totalRounds > 1,
                        canIncrement: store.totalRounds < 8,
                        onDecrement: { store.setTotalRounds(store.totalRounds - 1) },
                        onIncrement: { store.setTotalRounds(store.totalRounds + 1) }
                    )
                }
                .padding(.horizontal, 12)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(spacing: 0) {
                    toggleRow("Auto-start next phase", isOn: store.autoStartNext) {
                        store.setAutoStartNext($0)
                    }
                    dividerLine
                    toggleRow("Chime on phase end", isOn: store.soundEnabled) {
                        store.setSoundEnabled($0)
                    }
                }
                .padding(.horizontal, 12)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
        }
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(.white.opacity(0.08))
            .frame(height: 0.5)
    }

    private func stepperRow(
        label: String,
        value: String,
        canDecrement: Bool,
        canIncrement: Bool,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                stepButton("minus", enabled: canDecrement, action: onDecrement)
                Text(value)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(minWidth: 48, alignment: .center)
                stepButton("plus", enabled: canIncrement, action: onIncrement)
            }
        }
        .frame(height: 32)
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.white.opacity(enabled ? 0.9 : 0.25))
                .frame(width: 22, height: 20)
                .background(.white.opacity(enabled ? 0.12 : 0.04), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func toggleRow(_ label: String, isOn: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
            Spacer()
            Toggle("", isOn: Binding(get: { isOn }, set: onChange))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
        .frame(height: 29)
    }
}

// MARK: - Collapsed Notch Wing & Hover Card

/// Compact 70pt wing row showing Promethee-style round dots + live MM:SS countdown in the collapsed notch pill.
struct PomodoroWingRow: View {
    let store: PomodoroStore
    let font: TimeFont
    /// Beside a usage ring (`RingWing`): the rounds over the countdown, in a narrow column.
    var stacked = false

    var body: some View {
        let tint = PomodoroColors.tint(for: store.phase, isPaused: store.isPaused)
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 3) {
                    rounds(tint)
                    clock(tint)
                }
                .frame(width: 37, alignment: .leading)
            } else {
                HStack(spacing: 3) {
                    rounds(tint).frame(width: 25, alignment: .leading)
                    clock(tint).frame(width: 42, alignment: .trailing)
                }
            }
        }
        .font(font.font(size: font == .minecraft ? 9 : stacked ? 11 : 10))
        .lineLimit(1)
        .fixedSize()
    }

    private func clock(_ tint: Color) -> some View {
        Text(PomodoroFormat.clock(store.remainingSeconds()))
            .foregroundStyle(store.phase == .focus && !store.isPaused ? .white.opacity(0.92) : tint)
            .monospacedDigit()
            .contentTransition(.numericText())
    }

    @ViewBuilder
    private func rounds(_ tint: Color) -> some View {
        if store.totalRounds <= 5 {
            HStack(spacing: 2) {
                ForEach(0..<store.totalRounds, id: \.self) { index in
                    wingDot(index: index, tint: tint)
                }
            }
        } else {
            HStack(spacing: 2) {
                TomatoIcon(color: tint.opacity(0.9))
                    .frame(width: 8, height: 8)
                Text("\(store.currentRound)/\(store.totalRounds)")
                    .font(.system(size: 8, weight: .semibold).monospacedDigit())
                    .foregroundStyle(tint.opacity(0.85))
            }
        }
    }

    @ViewBuilder
    private func wingDot(index: Int, tint: Color) -> some View {
        switch store.mark(ofRound: index + 1) {
        case .active:
            Capsule()
                .fill(tint)
                .frame(width: 7.5, height: 3.5)
        case .done:
            Capsule()
                .fill(.white.opacity(0.92))
                .frame(width: 3.5, height: 3.5)
        case .skipped, .upcoming:
            Capsule()
                .fill(.white.opacity(0.28))
                .frame(width: 3.5, height: 3.5)
        }
    }
}

/// Summary row inside the hover card under the pill when hovering while Pomodoro is active.
struct PomodoroHoverRow: View {
    let store: PomodoroStore

    var body: some View {
        let tint = PomodoroColors.tint(for: store.phase, isPaused: store.isPaused)
        HStack(spacing: 8) {
            TomatoIcon(color: tint)
                .frame(width: 13, height: 13)

            VStack(alignment: .leading, spacing: 1) {
                Text(store.headerLabel)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                Text("\(store.progressCaption) · \(store.nextTransitionLabel())")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .lineLimit(1)
            .truncationMode(.tail)

            Spacer(minLength: 6)

            Text(PomodoroFormat.clock(store.remainingSeconds()))
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(store.phase == .focus && !store.isPaused ? .white.opacity(0.88) : tint)
        }
    }
}
