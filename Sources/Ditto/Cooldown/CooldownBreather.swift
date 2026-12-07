import AppKit
import SwiftUI

/// The breather before a group's session starts, after one sec (Grüning et al., PNAS 2023: a 10 s delay, the count of
/// tries, then a choice to dismiss or continue): the screens dim, a quote centre stage and how often the group was
/// opened today, then "Not now" or "Open for N min".
/// "Open" fills up as the wait passes and only then works. Return and Esc are "Not now". The panels don't activate
/// Ditto, so the app being opened stays in front underneath.
@MainActor
enum CooldownBreather {
    private static var panels: [NSPanel] = []
    private static var answer: ((Bool) -> Void)?

    static var isShowing: Bool { !panels.isEmpty }

    /// `seconds`: this breather's length. `answer(true)` opens, `answer(false)` lets go; it's called once.
    static func show(group: CooldownGroup, title: String, icon: NSImage?, tries: Int, seconds: Int,
                     answer: @escaping (_ open: Bool) -> Void) {
        dismiss()
        self.answer = answer
        let main = NSScreen.main ?? NSScreen.screens[0]
        for screen in NSScreen.screens {
            let view = screen == main ? BreatherView(group: group, title: title, icon: icon, tries: tries, seconds: seconds,
                                                     quote: CooldownQuotes.next(), answer: finish) : nil
            let panel = makePanel(for: screen, showing: view)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            if screen == main { panel.makeKey() }
            NSAnimationContext.runAnimationGroup { $0.duration = 0.3; panel.animator().alphaValue = 1 }
            panels.append(panel)
        }
    }

    /// A borderless panel covering `screen` with the blurred backdrop, and the breather on it when given one.
    private static func makePanel(for screen: NSScreen, showing view: BreatherView?) -> NSPanel {
        let panel = BreatherPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        // Screen-sized from the start: subviews grow by however much their superview grows, so a backdrop that
        // started empty would stretch the breather to twice the screen and push it off into a corner.
        let backdrop = NSVisualEffectView(frame: NSRect(origin: .zero, size: screen.frame.size))
        backdrop.material = .fullScreenUI
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.appearance = NSAppearance(named: .darkAqua)
        if let view {
            let host = NSHostingView(rootView: view)
            host.sizingOptions = [] // the panel decides the size, not the breather's content
            host.frame = backdrop.bounds
            host.autoresizingMask = [.width, .height]
            backdrop.addSubview(host)
        }
        panel.contentView = backdrop
        panel.setFrame(screen.frame, display: false)
        return panel
    }

    /// Takes the breather away as "Not now", e.g. when another app came to the front.
    static func cancel() {
        finish(false)
    }

    private static func finish(_ open: Bool) {
        let answer = self.answer
        dismiss()
        answer?(open)
    }

    private static func dismiss() {
        answer = nil
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }
}

/// Borderless panels take the keyboard only when they say so.
private final class BreatherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct BreatherView: View {
    let group: CooldownGroup
    let title: String
    let icon: NSImage?
    let tries: Int
    let seconds: Int
    let quote: CooldownQuote
    let answer: (Bool) -> Void

