import AppKit
import AVFoundation
import SwiftUI

/// Si Jambul, the crested bird from Jambul's icon, rendered in 3D for the island's peeks: one moment for each kind of
/// news. The bird comes up over the island's edge with one of its moment's clips, taking turns where a moment has
/// several; all of them end in the same pose, which a shared rest clip loops while the peek stays and a shared duck clip
/// ends. The clips are HEVC with alpha, at 2x.
enum Mascot: String, CaseIterable, Sendable {
    case timerDone, needsYou, asksYou, limitBack, newVersion, updateNotice
    case done, sessionsDone, sessionStopped
    case usageHigh, usageUrgent, usageOut
    case charging, onBattery, fullyCharged, batteryLow
    case runningHot, tooHot, workingHard, outOfMemory
    case keepAwakeOff, prayer

    /// The clips the bird comes up with in this moment; where there are several, one at random, never the one it came
    /// with last. A clip can serve several moments, and each moment still keeps its own count of the bird's visits
    /// (`IslandModel.mascotRest`).
    var intros: [MascotIntro] {
        switch self {
        case .timerDone: [.timer]
        case .needsYou: [.needs]
        case .asksYou: [.asks]
        case .limitBack: [.back]
        case .newVersion, .updateNotice: [.update]
        case .done: [.doneNod, .doneWink, .doneClap]
        case .sessionsDone: [.doneClap]
        case .sessionStopped: [.oops]
        case .usageHigh: [.hmm]
        case .usageUrgent: [.doubleTake]
        // Keep Awake turning off as the battery runs low; turning off as sessions finish brings no bird, since the
        // session's own peek follows at once.
        case .usageOut, .batteryLow, .keepAwakeOff: [.sleepy]
        case .charging: [.zap]
        case .onBattery, .fullyCharged, .prayer: [.doneNod]
        case .runningHot, .tooHot, .workingHard: [.hot]
        case .outOfMemory: [.dizzy]
        }
    }

    static var rest: URL? { clip("rest") }
    static var duck: URL? { clip("duck") }

    fileprivate static func clip(_ name: String) -> URL? {
        Bundle.main.url(forResource: "mascot-\(name)", withExtension: "mov")
    }
}

/// How Si Jambul comes up over the island's edge, each a clip of its own, named after its file. In every one it
/// flutters up and lands with its feet on the edge. Its wings do what hands would, pointing at the news; its feet do
/// what a bird's feet do: grip, tap and scratch.
enum MascotIntro: String, CaseIterable, Sendable {
    /// Taps a foot, startled, then points at "Timer done".
    case timer
    /// Knocks on the edge with a foot, then points at the session that waits.
    case needs
    /// Tilts its head one way and the other, raises a wing like a hand, then points at the question.
    case asks
    /// Hops for joy, then glances at the limit that's back.
    case back
    /// Waves a wing hello, then points at the news.
    case update
    /// Nods twice, pleased, with a little hop, then glances at what was done.
    case doneNod = "done-nod"
    /// Throws a wing up with a wink, then glances at what was done.
    case doneWink = "done-wink"
    /// Claps its wings twice in front of its chest, beaming, then glances at what was done.
    case doneClap = "done-clap"
    /// Reads the number, then scratches its head with a foot.
    case hmm
    /// Glances at the number, at you, and back at the number, wide-eyed.
    case doubleTake = "doubletake"
    /// Yawns, heavy-eyed, and nods off for a moment.
    case sleepy
    /// Jolts, its crest standing up, then beams.
    case zap
    /// Winces and covers its eyes with its wings, then shakes its head.
    case oops
    /// Fans its face with a wing, panting.
    case hot
    /// Its head goes round, wobbling, then it shakes it off.
    case dizzy

    var url: URL? { Mascot.clip("intro-\(rawValue)") }
}

/// What Si Jambul does in the peek showing now (`IslandModel.mascotPhase`).
enum MascotPhase: Equatable, Sendable {
    /// Coming up over the edge, then resting.
    case playing
    /// Ducking below the edge for its peek's last moments.
    case leaving
    /// Still in its rest pose: its peek outlived its time under the pointer.
    case holding
}

#if DEBUG
extension Mascot {
    var sampleName: String {
        switch self {
        case .timerDone: "Timer Done"
        case .needsYou: "Needs You"
        case .asksYou: "Asks You"
        case .limitBack: "Limit Back"
        case .newVersion: "New Version"
        case .updateNotice: "Update Notice"
        case .done: "Done"
        case .sessionsDone: "Sessions Done"
        case .sessionStopped: "Session Stopped"
        case .usageHigh: "Usage 80%"
        case .usageUrgent: "Usage 95%"
        case .usageOut: "Usage Out"
        case .charging: "Charging"
        case .onBattery: "On Battery"
        case .fullyCharged: "Fully Charged"
        case .batteryLow: "Low Battery"
        case .runningHot: "Running Hot"
        case .tooHot: "Too Hot"
        case .workingHard: "Working Hard"
        case .outOfMemory: "Out of Memory"
        case .keepAwakeOff: "Keep Awake Off"
        case .prayer: "Prayer"
        }
    }

