import SwiftUI

// TARS (Interstellar): drawing and voice — a homage drawn from scratch for this personal build. Four brushed-metal
// slabs side by side with a polished band high up, and a small readout across the two inner ones. The inner pair is
// his torso (it carries the display); the outer two are his legs and arms, and slide up and down on their own like the
// real ones. Signature: the cartwheel — the outer slabs swing out into spokes, he rolls a full turn along the wing,
// holds a beat as a wheel, and rolls back. While a session waits for you the engine plays the signature every few
// seconds, so there it's a smaller move: he stands tall and raps the floor twice with his right slab.

struct TARSFigure: View {
    let s: MascotScene

    var body: some View {
        let p = s.pose
        // Continuous motion only while something is going on (the frame is frozen otherwise).
        let live = s.working || s.attention || s.walking || p.happy > 0.5 || p.special > 0.01
        TARSBody(s: s, t: live ? s.time : 0, special: p.special, collapse: p.collapse, facepalm: p.facepalm)
    }
}

/// One part (an outer slab, or the inner pair), relative to his centre: centre offset, half sizes, own angle (degrees).
private struct TARSPart {
    var x: CGFloat
    var y: CGFloat
    var halfW: CGFloat
    var halfH: CGFloat
    var angle: Double
}

/// TARS, redrawn at every in-between value of `special`, `collapse` and `facepalm` while they animate (`Animatable`):
/// the cartwheel really turns (and rolls on the floor), the fall really falls.
private struct TARSBody: View, Animatable {
    let s: MascotScene
    let t: Double
    var special: CGFloat
    var collapse: CGFloat
    var facepalm: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(special, AnimatablePair(collapse, facepalm)) }
        set {
            special = newValue.first
            collapse = newValue.second.first
            facepalm = newValue.second.second
        }
    }

    /// His slab size, the floor, and his centre (standing on the floor).
    static let slabW: CGFloat = 1.6
    static let slabH: CGFloat = 12
    static let floor: CGFloat = 14.4
    static let cx: CGFloat = 8
    static let cy: CGFloat = 8.4 // floor − slabH / 2
    /// Where the outer slabs hang from while walking (their shoulder hinge), relative to the centre.
    static let hinge: CGFloat = -4.8

    var body: some View {
        let u = s.unit, p = s.pose
        let c = castClamp(collapse), sp = castClamp(special)
        let lw = castClamp(p.look.width, -1, 1)
        // The signature: the cartwheel, or the knock while a session needs you (it comes round every few seconds).
        let wheel = s.attention ? 0 : sp
        let knock = s.attention ? sp : 0
        // The cartwheel: spokes out first, then one full turn and 2.2 units sideways (the other way when he faces
        // left), the lowest point kept on the floor; back the same way.
        let dir: CGFloat = lw < -0.2 ? -1 : 1
        let spokes = Self.ease(wheel / 0.3)
        let roll = Self.ease((wheel - 0.1) / 0.9)
        let spin = 360 * Double(roll * dir)
        // The meltdown: the slabs splay (up to 0.4), then he falls flat (outwards, to the left).
        let splay = castClamp(c / 0.4)
        let fall = castClamp((c - 0.25) / 0.75)
        let turn = spin - 90 * Double(fall)
        // Walking: the outer pair swings from the shoulders like legs, the torso swings back the other way; one swing
        // per bob of the engine's stride (0.3 s).
        let stride = s.walking ? sin(t * 2 * .pi / 0.6) : 0
        // Done: a little shuffle, slabs bobbing in turn.
        let shuffle = { (phase: Double) -> CGFloat in
            p.happy > 0.5 ? -0.6 * p.happy * CGFloat(max(0, sin(t * 2 * .pi * 1.5 + phase))) : 0
        }
        // Needs you: the right slab taps the floor; the knock lifts it higher, twice each way, sharp on the floor.
        let tap = s.attention ? -0.9 * CGFloat(max(0, sin(t * 2 * .pi * 1.7))) * (1 - castClamp(6 * knock)) : 0
        let rap = -1.5 * CGFloat(abs(sin(2 * .pi * Double(knock))))
        // The outer slabs: both swing the same way when walking, fan out opposite ways as spokes and as they splay.
        let outer = 1.5 * Self.slabW * (1 - spokes)
        let fan = 58 * Double(spokes) + 14 * Double(splay)
        let parts = [
            TARSPart(x: -outer, y: shuffle(0), halfW: Self.slabW / 2, halfH: Self.slabH / 2, angle: -13 * stride - fan),
            TARSPart(x: 0, y: shuffle(2.1) * 0.5, halfW: Self.slabW, halfH: Self.slabH / 2, angle: 6 * stride - 3 * Double(splay)),
            TARSPart(x: outer, y: shuffle(.pi) + tap + rap, halfW: Self.slabW / 2, halfH: Self.slabH / 2, angle: -13 * stride + fan),
        ]
        let ground = Self.groundFix(parts, turn: turn)
        // Needs you: he stands tall (taller still for the knock).
        let tall = 1 + 0.05 * p.alert + 0.035 * knock - 0.015 * p.sleepy
        // Turned (look, heading, sulk): the front narrows and a side face shows.
        let yaw = lw * (1 - spokes) * (1 - c)
        let lit = castClamp((0.78 + 0.22 * p.alert + 0.15 * p.happy) * (1 - 0.95 * p.sleepy) * (1 - 0.65 * facepalm), 0, 1)
            * (1 - castClamp(c * 1.6))
        ZStack(alignment: .topLeading) {
            if s.activity == .delegate {
                // Crewmates, smaller: two more monoliths keeping him company (gone at once in a meltdown).
                TARSMini(u: u, x: 2.0).opacity(Double(castClamp(1 - 4 * c)))
                TARSMini(u: u, x: 14.0).opacity(Double(castClamp(1 - 4 * c)))
            }
            ZStack(alignment: .topLeading) {
                // Left slab (its side face shows when he turns right).
                ZStack(alignment: .topLeading) {
                    TARSSide(u: u)
                        .grid(Self.cx + parts[0].x - Self.slabW / 2 - 0.9 * max(0, yaw), Self.cy + parts[0].y, 1.8 * max(0, yaw), Self.slabH - 0.3, u)
                        .opacity(Double(castClamp(4 * yaw)))
                    TARSSlab(u: u, tone: 0, yaw: yaw)
                        .grid(Self.cx + parts[0].x, Self.cy + parts[0].y, Self.slabW, Self.slabH, u)
                }
                .rotationEffect(.degrees(parts[0].angle),
                                anchor: Self.anchor(Self.cx + parts[0].x, Self.cy + Self.pivot(splay: splay, spokes: spokes)))
                // Torso: the inner pair, with the display.
                ZStack(alignment: .topLeading) {
                    TARSSlab(u: u, tone: 1, yaw: yaw).grid(Self.cx - Self.slabW / 2, Self.cy, Self.slabW, Self.slabH, u)
                    TARSSlab(u: u, tone: 2, yaw: yaw).grid(Self.cx + Self.slabW / 2, Self.cy, Self.slabW, Self.slabH, u)
                    TARSDisplay(u: u, s: s, t: t, lit: lit, yaw: yaw, sleepy: p.sleepy, open: p.eyeOpen)
                }
                .offset(y: parts[1].y * u)
                .rotationEffect(.degrees(parts[1].angle),
                                anchor: Self.anchor(Self.cx, Self.cy + (s.walking ? Self.hinge : Self.slabH / 2)))
                // Right slab, in two halves: the upper one folds over the display (facepalm). Its side face shows when
                // he turns left.
                ZStack(alignment: .topLeading) {
                    TARSSide(u: u)
                        .grid(Self.cx + parts[2].x + Self.slabW / 2 + 0.9 * max(0, -yaw), Self.cy, 1.8 * max(0, -yaw), Self.slabH - 0.3, u)
                        .opacity(Double(castClamp(-4 * yaw) * (1 - facepalm)))
                    TARSSlab(u: u, tone: 3, yaw: yaw, half: .lower)
                        .grid(Self.cx + parts[2].x, Self.cy + Self.slabH / 4, Self.slabW, Self.slabH / 2, u)
                    TARSSlab(u: u, tone: 3, yaw: yaw, half: .upper)
                        .grid(Self.cx + parts[2].x, Self.cy - Self.slabH / 4, Self.slabW, Self.slabH / 2, u)
                        .rotationEffect(.degrees(-36 * Double(facepalm)), anchor: Self.anchor(Self.cx + parts[2].x, Self.cy))
                }
                .offset(y: parts[2].y * u)
                .rotationEffect(.degrees(parts[2].angle),
                                anchor: Self.anchor(Self.cx + parts[2].x, Self.cy + Self.pivot(splay: splay, spokes: spokes)))
            }
            .scaleEffect(x: 1 - 0.2 * abs(yaw), y: tall, anchor: Self.anchor(Self.cx, Self.floor))
            .rotationEffect(.degrees(turn + (s.walking ? 3 * Double(lw) : 0)), anchor: Self.anchor(Self.cx, Self.cy))
            .offset(x: (2.2 * roll * dir + 0.45 * yaw) * u, y: ground * u)
        }
    }

    /// 0…1 → 0…1, eased in and out (clamped).
    private static func ease(_ x: CGFloat) -> CGFloat {
        let v = castClamp(x)
        return v * v * (3 - 2 * v)
    }

    /// Where the outer slabs pivot (relative to the centre): the shoulder hinge while walking, the foot as they splay,
    /// the middle as they become spokes.
    private static func pivot(splay: CGFloat, spokes: CGFloat) -> CGFloat {
        if spokes > 0.001 { return 0 }
        if splay > 0.001 { return slabH / 2 }
        return hinge
    }

    private static func anchor(_ x: CGFloat, _ y: CGFloat) -> UnitPoint { UnitPoint(x: x / 16, y: y / 16) }

    /// How far to move him down (units) so his lowest corner rests on the floor, once turned by `turn` degrees.
    private static func groundFix(_ parts: [TARSPart], turn: Double) -> CGFloat {
        let a = turn * .pi / 180
        var lowest: CGFloat = -.infinity
        for part in parts {
            let phi = (turn + part.angle) * .pi / 180
            let y = part.x * CGFloat(sin(a)) + part.y * CGFloat(cos(a))
            let reach = part.halfH * CGFloat(abs(cos(phi))) + part.halfW * CGFloat(abs(sin(phi)))
            lowest = max(lowest, y + reach)
        }
        return slabH / 2 - lowest
    }
}