    var body: some View {
        let accent = CooldownPalette.onDark(group.colorSlot)
        ZStack {
            // A faint glow of the group's colour behind the quote; everything else stays neutral.
            RadialGradient(colors: [accent.opacity(0.16), .clear], center: .center, startRadius: 0, endRadius: 560)
            // The quote, centre stage.
            VStack(spacing: 0) {
                Text("\u{201C}").font(.system(size: 96, design: .serif)).foregroundStyle(.white.opacity(0.3)).frame(height: 64)
                Text(quote.text)
                    .font(.system(size: 34, design: .serif)).italic()
                    .lineSpacing(6)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 760)
                    .fixedSize(horizontal: false, vertical: true)
                Text(quote.author.uppercased())
                    .font(.system(size: 13, weight: .medium)).tracking(2.5)
                    .foregroundStyle(.secondary)
                    .padding(.top, 26)
            }
            .padding(.horizontal, 60)
            VStack(spacing: 0) {
                header
                Spacer()
                Button { answer(false) } label: {
                    Text("Not now").font(.system(size: 16, weight: .semibold)).foregroundStyle(.black)
                        .frame(width: 320, height: 48).background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                OpenButton(label: "Open for \(CooldownFormat.duration(group.sessionSeconds))", seconds: seconds) { answer(true) }
                    .padding(.top, 12)
                // Esc is "Not now" too.
                Button("") { answer(false) }.keyboardShortcut(.cancelAction).opacity(0).frame(width: 0, height: 0)
            }
            .padding(.top, 64)
            .padding(.bottom, 72)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Who's being opened, and how often today.
    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                if let icon {
                    Image(nsImage: icon).resizable().frame(width: 28, height: 28)
                } else {
                    Image(systemName: "globe").font(.system(size: 20, weight: .light))
                }
                Text(title).font(.system(size: 17, weight: .semibold))
            }
            if tries > 0 {
                Text("\(ordinal(tries)) time today").font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
    }
}

/// The way in: a quiet glass pill that fills with a soft silver as the wait passes, counting down, and only then
/// opens; its outline and text brighten when it's ready.
private struct OpenButton: View {
    let label: String
    let seconds: Int
    let action: () -> Void

    @State private var fill = 0.0
    @State private var remaining: Int?

    var body: some View {
        let left = remaining ?? seconds
        let ready = left == 0
        Button(action: action) {
            HStack(spacing: 8) {
                Text(ready ? label : "Open in \(left) s")
                if ready { Image(systemName: "arrow.right") }
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(ready ? Color.white : Color.white.opacity(0.55))
            .frame(width: 320, height: 48)
            .background(alignment: .leading) {
                GeometryReader { geo in
                    Rectangle().fill(Color.white.opacity(0.12)).frame(width: geo.size.width * fill)
                }
            }
            .background(Color.white.opacity(0.06))
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(ready ? 0.6 : 0.2), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!ready)
        .task {
            withAnimation(.linear(duration: Double(seconds))) { fill = 1 }
            for left in stride(from: seconds, to: 0, by: -1) {
                remaining = left
                try? await Task.sleep(for: .seconds(1))
            }
            withAnimation(.easeOut(duration: 0.3)) { remaining = 0 }
        }
    }
}

extension CooldownBreather {
    /// For `--cooldown-selftest`: builds the main screen's panel without showing it. Nil when the breather fills the
    /// screen exactly, otherwise where it ended up.
    static func layoutProblem() -> String? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return "no screen" }
        let view = BreatherView(group: CooldownGroup(id: "s", name: "S", colorSlot: 0), title: "S", icon: nil, tries: 1,
                                seconds: 10, quote: CooldownQuotes.all[0]) { _ in }
        let panel = makePanel(for: screen, showing: view)
        guard let backdrop = panel.contentView, let host = backdrop.subviews.first else { return "no breather in the panel" }
        backdrop.layoutSubtreeIfNeeded()
        if panel.frame != screen.frame { return "panel \(panel.frame) on screen \(screen.frame)" }
        if host.frame != backdrop.bounds || backdrop.bounds.size != screen.frame.size {
            return "breather \(host.frame) in backdrop \(backdrop.bounds) on screen \(screen.frame)"
        }
        return nil
    }
}

#if DEBUG
extension CooldownBreather {
    /// `Clawdio --cooldown-breather <png>`: the breather as it starts, on a dark background instead of the blurred
    /// screens, to look at (nothing is shown or recorded).
    static func snapshot(to path: String) -> Bool {
        var group = CooldownGroup(id: "s", name: "YouTube", colorSlot: 1)
        group.sessionSeconds = 900
        let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Music.app")
        let view = BreatherView(group: group, title: "YouTube", icon: icon, tries: 3, seconds: 10,
                                quote: CooldownQuotes.all[0]) { _ in }
            .frame(width: 1440, height: 900)
            .background(Color(white: 0.1))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage,
              let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file)
    }
}
#endif

/// "1st", "2nd", "3rd", "4th", … "11th", "21st".
private func ordinal(_ n: Int) -> String {
    let suffix = (11...13).contains(n % 100) ? "th" : [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th"
    return "\(n)\(suffix)"
}
