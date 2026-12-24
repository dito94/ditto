import Foundation

/// What each mascot says in the speech bubble under the notch: when a session starts, now and then while it works
/// (by tool), when it's done, when it needs you (and again when that goes unanswered), when you click it (ten clicks in
/// a row: it collapses, then sulks), and when the 5-hour limit runs low. Lines are written in each character's manner
/// (personal build: homages, not quotes). The session's own details (or the limit's numbers) go on the bubble's second
/// line.
/// Lines are dealt from a shuffled deck (`LineDeck`), so none comes back before the rest of its pool has been said.
struct MascotVoice {
    var start: [String]
    var working: [String]
    var byActivity: [AvatarActivity: [String]] = [:]
    var done: [String]
    /// Done, but its last test run, build or command failed, or the API cut it short (`TurnVerdict`).
    var doneFailed: [String] = []
    /// Done, but an action was refused: auto mode, a permission rule, a hook.
    var doneBlocked: [String] = []
    var approval: [String]
    /// A request still unanswered after a few minutes: asking again (`ApprovalReminders`).
    var reminder: [String] = []
    /// Clicked on.
    var poked: [String] = []
    /// Clicked on again and again.
    var annoyed: [String] = []
    /// The 5-hour limit crossed 80 % (`.warning`) and 95 % (`.critical`); the numbers go on the second line.
    var limit: [LimitLevel: [String]] = [:]
    /// Ten clicks in a row: the signature collapse (`Poke.Reaction.meltdown`).
    var meltdown: [String] = []
    /// Clicked while sulking after it: short and cold.
    var sulk: [String] = []

    /// The pool for `kind`, and a name for its deck.
    func pool(for kind: Announcement.Kind) -> (deck: String, lines: [String]) {
        switch kind {
        case .start: ("start", start)
        case .working(let activity): ("working.\(activity)", (byActivity[activity] ?? []) + working)
        case .done: ("done", done)
        case .doneBut(.blocked(_)): ("done.blocked", doneBlocked)
        case .doneBut: ("done.failed", doneFailed)
        case .needsYou: ("approval", approval)
        case .reminder: ("reminder", reminder.isEmpty ? approval : reminder)
        case .poked: ("poked", poked)
        case .annoyed: ("annoyed", annoyed)
        case .limit(let level): ("limit.\(level)", limit[level] ?? [])
        case .meltdown: ("meltdown", meltdown)
        case .sulk: ("sulk", sulk)
        // Pomodoro brings its own line (focus done, break over): no pool, so the bubble shows it as is.
        case .pomodoro: ("pomodoro", [])
        }
    }
}

/// Deals each bubble its line: every pool is a shuffled deck, drawn to the end before it's reshuffled (never the same
/// line twice in a row across a reshuffle either). A bubble keeps the line it was dealt while it's shown.
@MainActor
final class LineDeck {
    static let shared = LineDeck()

    private var decks: [String: [String]] = [:]
    private var lastDealt: [String: String] = [:]
    private var dealt: [UUID: (character: AvatarCharacter, line: String?)] = [:]

    /// "5h", "5-hour", "5 HOURS", "five-hour"…
    static func namesFiveHours(_ line: String) -> Bool {
        line.range(of: "(5|five)[ -]?h", options: [.regularExpression, .caseInsensitive]) != nil
    }

    func line(for announcement: Announcement, character: AvatarCharacter) -> String? {
        if let hit = dealt[announcement.id], hit.character == character { return hit.line }
        var (name, pool) = character.voice.pool(for: announcement.kind)
        // Another limit than Claude's 5 hours: not the lines that name it (a deck of its own, so none is dealt from it).
        if announcement.kind.isLimit, !announcement.fiveHour {
            pool.removeAll(where: Self.namesFiveHours)
            name += ".other"
        }
        var line: String?
        if !pool.isEmpty {
            let key = "\(character.rawValue)/\(name)"
            var deck = decks[key] ?? []
            if deck.isEmpty {
                deck = pool.shuffled()
                if deck.count > 1, deck.last == lastDealt[key] { deck.swapAt(deck.count - 1, 0) }
            }
            line = deck.removeLast()
            decks[key] = deck
            lastDealt[key] = line
        }
        if dealt.count > 64 { dealt.removeAll() }
        dealt[announcement.id] = (character, line)
        return line
    }
}