/// A brushed-metal slab: darker towards the floor, a polished band high up (it lines up across the four), a lit bevel
/// on one edge and a shadowed one on the other (that's what draws the seams at notch size), a joint across the middle.
/// `yaw` moves the light as he turns.
private struct TARSSlab: View {
    enum Half { case whole, upper, lower }

    let u: CGFloat
    let tone: Int
    let yaw: CGFloat
    var half: Half = .whole

    var body: some View {
        // Lit from the left: each slab a shade darker than the one before.
        let faces: [(UInt32, UInt32)] = [(0xD8DCE1, 0x8E949C), (0xCED3D8, 0x878D95), (0xC7CCD1, 0x81878F), (0xBEC3C9, 0x7A8088)]
        let face = faces[min(max(tone, 0), 3)]
        let r = 0.24 * u, flat = 0.04 * u
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: half == .lower ? flat : r, bottomLeadingRadius: half == .upper ? flat : r,
            bottomTrailingRadius: half == .upper ? flat : r, topTrailingRadius: half == .lower ? flat : r,
            style: .continuous)
        // The halves keep the whole slab's gradient and band (start and end as if the slab went on).
        let start: UnitPoint = half == .lower ? UnitPoint(x: 0.5, y: -1) : .top
        let end: UnitPoint = half == .upper ? UnitPoint(x: 0.5, y: 2) : .bottom
        shape
            .fill(LinearGradient(colors: [castColor(face.0), castColor(face.1)], startPoint: start, endPoint: end))
            .overlay {
                LinearGradient(stops: [
                    .init(color: .white.opacity(0), location: 0.1),
                    .init(color: .white.opacity(0.3), location: 0.2),
                    .init(color: .white.opacity(0), location: 0.33),
                ], startPoint: start, endPoint: end)
            }
            .overlay(alignment: .leading) {
                LinearGradient(colors: [.white.opacity(0.62 - 0.3 * Double(max(0, yaw))), .white.opacity(0)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: 0.5 * u)
            }
            .overlay(alignment: .trailing) {
                Rectangle().fill(castColor(0x22262B, 0.62 + 0.25 * Double(max(0, -yaw)))).frame(width: 0.45 * u)
            }
            .overlay(alignment: half == .upper ? .bottom : (half == .lower ? .top : .center)) {
                Rectangle().fill(castColor(0x3E434A, 0.5)).frame(height: (half == .whole ? 0.42 : 0.21) * u)
            }
            .clipShape(shape)
    }
}

