import AppKit
import AVFoundation
import SwiftUI

/// Si Jambul, the crested bird from Jambul's icon, rendered in 3D for the few peeks worth it. Each moment has a clip of
/// its own for the bird coming up over the island's edge; all of them end in the same pose, which a shared rest clip
/// loops while the peek stays and a shared duck clip ends. The clips are HEVC with alpha, at 2x.
enum Mascot: String, CaseIterable, Sendable {
    /// Startled, then points at "Timer done".
    case timerDone = "timer"
    /// Knocks on the ledge, then points at the session that waits.
    case needsYou = "needs"
    /// Hops for joy, then glances at the limit that's back.
    case limitBack = "back"
    /// Waves hello, then points at the new version.
    case newVersion = "update"

    var intro: URL? { Self.clip("intro-\(rawValue)") }
    static var rest: URL? { clip("rest") }
    static var duck: URL? { clip("duck") }

    private static func clip(_ name: String) -> URL? {
        Bundle.main.url(forResource: "mascot-\(name)", withExtension: "mov")
    }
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
        case .limitBack: "Limit Back"
        case .newVersion: "New Version"
        }
    }

    /// The moment's peek as it would come, for trying the bird on the notch.
    @MainActor var samplePeek: Peek {
        let source = "sample.mascot"
        return switch self {
        case .timerDone:
            Peek(symbol: "bell.fill", tint: .orange, title: "Timer done", detail: "25 min",
                 duration: TimerActivity.donePeekDuration, mustBeSeen: true, source: source, motion: .ring,
                 priority: .system, mascot: self)
        case .needsYou:
            Peek(symbol: "hand.raised.fill", tint: .yellow, title: "Needs you · Jambul", subtitle: "Edit IslandModel.swift",
                 duration: AgentActivity.requestPeekDuration, mustBeSeen: true, source: source, motion: .pulse,
                 priority: .request, mascot: self)
        case .limitBack:
            Peek(symbol: "gauge.with.dots.needle.0percent", tint: UsageProvider.claude.brandColor, title: "Claude is back",
                 detail: "limit reset", duration: UsageActivity.warningPeekDuration, source: source, logo: .claude,
                 progress: 0, motion: .bounce, mascot: self)
        case .newVersion:
            Peek(symbol: "arrow.down.circle.fill", tint: .purple, title: "Jambul 9.9.9 is out",
                 subtitle: "Get it from the bird in the menu bar", duration: UpdateCheck.versionPeekDuration, source: source,
                 mascot: self)
        }
    }
}
#endif

/// A peek with Si Jambul: the bird at the left, peeking over the island's bottom edge, which clips it, and the peek's
/// lines beside it, centered below the notch.
struct MascotPeekContent: View {
    let peek: Peek
    let mascot: Mascot
    let notch: NotchMetrics
    let phase: MascotPhase

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            MascotPlayer(mascot: mascot, phase: phase)
                .frame(width: IslandLayout.mascotSize.width, height: IslandLayout.mascotSize.height)
                .padding(.leading, IslandLayout.mascotInset)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                PeekLines(peek: peek)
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

/// Plays Si Jambul's clips as `phase` says: the moment's own as the peek comes out, then the shared rest clip over and
/// over while the peek stays, the duck as its time runs out, and the rest pose, still, once the peek outlives its time
/// under the pointer. Muted, it never keeps the display awake, and it holds still while nobody can see the island.
struct MascotPlayer: NSViewRepresentable {
    let mascot: Mascot
    let phase: MascotPhase
    @Environment(\.islandIsVisible) private var isVisible

    func makeNSView(context: Context) -> MascotPlayerView {
        MascotPlayerView(mascot: mascot)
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
/// - Leaving swaps the layers and plays the duck at once, rather than when a rest loop ends; the two clips start in the
///   same pose, so the swap doesn't show.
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

    init(mascot: Mascot) {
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
        guard let intro = mascot.intro, let rest = Mascot.rest, let duck = Mascot.duck else { return }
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        duckLayer.opacity = 1
        loopLayer.opacity = 0
        CATransaction.commit()
        loopPlayer.pause()
        // Hidden now; its last loop empties the queue, which nobody sees.
        looper?.disableLooping()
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