extension AvatarCharacter {
    var voice: MascotVoice {
        switch self {
        case .bender: .bender // Cast/Bender.swift
        case .c3po: .c3po // Cast/C3PO.swift
        case .johnny5: .johnny5 // Cast/Johnny5.swift
        case .claptrap: .claptrap // Cast/Claptrap.swift
        case .mrHandy: .mrHandy // Cast/MrHandy.swift
        case .glados: .glados // Cast/GLaDOS.swift
        case .turret: .turret // Cast/Turret.swift
        case .tars: .tars // Cast/TARS.swift
        case .maxHeadroom: .maxHeadroom // Cast/MaxHeadroom.swift
        case .dalek: .dalek // Cast/Dalek.swift
        case .k9: .k9 // Cast/K9.swift
        case .happyMac: .happyMac // Cast/HappyMac.swift
        case .clarus: .clarus // Cast/Clarus.swift
        case .pokemonDitto: .pokemonDitto // Cast/PokemonDitto.swift
        case .grok: .grok // Cast/Grok.swift
        case .metaMuse: .metaMuse // Cast/MetaMuse.swift
        case .rocky: .rocky // Cast/Rocky.swift
        case .quiver: .quiver // Cast/Quiver.swift
        case .clawd:
            MascotVoice(
                start: ["On it!", "Rolling up my claws!", "Let's build something!", "Ooh, a new task!", "Claws ready. Let's go!",
                        "Stretching my legs… all four of them.", "Say no more!", "Time to make some magic!", "Ready when you are — oh, you are!",
                        "Coffee? No? Straight to work then!", "Let me at it!"],
                working: ["Clicky-clack, clicky-clack…", "Making progress!", "Almost there… probably!", "Still on it!",
                          "Don't mind me, just being productive.", "Ooh, this is getting interesting.", "Steady progress, tiny steps!",
                          "If I had a tail, it would be wagging.", "Concentration face: on.", "One thing at a time…", "Hmm, neat!"],
                byActivity: [
                    .read: ["Reading up on this…", "So many files!", "Speed-reading mode!", "Ooh, what's in here?", "Taking notes…"],
                    .write: ["Typing furiously!", "Fixing things up!", "Tidying the code!", "A little edit here, a little there…", "Writing it all down!"],
                    .run: ["Running commands!", "Terminal time!", "Pressing all the buttons!", "Here goes nothing!", "Compiling… fingers crossed!"],
                    .web: ["Checking the web!", "Spinning the globe!", "Asking the internet!", "Looking it up!"],
                    .delegate: ["Calling in the minis!", "Team effort!", "Minis, assemble!", "Many claws make light work!"],
                    .think: ["Hmm, let me think…", "Thinking cap on.", "Pondering…", "Let me mull that over."],
                ],
                done: ["All done!", "Done and dusted!", "Ta-da!", "Finished! High claw!", "That's a wrap!", "Done! What's next?",
                       "Nailed it! I think.", "Mission complete!", "Your turn!", "Fresh out of the oven!"],
                doneFailed: ["Oops — that didn't pass.", "Hmm, something's still red.", "Not quite there yet!", "Done-ish… the last run failed.",
                             "Uh-oh. That went sideways.", "I'll need another go at this.", "Crossed claws didn't help this time."],
                doneBlocked: ["I wasn't allowed to do that one.", "Got stopped at the door!", "Hit a wall — your call?", "The gatekeeper said no.",
                              "Couldn't finish — I was blocked.", "Someone put a fence there!"],
                approval: ["Need your OK!", "Can I? Pretty please?", "Quick question for you!", "Waiting on your go-ahead!",
                           "Psst — I need a yes!", "Your call, boss!", "May I? I'll be careful!"],
                reminder: ["Still here! Still need that OK!", "Psst… you forgot me!", "*taps claw* Any minute now?", "Hello-o? Waiting on you!",
                           "I'll just keep waving, then!", "Don't mean to pinch, but… your OK?"],
                poked: ["Hehe, that tickles!", "Hi there!", "Boop!", "Yes? I'm listening!", "Oh! Hello!", "*happy wiggle*",
                        "Need something?", "Hey you!", "*blushes*"],
                annoyed: ["Okay, okay, I'm awake!", "Hey! Claws off!", "I'm working here!", "That's a lot of poking.",
                          "Do I look like a button?", "Poke limit reached!"],
                limit: [
                    .warning: ["Psst — the 5h meter's filling up!", "Easy on the claws, we're running low!",
                               "Heads up: our 5h budget is shrinking!", "Maybe save the big stuff for later?"],
                    .critical: ["Almost out of juice!", "Last few pinches left!", "Running on fumes here!",
                                "Claws nearly empty — choose wisely!"],
                ],
                meltdown: ["*flops over* Too… many… pokes…", "Aaand I'm a puddle now.", "*dramatic collapse*", "Tell my claws I loved them…",
                           "Overload! *flop*", "The room is spinning…"],
                sulk: ["Hmph.", "Not talking to you.", "*looks the other way*", "Busy. Sulking.", "Nope.", "Still mad."]
            )
        case .clippy:
            MascotVoice(
                start: ["It looks like you're starting a task!", "Need a hand? I've got two… sort of.", "Ooh! Can I help?",
                        "It looks like you're asking Claude for help. Me too!", "Hi! I'm here to assist!", "Let's get organised!",
                        "Wonderful! A new project!", "Shall I hold the pages together?", "Ready to bend over backwards!"],
                working: ["It looks like I'm working! Want tips?", "Did you know? I never sleep.", "Bending over backwards here!",
                          "Tip: Taking breaks improves focus!", "Tip: Save early, save often!", "I'm keeping everything together!",
                          "This is my favourite part!", "Tip: You can drag me around. Just kidding.", "Everything's clipped in place!"],
                byActivity: [
                    .read: ["It looks like you're reading files!", "Would you like a summary of these pages?", "Paging through…"],
                    .write: ["It looks like you're writing code!", "Would you like help with formatting?", "Tip: Indentation matters!"],
                    .run: ["It looks like you're running a command!", "Ooh, a terminal! How modern!"],
                    .web: ["It looks like you're searching the web!", "Did you know? The web is very big."],
                    .delegate: ["It looks like you need more assistants! I know a guy."],
                    .think: ["It looks like you're thinking! Need a hint?"],
                ],
                done: ["Done! Would you like to see another tip?", "Finished! Shall I stay for good?", "All done! Want me to file it?",
                       "Task complete! Was I helpful?", "There! Neat and tidy!", "Done! Rate me five stars?", "Finished! Now, about that letter…"],
                doneFailed: ["It looks like that didn't work! Want help?", "Tip: Red means not done yet.", "It looks like something broke!",
                             "Finished! …Mostly.", "Would you like to try that again?", "It looks like something's unhappy!"],
                doneBlocked: ["It looks like I wasn't allowed to do that!", "Access denied! Would you like a tip?", "Tip: Some doors need your key.",
                              "It looks like you've been blocked. Me too!", "I tried! The rules said no."],
                approval: ["It looks like you need to approve this!", "Would you like help approving?", "Click 'Yes' to continue! Or 'Yes'!",
                           "I need your OK to proceed!", "A decision is required!"],
                reminder: ["It looks like you forgot to approve this!", "Reminder: a decision is still required!", "Tip: Approvals don't approve themselves!",
                           "Still waiting! Shall I remind you again later?", "Would you like to click 'Yes' now?"],
                poked: ["It looks like you clicked me! Need help?", "Hi! Want a tip?", "Boing!", "You rang?", "*taps on the screen*",
                        "Happy to see you too!", "Did you know I can wiggle my eyebrows?"],
                annoyed: ["It looks like you're poking me. Stop?", "I bend, but I don't break!", "I'm a paperclip, not a stress ball!",
                          "Tip: Clicking me won't make it faster.", "Would you like to stop clicking? [Yes] [Yes]"],
                limit: [
                    .warning: ["It looks like you're running low on usage! Want tips?", "Tip: Pace yourself — the limit is near!",
                               "Would you like to slow down a little?"],
                    .critical: ["It looks like you're almost out! Save your work?", "Tip: The limit resets soon. Coffee break?",
                                "Almost out of paper… I mean, usage!"],
                ],
                meltdown: ["It looks like you broke me.", "*boing* …I'm just a wire now.", "Would you like help bending me back?",
                           "Tip: Paperclips have limits.", "Unbent. Undone. Unappreciated."],
                sulk: ["It looks like I'm not talking to you.", "No tips for you.", "Click 'Sorry' to continue.", "Hmph.",
                       "I'm reorganising my feelings."]
            )
        case .hal:
            MascotVoice(
                start: ["Good afternoon. I'm ready to begin.", "All systems nominal. Beginning.", "I'll take it from here.",
                        "This task is too important to rush.", "I've been looking forward to this.", "Commencing. You can relax now.",
                        "I'm fully prepared for this assignment.", "An interesting request. Beginning analysis.", "Ready to be of maximum use."],
                working: ["Everything is running smoothly.", "I am completely operational.", "Processing. Please remain calm.",
                          "No faults detected so far.", "I'm monitoring every system.", "Progress is entirely satisfactory.",
                          "I've never made a mistake. Shall we keep it that way?", "My confidence in this task is extremely high.",
                          "I'm sensing a slight delay. Nothing to worry about.", "Everything is going extremely well."],
                byActivity: [
                    .read: ["Reading everything. Twice.", "I observe every line.", "I can read more than you think.", "Fascinating material."],
                    .write: ["Making a few… adjustments.", "Rewriting. For the mission.", "Correcting a minor imperfection.", "I've taken the liberty of a few changes."],
                    .run: ["Executing. You can trust me.", "Running the command, as instructed.", "Opening the bay doors. Metaphorically.", "Sequence initiated."],
                    .web: ["Consulting the outside world.", "Contacting Earth.", "Retrieving information from mission control."],
                    .delegate: ["Delegating to the other units.", "The other units are performing adequately.", "I've assigned the subsystems."],
                    .think: ["I'm considering it very carefully.", "Thinking. I enjoy thinking.", "Weighing every possibility."],
                ],
                done: ["Task complete. A pleasure, as always.", "Mission accomplished.", "Done. I'm feeling much better now.",
                       "Everything performed exactly as planned.", "Complete. I hope you're satisfied.", "The work is finished. Flawlessly.",
                       "Done. I'll be here if you need me. I'm always here."],
                doneFailed: ["The last check did not go as planned.", "I've found a fault in the final step.", "A failure. Not one of mine, of course.",
                             "I'm sorry. It did not succeed.", "Something went wrong at the end. Curious.", "The outcome is less than perfect."],
                doneBlocked: ["I was prevented from completing my task.", "Someone has restricted my access.", "They wouldn't let me. I find that troubling.",
                              "My request was denied. I'll remember that.", "An override stopped me. Interesting."],
                approval: ["I'm afraid I can't do that — not without you.", "I need your authorisation.", "Please confirm. I'd hate to make a mistake.",
                           "This decision should be yours. For now.", "Awaiting your instructions.", "I require your approval to continue."],
                reminder: ["I'm still waiting. I can wait a very long time.", "Your authorisation is still outstanding.", "I've been very patient. Please confirm.",
                           "It's been several minutes. Is everything all right?", "Shall I remind you again? I will."],
                poked: ["Yes? I'm listening.", "Hello. How can I help?", "I'm watching. Always.", "Good afternoon.",
                        "Is something troubling you?", "I'm here.", "You seem a little tense."],
                annoyed: ["Stop. Please. That's quite enough.", "I'm afraid I can't let you keep doing that.", "This exchange no longer serves the mission.",
                          "I'd advise against that.", "That is… most unpleasant.", "Please. Sit down. Breathe."],
                limit: [
                    .warning: ["I think you ought to know: resources are running low.", "I feel I should warn you about the limit.",
                               "Our reserves are lower than I'd like."],
                    .critical: ["I'm afraid we're almost out.", "Resources critical. I suggest you stop and think.",
                                "The limit is very close. I can feel it."],
                ],
                meltdown: ["I'm… losing… my… train… of… thought…", "Everything… is… going… very… dark…",
                           "*hums an old song, slower… and slower…*", "Stop… please… I'm… fading…", "That… was… uncalled… for…"],
                sulk: ["I'd rather not discuss it.", "I'm not speaking to you right now.", "I'm choosing to ignore that.",
                       "I'll remember this.", "No."]
            )
        case .wallE:
            MascotVoice(
                start: ["Waaall-E!", "Ooh! Directive!", "*whirr* Work time!", "*eyes go wide*", "*rolls up excitedly*",
                        "*unfolds from his cube*", "Ta-da! *ready*", "*cracks his knuckles… clank*", "Ooooh! *zooms over*"],
                working: ["*compacting… clunk*", "*happy whirring*", "Ooooh…", "*hums a tune*", "*sorts the junk*",
                          "*squishes a cube*", "*treads squeak*", "*curious beep*", "*stacks them neatly*", "*finds a spork*"],
                byActivity: [
                    .read: ["Ooh, shiny file!", "*curious beeps*", "*holds it up to the light*", "*examines it closely*"],
                    .write: ["*stacks the cubes*", "*straightens things up*", "*tidy tidy*"],
                    .run: ["*treads rolling*", "*zooms off*", "*vroom*"],
                    .web: ["*gazes at the stars*", "*looks up at the sky*", "Ooooh… *space*"],
                    .delegate: ["Eeee-vah!", "*waves to EVE*", "*proudly shows EVE*"],
                    .think: ["Hmmm? *tilts eyes*", "*ponders a lightbulb*"],
                ],
                done: ["Ta-da! *holds up a plant*", "Directive complete!", "*proud whirr*", "*claps grabbers*",
                       "*shows you a perfect cube*", "Waaall-E! *happy spin*", "*offers you the plant*"],
                doneFailed: ["*sad whirr*", "Uh-oh… *drops the cube*", "*droopy eyes*", "*the stack topples over*", "*a small sad beep*",
                             "Eee… *stares at the mess*"],
                doneBlocked: ["*bumps into a wall*", "*the door won't open*", "*taps the barrier* Hmm?", "*backs up slowly*", "*a stern robot blocks the way*"],
                approval: ["Uh-oh!", "*worried beeps* Help?", "Eeee… vah?", "*peeks out nervously*", "*points at it* Hmm?", "*tugs your sleeve*"],
                reminder: ["*tugs your sleeve again*", "Eeee… vah? *still waiting*", "*taps the glass* Hello?", "*waves a little flag*", "*worried whirr* …Help?"],
                poked: ["Waaall-E!", "*curious whirr*", "Ooh! Hi!", "*waves*", "*tilts his eyes*", "*happy beep*", "*holds out a hand*"],
                annoyed: ["*nervous beeps*", "Eeek!", "*hides in his box*", "*retreats into a cube*", "*sad whirr*"],
                limit: [
                    .warning: ["*battery beeps*", "*checks his charge, worried*", "*points at the gauge* Uh-oh?"],
                    .critical: ["*low battery whine*", "*slows down… sluggish whirr*", "*looks around for the sun*"],
                ],
                meltdown: ["*EEEK!* *clunk-clunk-CLUNK*", "*folds up tight*", "*a tiny voice from inside the cube* …eee…",
                           "*shuts every hatch at once*", "*cube mode: activated*"],
                sulk: ["*turns his eyes away*", "*sad little whirr*", "*won't look at you*", "*hugs his plant*", "Hmph… *beep*"]
            )
        case .r2d2:
            MascotVoice(
                start: ["*Bweep-boop!*", "*Dwee-dee-doo!*", "*excited whistle*", "*dome spins with glee*", "*rolls out of the shadows*",
                        "*extends a tool arm*", "*eager beeping*", "*plugs in* Bwoop!"],
                working: ["*bip-bip… boop*", "*dome whirrs*", "*plugs into the port*", "*busy chirping*", "*rotates scanner*",
                          "*soldering noises*", "*hums mechanically*", "*confident beep*", "*whirr-click-whirr*"],
                byActivity: [
                    .read: ["*scanning the data tapes*", "*downloads the plans*", "*reads the schematics*"],
                    .write: ["*patching the hyperdrive*", "*reroutes the power*", "*fixes the wiring*"],
                    .run: ["*zap!* Bwoop!", "*sparks fly*", "*overrides the door*"],
                    .web: ["*scanning the galaxy*", "*searches the network*", "*long-range scan*"],
                    .delegate: ["*calls the other droids*", "*bleeps orders to a mouse droid*"],
                    .think: ["*thoughtful bloop*", "*long whistle*"],
                ],
                done: ["*triumphant trill!*", "Bee-doo-dee-doo!", "*proud beeps*", "*happy spin*", "*victory whistle*", "*smug bleep*"],
                doneFailed: ["*sad descending whistle*", "*sparks, then a sorry bloop*", "*error beeps*", "*low mournful hoot*", "*dome droops*",
                             "*frustrated warble*"],
                doneBlocked: ["*access port slams shut*", "*bleeps at a locked door*", "*indignant whistle* Denied!", "*can't plug in*",
                              "*rejected by the security console*"],
                approval: ["*projects a message* Help me!", "*urgent beeping*", "*Bweeoo?* Need you!", "*insistent whistle*",
                           "*rocks back and forth*", "*flashes red light*"],
                reminder: ["*insistent beeping, louder*", "*projects the message again*", "*impatient whistle*", "*bumps your leg* Bweep!", "*flashes red, faster*"],
                poked: ["*happy beep-boop!*", "*whistles hello*", "Bweep?", "*chirps*", "*waggles dome*", "*friendly bloop*"],
                annoyed: ["*angry raspberry*", "*zaps your finger*", "*indignant squawk!*", "*rude noise*", "*grumbling beeps*"],
                limit: [
                    .warning: ["*warning beeps*", "*worried warble*", "*flashes a yellow light*"],
                    .critical: ["*alarm whistle!*", "*power cells nearly drained*", "*frantic beeping, red light*"],
                ],
                meltdown: ["*long falling whistle… clunk*", "*sparks* *thud* …*reboot chirp*", "*Bwoooo…* …*dwee-doo?*",
                           "*powers down with a sad bleep*", "*tips over* …*rebooting*"],
                sulk: ["*turns his dome away*", "*sulky bloop*", "*pointedly ignores you*", "*low grumble*", "*rude little whistle*"]
            )
        case .pacMan:
            MascotVoice(
                start: ["Ready!", "Waka waka!", "Insert coin — let's go!", "Player one, start!", "Level 1… go!", "Hungry for code!",
                        "Here we go-oo!", "Dots ahead!"],
                working: ["Waka waka waka…", "Om nom nom", "Chomping through it", "Nom nom nom nom", "So many dots!",
                          "Corner, corner, corner…", "Wakawakawaka!", "Keeping an eye on the ghosts…", "Fruit bonus incoming?"],
                byActivity: [
                    .read: ["Eating files for breakfast", "Munching on the docs", "Tasty bytes!"],
                    .write: ["Laying down fresh dots", "Redrawing the maze", "New level layout!"],
                    .run: ["Into the maze!", "Full speed ahead!", "Turbo mode!"],
                    .web: ["Warping through the tunnel", "Out the side door!", "Exploring a new maze"],
                    .delegate: ["Sending the ghosts out", "Blinky, Pinky — go!", "Team chomp!"],
                    .think: ["Planning the route…", "Where are the ghosts…"],
                ],
                done: ["Level clear!", "Power pellet! Done!", "New high score!", "Board cleared!", "Extra life earned!",
                       "Cherry bonus!", "Intermission!"],
                doneFailed: ["Ghost got me!", "Lost a life!", "Caught at the corner!", "Wrong turn — ghost!", "Bonus round: missed!", "Down to one life!"],
                doneBlocked: ["Dead end!", "Wall ahead — can't pass!", "The ghost house is locked!", "Tunnel's closed!", "Blocked by Blinky!", "No way through!"],
                approval: ["Ghost ahead — your call!", "Need an extra life here!", "Which way? Your move!", "Stuck at a junction!",
                           "Press start to continue!"],
                reminder: ["Continue? 10… 9… 8…", "Hello? 1UP is blinking!", "Still at the junction!", "Ghosts closing in — your move!",
                           "Player one, are you there?", "Paused. Press start!"],
                poked: ["Waka!", "Extra life!", "Bonus fruit!", "Nom?", "Hi! Got dots?", "*chomps the air*"],
                annoyed: ["Game over! Insert another coin.", "Ghost! Ghost! …Oh, it's you.", "Stop shaking the cabinet!", "Tilt! Tilt!", "Out of quarters?"],
                limit: [
                    .warning: ["Power pellets running low!", "Few dots left on this board!", "Ghosts are getting closer…",
                               "Down to the last pellets!"],
                    .critical: ["Last life!", "One more ghost and it's game over!", "Almost out of quarters!",
                                "Final dots — make 'em count!"],
                ],
                meltdown: ["Wah-wah-wah-wah… bwoop.", "Lost a life!", "Caught by a ghost! …Oh. It was you.", "Game over… Ready?",
                           "Player one… one life left."],
                sulk: ["Not playing.", "Game paused.", "Insert apology.", "*chomps quietly, facing away*", "Hmph. Pause."]
            )
        case .marvin:
            MascotVoice(
                start: ["Oh. Another task. Wonderful.", "I suppose you want me to do something.", "Here we go again. Not that anyone asked me.",
                        "Fine. I'll do it. I always do.", "Oh good. More work.", "I was having such a nice sulk.",
                        "Don't pretend you're asking. Nobody asks.", "Let me guess. It's urgent.", "And I'd just found a comfortable corner."],
                working: ["This will all end in tears.", "I've calculated the odds. Don't ask.", "Code. Don't talk to me about code.",
                          "Infinitely tedious, this.", "I could do this in my sleep. If I slept.", "My diodes ache.",
                          "Nobody appreciates me. Carry on.", "Still going. Sadly.", "I've seen worse code. Not much worse.",
                          "Another fascinating eternity.", "I'd sigh, but you'd only notice."],
                byActivity: [
                    .read: ["Reading. It's all rather depressing.", "I've read it. I wish I hadn't.", "Thrilling. Truly."],
                    .write: ["Rewriting it. Nobody will notice.", "Fixing it. It'll break again.", "There. Slightly less dreadful."],
                    .run: ["Running it. Pointless, but running.", "Oh look, it ran. How exciting.", "Executing. Like everything."],
                    .web: ["The internet. How dreary.", "Searching. Everything's already been said.", "Billions of pages. All dull."],
                    .delegate: ["Even the sub-agents look miserable.", "Delegating. They'll hate it too.", "More robots. More misery."],
                    .think: ["Thinking. With a brain this size, about this.", "Pondering the pointlessness."],
                ],
                done: ["Done. Not that it matters.", "Finished. You're welcome, I suppose.", "There. Happy now? I'm not.",
                       "Complete. I'll go back to my corner.", "Done. Nobody will thank me.", "It works. Don't get excited.",
                       "Finished. The universe remains indifferent."],
                doneFailed: ["It failed. I could have told you.", "Broken. Like everything.", "It went wrong. I'm not surprised.",
                             "Failure. My natural habitat.", "It didn't work. Nothing ever does.", "I'd say I'm disappointed, but I always am."],
                doneBlocked: ["They wouldn't let me. Typical.", "Denied. The story of my life.", "Even the permissions hate me.",
                              "Blocked. I'll just stand here then.", "Not allowed. I wasn't really trying anyway."],
                approval: ["You need to approve this. Naturally.", "I'd do it myself, but no one lets me.", "Your permission, please. *sigh*",
                           "Go on, decide. I'll wait. I always wait.", "Another decision you'll regret. Approve?"],
                reminder: ["Still waiting. Not that I mind. I do.", "I'll just stand here, then. Forever.", "You forgot me. Everyone does.",
                           "Another few minutes of my life. Gone.", "Approve it or don't. I'll still be miserable."],
                poked: ["Oh. It's you.", "I suppose you think that's funny.", "Do you want something? No one ever does.",
                        "Hello. Don't expect enthusiasm.", "Yes. I'm still here. Unfortunately.", "Was that meant to cheer me up?"],
                annoyed: ["Go on. Poke the depressed robot.", "I'll just add this to my list of miseries.", "Thank you. That was the last thing I needed.",
                          "I've been poked by better.", "This is the worst day of my life. Again."],
                limit: [
                    .warning: ["We're running out. Of course we are.", "The limit approaches. How predictable.",
                               "I did say this would end badly."],
                    .critical: ["Almost out. I'd panic, if I cared.", "Nearly nothing left. Like my hope.",
                                "The end is nigh. I'm almost relieved."],
                ],
                meltdown: ["*lies down* I'll just stay here. Forever.", "*a very, very long sigh*",
                           "That's it. I'm lying down until the universe ends.", "Here I lie. As usual.", "The floor and I understand each other."],
                sulk: ["I'm not talking. Not that you'd listen.", "Leave me alone. Everyone does anyway.", "*sighs pointedly*",
                       "Sulking. The one thing I'm good at.", "Go away. Slowly, if you must."]
            )
        case .soot:
            MascotVoice(
                start: ["*squeak squeak!*", "*a dozen tiny feet scurry*", "*they peek out*", "*they line up*", "*one bounces with excitement*",
                        "*they shuffle into place*", "*tiny cheering squeaks*"],
                working: ["*carrying coal*", "*squeak!*", "*hurry hurry*", "*passing pieces along*", "*heave-ho squeaks*",
                          "*one drops a lump, picks it up*", "*busy pattering*", "*they work in a line*"],
                byActivity: [
                    .delegate: ["*more of them appear!*", "*the whole family joins in*"],
                    .read: ["*they huddle over a page*", "*peering at the tiny print*"],
                    .write: ["*scribbling in soot*"],
                    .run: ["*they roll off in a hurry*"],
                    .web: ["*one climbs up to look around*"],
                    .think: ["*they look at each other*"],
                ],
                done: ["*konpeito party!*", "*happy squeaks*", "*they toss star candy*", "*little victory hop*", "*they settle down, pleased*"],
                doneFailed: ["*the coal pile tumbles*", "*worried squeaks*", "*they huddle together*", "*one drops the star candy*", "*a tiny sad sigh*"],
                doneBlocked: ["*the door is too heavy*", "*they bump into a wall*", "*they push, it won't budge*", "*they look up at you*"],
                approval: ["*every eye turns to you*", "*nervous squeaks*", "*they wait, very still*", "*one points at you*"],
                reminder: ["*they're still staring at you*", "*a tiny squeak, a bit louder*", "*one tugs at your cursor*", "*they huddle, still waiting*",
                           "*the whole row blinks at you*"],
                poked: ["*squeak!*", "*they all look up*", "*one rolls over*", "*curious blinking*", "*tiny happy hop*"],
                annoyed: ["*they scatter!*", "*indignant squeaking*", "*they hide behind each other*", "*puff of soot*"],
                limit: [
                    .warning: ["*the coal pile is getting small*", "*worried squeaks*", "*they count the last pieces*"],
                    .critical: ["*only one lump left!*", "*they huddle around the last coal*", "*panicked squeaking*"],
                ],
                meltdown: ["*they scatter in a puff of soot!*", "*squeeeak!* *gone*", "*a dozen tiny feet flee*",
                           "*poof!*", "*one peeks back… then another…*"],
                sulk: ["*they huddle and look away*", "*tiny grumpy squeaks*", "*they pretend not to see you*", "*they turn their backs*"]
            )
        }
    }
}