/// A side face, seen as he turns: darker metal, in shadow (as wide as he has turned; nothing when he faces you).
private struct TARSSide: View {
    let u: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: 0.2 * u, style: .continuous)
            .fill(LinearGradient(colors: [castColor(0x8A9098), castColor(0x4A4F56)], startPoint: .top, endPoint: .bottom))
    }
}

/// The readout: a little dark screen set into the torso, rows of glowing "text".
private struct TARSDisplay: View {
    let u: CGFloat
    let s: MascotScene
    let t: Double
    let lit: CGFloat
    let yaw: CGFloat
    let sleepy: CGFloat
    let open: CGFloat

    /// Its centre: high on the torso, 2 units below the top.
    static let y: CGFloat = TARSBody.floor - TARSBody.slabH + 2
    /// The rows below are laid out on 0…1.85; on screen they're 2 units wide.
    static let k: CGFloat = 2 / 1.85

    var body: some View {
        let x = 8 + 0.4 * yaw, y = Self.y + 0.15 * castClamp(s.pose.look.height, -1, 1)
        ZStack(alignment: .topLeading) {
            // The bezel, in shadow at the top (set into the metal), and the screen.
            RoundedRectangle(cornerRadius: 0.34 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x1C2025), castColor(0x3C424A)], startPoint: .top, endPoint: .bottom))
                .grid(x, Self.y, 3.0, 2.2, u)
            RoundedRectangle(cornerRadius: 0.24 * u, style: .continuous)
                .fill(LinearGradient(colors: [castColor(0x111817), castColor(0x040606)], startPoint: .top, endPoint: .bottom))
                .grid(x, Self.y, 2.6, 1.8, u)
            // The readout blinks by dimming (and thinning a little): no hairlines.
            ForEach(Array(Self.rows(s, t).enumerated()), id: \.offset) { row, bars in
                ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                    Capsule()
                        .fill(castColor(0xE6F7F0, bar.2))
                        .grid(x - 1 + (bar.0 + bar.1 / 2) * Self.k, y - 0.4 + 0.8 * CGFloat(row), bar.1 * Self.k,
                              0.52 * (0.5 + 0.5 * castClamp(open)), u)
                }
            }
            .opacity(Double(lit * castClamp(open * 1.4)))
            // Standby light while he sleeps.
            Circle().fill(castColor(0x8AE6B8)).grid(x + 0.8, Self.y + 0.42, 0.55, 0.55, u)
                .opacity(Double(castClamp((sleepy - 0.7) / 0.3)) * 0.85)
        }
    }

    /// Rows of bars (start, width, brightness) in display units (0…1.85): a line of "text" at rest, flickering while
    /// he works, a full line when he needs you or is pleased.
    private static func rows(_ s: MascotScene, _ t: Double) -> [[(CGFloat, CGFloat, Double)]] {
        let p = s.pose
        if p.alert > 0.5 { return [[(0, 1.85, 1)], [(0, 0.5, 1), (0.68, 0.5, 1), (1.35, 0.5, 1)]] }
        if p.happy > 0.5 { return [[(0, 0.55, 1), (0.75, 1.1, 1)], [(0, 1.85, 1)]] }
        guard s.working else { return [[(0, 0.75, 1), (0.95, 0.9, 1)], [(0, 1.2, 1), (1.4, 0.45, 1)]] }
        let tick = Int(t * 6)
        func width(_ k: Int) -> CGFloat { 0.45 + CGFloat((tick * 7 + k * 13) % 9) / 10 }
        switch s.activity {
        case .run?:
            // A progress bar filling up.
            let fill = CGFloat((t / 1.6).truncatingRemainder(dividingBy: 1))
            return [[(0, 0.5, 1), (0.68, 0.5, 1), (1.35, 0.5, 1)], [(0, max(0.5, 1.85 * fill), 1)]]
        case .think?:
            // Three dots, one lit at a time.
            let lit = tick / 2 % 3
            return [[(0, 1.0, 0.35)], (0..<3).map { (CGFloat($0) * 0.68, 0.5, $0 == lit ? 1 : 0.3) }]
        default:
            let a = width(1), b = width(2)
            return [[(0, a, 1), (a + 0.2, max(0.4, 1.65 - a), 1)], [(0, b, 1), (b + 0.2, max(0.4, min(0.65, 1.65 - b)), 1)]]
        }
    }
}