    /// The moment's peek as it would come, for trying the bird on the notch.
    @MainActor var samplePeek: Peek {
        let source = "sample.mascot"
        let claude = PeekLogo(provider: .claude, name: UsageProvider.claude.sessionName)
        let codex = PeekLogo(provider: .codex, name: UsageProvider.codex.sessionName)
        let antigravity = PeekLogo(provider: .antigravity, name: UsageProvider.antigravity.sessionName)
        return switch self {
        case .timerDone:
            Peek(symbol: "bell.fill", tint: .orange, title: "Timer done", detail: "25 min",
                 duration: TimerActivity.donePeekDuration, mustBeSeen: true, source: source, motion: .ring,
                 priority: .system, mascot: self)
        case .needsYou:
            Peek(symbol: "hand.raised.fill", tint: .yellow, title: "Needs you · Jambul", subtitle: "Edit IslandModel.swift",
                 duration: AgentActivity.requestPeekDuration, mustBeSeen: true, source: source, motion: .pulse,
                 priority: .request, mascot: self)
        case .asksYou:
            Peek(symbol: "questionmark.bubble.fill", tint: .yellow, title: "Asks you · Jambul",
                 subtitle: "Which order should the tabs be in?", duration: AgentActivity.requestPeekDuration,
                 mustBeSeen: true, source: source, motion: .pulse, priority: .request, mascot: self)
        case .limitBack:
            Peek(symbol: "gauge.with.dots.needle.0percent", tint: UsageProvider.claude.brandColor, title: "Claude is back",
                 detail: "limit reset", duration: UsageActivity.warningPeekDuration, source: source, logo: .claude,
                 progress: 0, motion: .bounce, mascot: self)
        case .newVersion:
            Peek(symbol: "arrow.down.circle.fill", tint: .purple, title: "Jambul 9.9.9 is out",
                 subtitle: "Get it from the bird in the menu bar", duration: UpdateCheck.versionPeekDuration, source: source,
                 mascot: self)
        case .updateNotice:
            Peek(symbol: "checkmark.shield.fill", tint: .purple, title: "Checking for updates daily",
                 subtitle: "No IDs, only a daily count of Macs", duration: UpdateCheck.noticePeekDuration,
                 mustBeSeen: true, source: source, mascot: self)
        case .done:
            Peek(symbol: "checkmark.circle.fill", tint: UsageProvider.claude.brandColor, title: "Done · Jambul",
                 detail: "4m 12s", subtitle: "Moved the glance four frames earlier",
                 duration: AgentActivity.donePeekDuration, source: source, logos: [claude], emphasis: "Done",
                 motion: .complete, mascot: self)
        case .sessionsDone:
            Peek(symbol: "checkmark.circle.fill", tint: .white, title: "3 sessions finished", subtitle: "Jambul · Docs",
                 duration: AgentActivity.donePeekDuration, source: source, logos: [claude, codex, antigravity],
                 motion: .complete, mascot: self)
        case .sessionStopped:
            Peek(symbol: "exclamationmark.circle.fill", tint: .red, title: "Stopped · Jambul",
                 subtitle: "API Error: Overloaded", duration: AgentActivity.stoppedPeekDuration, mustBeSeen: true,
                 source: source, motion: .shake, mascot: self)
        case .usageHigh:
            Peek(symbol: "gauge.with.dots.needle.67percent", tint: .yellow, title: "Codex 82%", detail: "resets 15:42",
                 duration: UsageActivity.warningPeekDuration, source: source, logo: .codex, progress: 0.82,
                 emphasis: "82%", motion: .spin, mascot: self)
        case .usageUrgent:
            Peek(symbol: "gauge.with.dots.needle.100percent", tint: .red, title: "Claude 95%", detail: "resets 19:00",
                 duration: UsageActivity.urgentPeekDuration, mustBeSeen: true, source: source, logo: .claude,
                 progress: 0.95, emphasis: "95%", motion: .pulse, mascot: self)
        case .usageOut:
            Peek(symbol: "gauge.with.dots.needle.100percent", tint: .red, title: "Claude is out", detail: "back at 19:00",
                 duration: UsageActivity.urgentPeekDuration, mustBeSeen: true, source: source, logo: .claude,
                 progress: 1, motion: .sleep, mascot: self)
        case .charging:
            Peek(symbol: "bolt.fill", tint: .green, title: "Charging", detail: "62%", duration: BatteryActivity.peekDuration,
                 source: source, mascot: self)
        case .onBattery:
            Peek(symbol: BatteryActivity.symbol(for: 62), tint: .white, title: "On battery", detail: "62%",
                 duration: BatteryActivity.peekDuration, source: source, mascot: self)
        case .fullyCharged:
            Peek(symbol: "battery.100.bolt", tint: .green, title: "Fully charged", detail: "100%",
                 duration: BatteryActivity.peekDuration, source: source, mascot: self)
        case .batteryLow:
            Peek(symbol: BatteryActivity.symbol(for: 20), tint: .red, title: "Low battery", detail: "20%",
                 duration: BatteryActivity.lowPeekDuration, mustBeSeen: true, source: source, priority: .system,
                 mascot: self)
        case .runningHot:
            Peek(symbol: "thermometer.high", tint: .orange, title: "Mac is running hot", detail: "92 °C",
                 subtitle: "Xcode uses the most CPU", duration: SystemActivity.peekDuration, source: source,
                 emphasis: "hot", motion: .pulse, mascot: self)
        case .tooHot:
            Peek(symbol: "thermometer.high", tint: .red, title: "Mac is too hot", detail: "104 °C",
                 subtitle: "Xcode uses the most CPU", duration: BatteryActivity.lowPeekDuration, mustBeSeen: true,
                 source: source, emphasis: "too hot", motion: .pulse, priority: .system, mascot: self)
        case .workingHard:
            Peek(symbol: "cpu", tint: .yellow, title: "Mac is working hard", detail: "10 min",
                 subtitle: "Xcode uses the most CPU", duration: SystemActivity.peekDuration, source: source,
                 emphasis: "working hard", mascot: self)
        case .outOfMemory:
            Peek(symbol: "memorychip", tint: .red, title: "Mac is out of memory", detail: "15.4 GB",
                 subtitle: "Xcode uses 6.2 GB", duration: BatteryActivity.lowPeekDuration, mustBeSeen: true,
                 source: source, progress: 0.96, emphasis: "out of memory", motion: .pulse, priority: .system,
                 mascot: self)
        case .prayer:
            Peek(symbol: PrayerActivity.symbol, tint: .mint, title: "Iftar · Maghrib", detail: "18:02 WITA",
                 subtitle: "Kota Makassar", duration: PrayerActivity.peekDuration, source: source, mascot: self)
        case .keepAwakeOff:
            Peek(symbol: "eye.slash.fill", tint: .cyan, title: "Keep Awake off", detail: "Battery 20%",
                 duration: KeepAwakeActivity.offPeekDuration, mustBeSeen: true, source: source, motion: .tiredEyes,
                 mascot: self)
        }
    }
}
#endif