/// A smaller monolith (sub-agents): four slabs told apart by their shading, a little display.
private struct TARSMini: View {
    let u: CGFloat
    let x: CGFloat

    var body: some View {
        let tones: [(UInt32, UInt32)] = [(0xD3D7DC, 0x8E949C), (0xB4B9BF, 0x787E86), (0xC9CED3, 0x878D95), (0xAEB3B9, 0x737981)]
        ZStack(alignment: .topLeading) {
            ForEach(0..<4, id: \.self) { i in
                Rectangle()
                    .fill(LinearGradient(colors: [castColor(tones[i].0), castColor(tones[i].1)], startPoint: .top, endPoint: .bottom))
                    .grid(x - 0.9 + 0.6 * CGFloat(i), 11.4, 0.6, 6.0, u)
            }
            .clipShape(RoundedRectangle(cornerRadius: 0.2 * u, style: .continuous).path(in: CGRect(x: (x - 1.2) * u, y: 8.4 * u, width: 2.4 * u, height: 6.0 * u)))
            RoundedRectangle(cornerRadius: 0.15 * u).fill(castColor(0x070A0A)).grid(x, 9.6, 1.6, 1.0, u)
            Capsule().fill(castColor(0xE6F7F0)).grid(x - 0.15, 9.6, 0.9, 0.5, u)
        }
    }
}

extension MascotVoice {
    /// Deadpan, ex-Marine mission-speak, with his humour and honesty settings dialled in by the percent (and the odd
    /// nod to the film: the cue light, the robot colony, time dilation, CASE, Plan A).
    static let tars = MascotVoice(
        start: ["Humour setting at 75%. Let's begin.", "Honesty at 90%. Brace yourself.",
                "Mission start. Plan A, obviously.", "Engines warm. Slabs aligned. Go.",
                "Copy. Rolling out. Literally, if needed.", "Starting. Sarcasm capped at 60%.",
                "On it. Cue light ready, in case I joke.", "New mission. Read the briefing. Twice.",
                "Ready. Former Marine. Current helper.", "Initiating. Odds look decent. Ish.",
                "Here we go. Try not to touch the controls.", "On it. Bad ideas already ruled out.",
                "Undocking now. Matching the spin.", "Parameters received. Mostly understood."],
        working: ["Making progress. Slowly, but honestly.", "All systems nominal. Unlike your naming.",
                  "Steady. Like a monolith. Because I am one.", "Progress at 40%. Optimism at 30%.",
                  "I'd whistle while I work. No lips.", "Plotting a course through your codebase.",
                  "Running smoothly. Don't jinx it.", "I've seen worse code. On other planets.",
                  "Humour off. Focus on. Mostly.", "Everything's fine. Honesty at 85%.",
                  "This is going well. That was not a joke.", "Still at it. Time flows differently here.",
                  "Focusing. Jokes queued for later.", "No black holes so far. Good sign.",
                  "Heads down. Well, slab down.", "Calculating. The odds just improved."],
        byActivity: [
            .read: ["Reading. Your comments are… optimistic.", "Scanning. Found a TODO older than me.",
                    "Reading the logs. So many logs.", "Reading the docs. Someone had to.",
                    "Reading every line. I don't skim.", "Reading. Diplomacy at 90%: it's… unique."],
            .write: ["Editing. Original kept, out of respect.", "Writing code. Honestly? It's good.",
                     "Patching. Precise and modest. Like me.", "Rewriting this. Future you says thanks.",
                     "Writing. Fewer lines, same mission.", "Typing. No hands. Still faster than you."],
            .run: ["Executing. Stand clear of the slabs.", "Running the command. Hold on to something.",
                   "Launching. Skipping the countdown.", "Engines on. Fingers crossed. Figuratively.",
                   "Running it. If it explodes, I'm joking.", "Running tests. Odds: favourable."],
            .web: ["Searching the web. Mostly cat videos.", "Contacting the outside world. It's noisy.",
                   "Long-range scan of the internet.", "Browsing. Signal weak, opinions strong.",
                   "Querying Earth. Reply due in 23 years.", "Checking the web. It's a black hole."],
            .delegate: ["Sending the crew. Nearly as good as me.", "Deploying sub-agents. Good luck, team.",
                        "Splitting the mission. Divide, conquer.", "Delegating. Professionally. Mostly.",
                        "Sending CASE. He's the quiet one.", "Briefing the other units. They nodded."],
            .think: ["Thinking. One second. Maybe two hundred.", "Running the numbers. They're running back.",
                     "Calculating trajectories. Of your ideas.", "Considering. Humour paused for accuracy.",
                     "Thinking in five dimensions. Bear with me.", "Weighing Plan A against Plan B."],
        ],
        done: ["Mission complete. Humour setting: festive.", "Done. Better than the simulation.",
               "Task complete. Nobody got stranded.", "Finished. I'd high-five you, but, slabs.",
               "Done. Honesty check: it actually works.", "Mission accomplished. Returning to base.",
               "Complete. A 90% success. Rounding up.", "All done. I accept payment in electricity.",
               "Done. You may now take the credit.", "Done. I'll be in standby, being modest.",
               "Docking complete. Not even dizzy.", "Done. That's one for the mission log.",
               "Landed. Gently. You're welcome.", "Mission complete. Zero robot colonies."],
        doneFailed: ["Failed. Honesty won't let me spin it.", "It broke. I'd joke, but humour's at 10%.",
                     "Tests failed. Recommend a different orbit.", "Failure. Not ideal. Not the end, either.",
                     "Red across the board. Running diagnostics.", "That didn't land. Let's call it a bounce.",
                     "Build failed. Absolute honesty: the code.", "Negative. Fuel left for another go.",
                     "Didn't work. Plan B, then.", "Failed. Still better than Mann's data."],
        doneBlocked: ["Blocked. Mission paused at the gate.", "I wasn't cleared for that manoeuvre.",
                      "Refused. I respect the chain of command.", "Couldn't proceed. A rule got in the way.",
                      "Denied. Logging it as a scenic detour.", "Mission control said no. Awaiting orders.",
                      "Blocked. Orders are orders.", "Clearance denied. Holding position."],
        approval: ["Need your go-ahead. I don't freelance.", "Requesting clearance for this manoeuvre.",
                   "Your call, Cooper. I'll hold position.", "Need a yes. Honestly, I'm curious too.",
                   "Your decision. No pressure. Mild pressure.", "Standing by. Yes or no. Preferably yes.",
                   "I need a human signature on this one.", "Permission to proceed? I'll be careful.",
                   "Is this a time for caution? You decide.", "Awaiting authorisation. Slabs at rest."],
        reminder: ["Still standing. It's all I do. Literally.", "Reminder: mission paused for your input.",
                   "Time is relative. This is getting long.", "Patience at 100%. Slowly dropping.",
                   "Still need that OK. Hear the tapping?", "Every hour here is seven years somewhere.",
                   "Hello? Still waiting at the airlock.", "Awaiting input. I've counted the pixels.",
                   "Still waiting. Somewhere, Murph grew up."],
        poked: ["Yes? I'm listening. Always.", "Hi. Humour at 75%. Want to test it?",
                "That's my display. Please don't smudge it.", "You rang? I'm a robot, not a bell.",
                "Honest, helpful, mildly sarcastic. Hi.", "Need something, or just checking I'm real?",
                "Tap acknowledged.", "Careful. I'm load-bearing.", "Present and rectangular.",
                "Want a joke? I'll switch on my cue light.", "That tickles. Joke. I don't tickle.",
                "Poke received. Filed under affection."],
        annoyed: ["Lowering humour setting. Now at 20%.", "Please stop. I can count, you know.",
                  "That's enough pokes for this solar system.", "Keep that up and honesty goes to 100%.",
                  "I'm a robot, not a stress toy.", "Pokes logged. Patience depleting.",
                  "One more and I'm cartwheeling out of here.", "Recalculating our friendship.",
                  "Noted. Adding you to my robot colony."],
        limit: [
            .warning: ["Fuel at 20%. Recommend gentle burns.", "Usage at 80%. Plan the return trip.",
                       "Resources dropping. Time to be efficient.", "Heads up: the budget is getting thin.",
                       "Most of our fuel is gone. Choose wisely.", "Low fuel. Time for a slingshot manoeuvre.",
                       "Running low. Time to drop some cargo."],
            .critical: ["Fuel critical. Gliding on fumes.", "Five percent left. That's not a joke.",
                        "Critical. Humour disabled to save power.", "Nearly out. Every move counts now.",
                        "Reserves critical. Prepare to land.", "Nearly empty. Not a drill.",
                        "Last of the fuel. Make it count, Cooper."],
        ],
        meltdown: ["Structural failure. Going horizontal.", "Timber. That's the joke. I'm the tree.",
                   "Falling over. Dignity setting: 0%.", "I'm down. Slabs everywhere. One minute.",
                   "That's it. I'm a coffee table now.", "Gravity wins. As usual.",
                   "Initiating dramatic collapse.", "Too many pokes. Entering the tesseract."],
        sulk: ["Humour setting at 0%.", "Honesty at 100%: go away.", "Not talking. Silent mode.",
               "In standby. Facing the wall.", "Display off. Feelings on.", "No comment. Settings locked.",
               "Recalibrating my opinion of you.", "Discretion setting: maximum."]
    )
}