/// A peek with Si Jambul: the bird at the left, peeking over the island's bottom edge, which clips it, and the peek's
/// lines beside it, centered below the notch. The bird takes the place of the peek's icon, so the AI tools' symbols it
/// held go before the title.
struct MascotPeekContent: View {
    let peek: Peek
    let intro: MascotIntro
    let notch: NotchMetrics
    let phase: MascotPhase

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            MascotPlayer(intro: intro, phase: phase)
                .frame(width: IslandLayout.mascotSize.width, height: IslandLayout.mascotSize.height)
                .padding(.leading, IslandLayout.mascotInset)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                PeekLines(peek: peek, besideMascot: true)
                if peek.isCommandArrival {
                    CommandTrain().frame(maxWidth: .infinity, alignment: .trailing)
                }
                if let progress = peek.progress {
                    PeekProgress(fraction: progress, tint: peek.tint, drains: peek.motion == .bounce)
                }
            }
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.leading, IslandLayout.mascotTextInset)
            .padding(.trailing, IslandLayout.peekInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, notch.size.height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// Plays Si Jambul's clips as `phase` says: `intro` as the peek comes out, then the shared rest clip over and over while
/// the peek stays, the duck as its time runs out, and the rest pose, still, once the peek outlives its time under the
/// pointer. Muted, it never keeps the display awake, and it holds still while nobody can see the island.
struct MascotPlayer: NSViewRepresentable {
    let intro: MascotIntro
    let phase: MascotPhase
    @Environment(\.islandIsVisible) private var isVisible

    func makeNSView(context: Context) -> MascotPlayerView {
        MascotPlayerView(intro: intro)
    }

    func updateNSView(_ view: MascotPlayerView, context: Context) {
        view.isVisible = isVisible
        view.phase = phase
    }

    static func dismantleNSView(_ view: MascotPlayerView, coordinator: ()) {
        view.stop()
    }
}

/// Two players, each in its own layer: one plays the moment's clip and then loops the rest clip (`AVPlayerLooper`), and
/// the other holds the duck at its first frame, which is the rest pose, ready from the start.
/// - Leaving fades the duck's layer in over the loop's and plays the duck at once, rather than when a rest loop ends.
///   The loop can be a little off the rest pose, mid-breath or mid-blink, so the fade takes a few frames
///   (`Motion.Mascot.handover`) rather than cut over in one.
/// - Holding shows the duck's first frame, still: from the loop by swapping the layers, and from the duck by playing it
///   back to its start, so a bird that had started to duck comes back up.
final class MascotPlayerView: NSView {
    private let loopPlayer = AVQueuePlayer()
    private let duckPlayer = AVPlayer()
    private let loopLayer = AVPlayerLayer()
    private let duckLayer = AVPlayerLayer()
    private var looper: AVPlayerLooper?
    /// Whether the duck's layer shows, rather than the loop's; for tests too.
    private(set) var showsDuck = false

    var phase = MascotPhase.playing {
        didSet {
            guard phase != oldValue else { return }
            switch phase {
            case .playing: break
            case .leaving: leave()
            case .holding: hold()
            }
        }
    }

    var isVisible = true {
        didSet { if isVisible != oldValue { follow() } }
    }

    /// Whether each player plays, for tests.
    var isLooping: Bool { loopPlayer.rate != 0 }
    var isDucking: Bool { duckPlayer.rate != 0 }
    /// Whether the loop's layer still shows, under the duck's as it fades in; for tests.
    var showsLoop: Bool { loopLayer.opacity > 0 }

    init(intro: MascotIntro) {
        super.init(frame: .zero)
        wantsLayer = true
        for (player, layer) in [(loopPlayer as AVPlayer, loopLayer), (duckPlayer, duckLayer)] {
            player.isMuted = true
            player.allowsExternalPlayback = false
            player.preventsDisplaySleepDuringVideoPlayback = false
            layer.player = player
            layer.videoGravity = .resizeAspect
            layer.pixelBufferAttributes = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            self.layer?.addSublayer(layer)
        }
        // Drawn from the start, so its first frame is ready the moment the bird leaves.
        duckLayer.opacity = 0
        guard let intro = intro.url, let rest = Mascot.rest, let duck = Mascot.duck else { return }
        loopPlayer.insert(AVPlayerItem(url: intro), after: nil)
        looper = AVPlayerLooper(player: loopPlayer, templateItem: AVPlayerItem(url: rest), timeRange: .invalid,
                                existingItemsOrdering: .loopingItemsFollowExistingItems)
        duckPlayer.replaceCurrentItem(with: AVPlayerItem(url: duck))
        loopPlayer.play()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        loopLayer.frame = bounds
        duckLayer.frame = bounds
        CATransaction.commit()
    }

    /// Lets the players go, as the peek leaves.
    func stop() {
        looper?.disableLooping()
        looper = nil
        loopPlayer.pause()
        duckPlayer.pause()
        loopPlayer.removeAllItems()
        duckPlayer.replaceCurrentItem(with: nil)
    }

    private func leave() {
        showDuck()
        follow()
    }

    private func hold() {
        guard showsDuck else {
            // The duck's first frame is the rest pose: shown still, the loop stops for good.
            showDuck()
            return
        }
        if isVisible, duckPlayer.currentItem?.canPlayReverse == true {
            // Played back to its start, where it stops.
            duckPlayer.rate = -1
        } else {
            duckPlayer.pause()
            duckPlayer.seek(to: .zero)
        }
    }

    private func showDuck() {
        guard !showsDuck else { return }
        showsDuck = true
        loopPlayer.pause()
        // Covered from now on; its last loop empties the queue, which nobody sees.
        looper?.disableLooping()
        // The duck fades in on top, over the loop held where it stopped, so the bird stays whole throughout; the loop
        // goes once it's covered.
        CATransaction.begin()
        CATransaction.setAnimationDuration(Motion.Mascot.handover)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        CATransaction.setCompletionBlock { [loopLayer] in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            loopLayer.opacity = 0
            CATransaction.commit()
        }
        duckLayer.opacity = 1
        CATransaction.commit()
    }

    /// Plays what shows while someone can see the island, and holds it otherwise. Out of sight while backing up, the
    /// bird goes straight to its rest pose.
    private func follow() {
        guard isVisible else {
            loopPlayer.pause()
            duckPlayer.pause()
            if phase == .holding { duckPlayer.seek(to: .zero) }
            return
        }
        switch phase {
        case .playing: loopPlayer.play()
        case .leaving: duckPlayer.play()
        case .holding: break
        }
    }
}
