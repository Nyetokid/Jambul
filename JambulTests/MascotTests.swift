import AppKit
import AVFoundation
import CoreGraphics
import Foundation
import Testing
@testable import Jambul

/// Si Jambul comes with a peek only when it may, ducks for the last moments of its peek, and its clips ship with the app
/// at the lengths the island counts on.
@MainActor
struct MascotTests {
    private let activities = ActivityCenter()

    private func makeModel() -> IslandModel {
        let model = IslandModel(notch: NotchMetrics(size: CGSize(width: 180, height: 32), compactHeight: 33),
                                activities: activities)
        model.reducesMotion = { false }
        return model
    }

    private func peek(_ mascot: Mascot?, duration: Duration = .seconds(5), mustBeSeen: Bool = false) -> Peek {
        Peek(symbol: "bell.fill", tint: .orange, title: "Timer done", duration: duration, mustBeSeen: mustBeSeen,
             source: "timer", mascot: mascot)
    }

    @Test func aMomentBringsTheBirdInATallerPeek() {
        let model = makeModel()
        activities.peek(peek(.timerDone))
        #expect(model.peek?.mascot == .timerDone)
        #expect(model.peek?.mascotIntro == .timer)
        #expect(model.layout.size == CGSize(width: 340, height: 32 + IslandLayout.mascotPeekRoom))
    }

    /// A peek handed to the island as it's made, as the previews do, never had a clip picked for it, so it shows plain,
    /// and at a plain peek's size: the bird's room and the bird come together or not at all.
    @Test func aPeekWithoutAClipIsLaidOutPlain() {
        let model = IslandModel(notch: NotchMetrics(size: CGSize(width: 180, height: 32), compactHeight: 33),
                                activities: activities, presentation: .peek, peek: peek(.timerDone))
        #expect(model.peek?.mascotIntro == nil)
        #expect(model.layout.size == IslandLayout(.peek, notch: model.notch, compactSlotWidth: nil).size)
    }

    @Test func everyMomentHasAClip() {
        for mascot in Mascot.allCases {
            #expect(!mascot.intros.isEmpty, "\(mascot)")
        }
    }

    /// A moment with several clips comes with another each time, never the same twice in a row, and uses them all.
    @Test func aMomentWithSeveralClipsTakesTurns() throws {
        let model = makeModel()
        let clock = TestClock()
        model.mascotClock = { clock.now }
        var picks = [0, 1, 1, 0, 1, 0].makeIterator()
        model.mascotPick = { _ in picks.next() ?? 0 }
        var shown: [MascotIntro] = []
        for _ in 0..<6 {
            activities.peek(peek(.done, duration: .seconds(4)))
            shown.append(try #require(model.peek?.mascotIntro))
            clock.now += IslandModel.mascotRest
        }
        #expect(Set(shown) == Set(Mascot.done.intros))
        for (before, after) in zip(shown, shown.dropFirst()) {
            #expect(before != after)
        }
    }

    /// Each moment keeps its own count, so two that share a clip, like a low battery and Keep Awake turning off with
    /// it, each bring the bird.
    @Test func momentsSharingAClipKeepTheirOwnCount() {
        let model = makeModel()
        activities.peek(peek(.batteryLow, mustBeSeen: true))
        #expect(model.peek?.mascotIntro == .sleepy)
        activities.peek(peek(.keepAwakeOff))
        #expect(model.peek?.mascot == .keepAwakeOff)
        #expect(model.peek?.mascotIntro == .sleepy)
    }

    /// The bird takes the icon's place, so a peek about an AI tool names it with its symbol beside the title, once
    /// for each tool, read out as its icon would read it.
    @Test func thePeekNamesItsAIToolsBesideTheBird() {
        #expect(Mascot.done.samplePeek.titleLogos.map(\.provider) == [.claude])
        #expect(Mascot.sessionsDone.samplePeek.titleLogos.map(\.provider) == [.claude, .codex, .antigravity])
        #expect(Mascot.usageHigh.samplePeek.titleLogos == [PeekLogo(provider: .codex, name: "Codex")])
        #expect(Mascot.timerDone.samplePeek.titleLogos.isEmpty)
        var twoClaudes = Mascot.sessionsDone.samplePeek
        twoClaudes.logos = [PeekLogo(provider: .claude, name: "Claude Code"), PeekLogo(provider: .claude, name: "Claude Code")]
        #expect(twoClaudes.titleLogos == [PeekLogo(provider: .claude, name: "Claude Code")])
    }

    /// A second session finishing as the first one's peek shows with the bird follows it, rather than take the bird
    /// away mid-peek, and comes without one, within the first one's ten minutes. Other news still takes over at once.
    @Test func newsOfTheSameKindFollowsTheBird() async throws {
        let model = makeModel()
        var first = peek(.done, duration: .milliseconds(400))
        var second = peek(.done, duration: .milliseconds(400))
        (first.source, first.topic, second.source, second.topic) = ("agent", "a", "agent", "b")
        activities.peek(first)
        #expect(model.peek?.mascotIntro != nil)
        activities.peek(second)
        #expect(model.peek?.id == first.id)
        try await waitUntil { model.peek?.id == second.id }
        #expect(model.peek?.mascotIntro == nil)

        var other = peek(.usageHigh, duration: .seconds(3))
        other.source = "usage.codex"
        activities.peek(other)
        #expect(model.peek?.id == other.id)
        #expect(model.peek?.mascotIntro == .hmm)
    }

    /// A clip forced for one peek, as the Debug menu does, stays with that peek: one that shows plain leaves nothing
    /// behind for the next bird.
    @Test func aForcedClipStaysWithItsPeek() {
        let model = makeModel()
        model.mascotPick = { _ in 0 }
        let sample = peek(.done)
        model.nextMascotIntro = (sample.id, .doneClap)
        model.showsMascot = false
        activities.peek(sample)
        #expect(model.peek?.mascotIntro == nil)

        model.showsMascot = true
        activities.peek(peek(.timerDone))
        #expect(model.peek?.mascotIntro == .timer)
        activities.peek(peek(.done))
        #expect(model.peek?.mascotIntro == .doneNod)
    }

    /// Only the island picks the clip: one sent along without a moment is dropped, and the peek shows plain.
    @Test func aClipWithoutAMomentShowsPlain() {
        let model = makeModel()
        var sent = peek(nil)
        sent.mascotIntro = .doneClap
        activities.peek(sent)
        #expect(model.peek?.mascotIntro == nil)
        #expect(model.layout.size == IslandLayout(.peek, notch: model.notch, compactSlotWidth: nil).size)
    }

    @Test func thePeekWithTheBirdFitsTheIslandsWindow() {
        let notch = NotchMetrics(size: CGSize(width: 180, height: 32), compactHeight: 33)
        let size = IslandLayout(.peek, notch: notch, compactSlotWidth: nil, peekHasMascot: true).size
        let canvas = IslandLayout.canvasSize(notch)
        #expect(size.width <= canvas.width)
        #expect(size.height <= canvas.height)
        // The bird stands inside the island, clear of the lines beside it.
        #expect(IslandLayout.mascotSize.height <= size.height)
        #expect(IslandLayout.mascotInset + IslandLayout.mascotSize.width <= IslandLayout.mascotTextInset)
    }

    @Test func turnedOffTheBirdLeavesAPlainPeek() {
        let model = makeModel()
        model.showsMascot = false
        activities.peek(peek(.timerDone))
        #expect(model.peek?.title == "Timer done")
        #expect(model.peek?.mascot == nil)
        #expect(model.peek?.mascotIntro == nil)
        #expect(model.layout.size == IslandLayout(.peek, notch: model.notch, compactSlotWidth: nil).size)
    }

    @Test func reduceMotionLeavesAPlainPeek() {
        let model = makeModel()
        model.reducesMotion = { true }
        activities.peek(peek(.needsYou))
        #expect(model.peek?.mascot == nil)
    }

    /// Out for a full-screen app, the island only shows news the owner must see, and keeps it plain.
    @Test func aPeekOutOverAFullScreenAppIsPlain() {
        let model = makeModel()
        model.isHidden = true
        activities.peek(peek(.timerDone, mustBeSeen: true))
        #expect(model.presentation == .peek)
        #expect(model.peek?.mascot == nil)
    }

    @Test func eachMomentBringsTheBirdOnceInTenMinutes() {
        let model = makeModel()
        let clock = TestClock()
        model.mascotClock = { clock.now }
        activities.peek(peek(.needsYou))
        #expect(model.peek?.mascot == .needsYou)

        clock.now += .seconds(9 * 60)
        activities.peek(peek(.needsYou))
        #expect(model.peek?.mascot == nil)
        // Another moment brings it all the same.
        activities.peek(peek(.timerDone))
        #expect(model.peek?.mascot == .timerDone)

        clock.now += .seconds(60)
        activities.peek(peek(.needsYou))
        #expect(model.peek?.mascot == .needsYou)
    }

    /// The screen locked while the bird was out, so nobody saw it: the peek comes back with it.
    @Test func aPeekBackAfterTheScreenLockedStillBringsTheBird() {
        let model = makeModel()
        let screen = TestScreen()
        model.canBeSeen = { screen.canBeSeen }
        activities.peek(peek(.timerDone, mustBeSeen: true))
        #expect(model.peek?.mascot == .timerDone)

        screen.canBeSeen = false
        model.islandWentOutOfSight()
        #expect(model.presentation == .idle)
        screen.canBeSeen = true
        model.visibilityMayHaveChanged()
        #expect(model.presentation == .peek)
        #expect(model.peek?.mascot == .timerDone)
    }

    /// Nobody saw the bird before the screen locked, so the peek comes back with the same clip, not the next one.
    @Test func aPeekBackAfterALockKeepsItsClip() throws {
        let model = makeModel()
        let screen = TestScreen()
        model.canBeSeen = { screen.canBeSeen }
        var picks = [2, 0].makeIterator()
        model.mascotPick = { _ in picks.next() ?? 0 }
        activities.peek(peek(.done, mustBeSeen: true))
        let first = try #require(model.peek?.mascotIntro)

        screen.canBeSeen = false
        model.islandWentOutOfSight()
        screen.canBeSeen = true
        model.visibilityMayHaveChanged()
        #expect(model.presentation == .peek)
        #expect(model.peek?.mascotIntro == first)
    }

    /// A timer never fires early, so however slow the machine, the bird can't start ducking before its time. The phases
    /// are recorded as they change: ducking lasts only 0.38 s, which a stalled machine could miss by looking.
    @Test func theBirdDucksForTheLastMomentsOfItsPeek() async throws {
        let model = makeModel()
        let phases = PhaseLog(model)
        let duration = Duration.milliseconds(700)
        let shown = ContinuousClock.now
        activities.peek(peek(.timerDone, duration: duration))
        #expect(model.mascotPhase == .playing)
        try await waitUntil { phases.entries.first != nil }
        #expect(phases.entries == [.leaving])
        #expect(try #require(phases.times.first) >= shown + duration - Motion.Mascot.duck)
        // The island still closes on time, and the next bird starts up.
        try await waitUntil { model.presentation == .idle }
        #expect(model.mascotPhase == .playing)
    }

    /// The pointer came for the peek, which then opens: the bird doesn't duck, and leaves with the rest of the peek.
    @Test func theBirdStaysWhenThePointerComesForThePeek() async throws {
        let model = makeModel()
        let phases = PhaseLog(model)
        // An intent far longer than any setting, so the checks below stay well clear of it on a machine that stalls.
        model.hoverIntent = .milliseconds(600)
        activities.peek(peek(.timerDone, duration: .milliseconds(450)))
        model.pointer(.island, isInside: true)
        // Past when the bird would have ducked.
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.presentation == .peek)
        try await waitUntil { model.presentation == .expanded }
        // Past its time under the pointer, it held still until the island opened.
        #expect(!phases.entries.contains(.leaving))
    }

    /// Clicked closed under the pointer, the island takes a peek at once, which then stays as long as the pointer rests
    /// on it: past the peek's time, the bird holds still rather than loop on.
    @Test func aPeekKeptUnderThePointerHoldsTheBirdStill() async throws {
        let model = makeModel()
        let phases = PhaseLog(model)
        model.pointer(.notch, isInside: true)
        model.clicked()
        model.clicked()
        #expect(model.presentation == .lifted)
        activities.peek(peek(.timerDone, duration: .milliseconds(450)))
        #expect(model.peek?.mascot == .timerDone)
        try await waitUntil { phases.entries == [.holding] }
        #expect(model.presentation == .peek)
    }

    /// A peek that grew under the pointer keeps its own time, so its bird ducks; the pointer moving on it then keeps the
    /// peek, and the bird comes back up rather than leave an empty corner.
    @Test func theBirdComesBackUpIfThePointerArrivesAsItDucks() async throws {
        let model = makeModel()
        let phases = PhaseLog(model)
        model.isPointerOnIsland = { true }
        activities.peek(peek(.timerDone, duration: .milliseconds(500)))
        try await waitUntil { phases.entries == [.leaving] }
        model.pointer(.island, isInside: true)
        try await waitUntil { phases.entries == [.leaving, .holding] }
        #expect(model.presentation == .peek)
    }

    @Test func aPeekReplacedAsTheBirdDucksStartsWithItsOwnBird() async throws {
        let model = makeModel()
        let phases = PhaseLog(model)
        activities.peek(peek(.timerDone, duration: .milliseconds(450)))
        try await waitUntil { phases.entries == [.leaving] }
        activities.peek(Peek(symbol: "hand.raised.fill", tint: .yellow, title: "Needs you · Jambul",
                             duration: .seconds(5), source: "agent", mascot: .needsYou))
        #expect(model.peek?.mascot == .needsYou)
        #expect(model.mascotPhase == .playing)
    }

    /// Counted from when the owner last saw the bird: a peek back after a lock restarts the count.
    @Test func aBirdSeenAgainAfterALockCountsFromThen() {
        let model = makeModel()
        let clock = TestClock()
        let screen = TestScreen()
        model.mascotClock = { clock.now }
        model.canBeSeen = { screen.canBeSeen }
        activities.peek(peek(.timerDone, mustBeSeen: true))
        screen.canBeSeen = false
        model.islandWentOutOfSight()
        clock.now += .seconds(15 * 60)
        screen.canBeSeen = true
        model.visibilityMayHaveChanged()
        #expect(model.peek?.mascot == .timerDone)

        clock.now += .seconds(60)
        activities.peek(peek(.timerDone))
        #expect(model.peek?.mascot == nil)
    }

    /// A peek shown plain because the bird had just been is judged again when it comes back after a lock.
    @Test func aPeekShownPlainGetsTheBirdBackOnceItsTimeIsUp() {
        let model = makeModel()
        let clock = TestClock()
        let screen = TestScreen()
        model.mascotClock = { clock.now }
        model.canBeSeen = { screen.canBeSeen }
        activities.peek(peek(.timerDone))
        clock.now += .seconds(60)
        activities.peek(peek(.timerDone, mustBeSeen: true))
        #expect(model.peek?.mascot == nil)

        screen.canBeSeen = false
        model.islandWentOutOfSight()
        clock.now += .seconds(30 * 60)
        screen.canBeSeen = true
        model.visibilityMayHaveChanged()
        #expect(model.presentation == .peek)
        #expect(model.peek?.mascot == .timerDone)
    }

    // MARK: The player

    @Test func thePlayerDucksOnceAndThenHoldsTheRestPose() {
        let view = MascotPlayerView(intro: .timer)
        defer { view.stop() }
        #expect(!view.showsDuck)
        #expect(view.isLooping)
        view.phase = .leaving
        #expect(view.showsDuck)
        #expect(!view.isLooping)
        #expect(view.isDucking)
        view.phase = .holding
        #expect(view.showsDuck)
        #expect(!view.isLooping)
    }

    /// The duck fades in over the loop rather than cut over in a frame: the loop can be up to 0.6 pt off the duck's
    /// first pose, mid-breath or mid-blink, which read as a hitch.
    @Test func theDuckFadesInOverTheLoop() {
        let view = MascotPlayerView(intro: .timer)
        defer { view.stop() }
        view.phase = .leaving
        #expect(view.showsDuck)
        #expect(view.showsLoop)
    }

    /// The duck's first frame is the rest pose, so holding from the loop shows it, still, and nothing plays any more.
    @Test func holdingFromTheLoopShowsTheRestPoseStill() {
        let view = MascotPlayerView(intro: .needs)
        defer { view.stop() }
        view.phase = .holding
        #expect(view.showsDuck)
        #expect(!view.isLooping)
        #expect(!view.isDucking)
    }

    @Test func nobodyLookingHoldsThePlayer() {
        let view = MascotPlayerView(intro: .back)
        defer { view.stop() }
        view.isVisible = false
        #expect(!view.isLooping)
        view.isVisible = true
        #expect(view.isLooping)
        view.stop()
        #expect(!view.isLooping)
    }

    @Test func everyClipShipsWithTheApp() {
        for intro in MascotIntro.allCases {
            #expect(intro.url != nil, "\(intro)")
        }
        #expect(Mascot.rest != nil)
        #expect(Mascot.duck != nil)
    }

    /// The island starts the duck this long before the peek closes, so the clip must take just as long. Each moment's
    /// own clip must be over by then, with room for its player taking a moment to start (cold, up to about 0.25 s).
    @Test func theClipsFitTheirPeeks() async throws {
        let duck = try #require(Mascot.duck)
        let duckLength = try await AVURLAsset(url: duck).load(.duration).seconds
        #expect(abs(duckLength - Motion.Mascot.duck / .seconds(1)) < 1.0 / 60)

        let playerStart = 0.25
        for mascot in Mascot.allCases {
            // As long as the real peek: theSamplePeeksLastAsLongAsTheRealOnes.
            let ducksAt = (mascot.samplePeek.duration - Motion.Mascot.duck) / .seconds(1)
            for intro in mascot.intros {
                let introLength = try await AVURLAsset(url: try #require(intro.url)).load(.duration).seconds
                #expect(introLength + playerStart < ducksAt, "\(mascot), \(intro)")
            }
        }
    }

    /// The room beside the bird is narrower than a plain peek's. A detail without room beside its title opens the
    /// second line instead, as a 12-hour clock's time does beside "Claude 95%"; every title fits on its own, with its
    /// AI tools' symbols; and the longest second line, "is out"'s, fits with a little to spare.
    @Test func theLinesBesideTheBirdHaveRoom() {
        let room = IslandLayout.mascotLinesRoom
        var urgent = Mascot.usageUrgent.samplePeek
        urgent.detail = "resets 10:42 PM"
        var out = Mascot.usageOut.samplePeek
        out.detail = "back at 10:42 PM"
        var memory = Mascot.outOfMemory.samplePeek
        memory.detail = "63.2 GB"
        for peek in Mascot.allCases.map(\.samplePeek) + [urgent, out, memory] {
            #expect(PeekLines.titleLineWidth(peek) <= room, "\(peek.title)")
        }
        #expect(PeekLines.arrangement(urgent, besideMascot: true) == (nil, "resets 10:42 PM"))
        #expect(PeekLines.arrangement(out, besideMascot: true) == (nil, "back at 10:42 PM"))
        let done = Mascot.done.samplePeek
        #expect(PeekLines.arrangement(done, besideMascot: true) == (done.detail, done.subtitle))
        // A plain peek has the room.
        #expect(PeekLines.arrangement(urgent, besideMascot: false) == ("resets 10:42 PM", nil))
        let line = NSAttributedString(string: "Get it from the bird in the menu bar",
                                      attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium)])
        #expect(line.size().width + 4 <= room)
    }

    @Test func theSamplePeeksLastAsLongAsTheRealOnes() {
        let real: [Mascot: Duration] = [
            .timerDone: TimerActivity.donePeekDuration, .needsYou: AgentActivity.requestPeekDuration,
            .asksYou: AgentActivity.requestPeekDuration, .limitBack: UsageActivity.warningPeekDuration,
            .newVersion: UpdateCheck.versionPeekDuration, .updateNotice: UpdateCheck.noticePeekDuration,
            .done: AgentActivity.donePeekDuration, .sessionsDone: AgentActivity.donePeekDuration,
            .sessionStopped: AgentActivity.stoppedPeekDuration, .usageHigh: UsageActivity.warningPeekDuration,
            .usageUrgent: UsageActivity.urgentPeekDuration, .usageOut: UsageActivity.urgentPeekDuration,
            .charging: BatteryActivity.peekDuration, .onBattery: BatteryActivity.peekDuration,
            .fullyCharged: BatteryActivity.peekDuration, .batteryLow: BatteryActivity.lowPeekDuration,
            .runningHot: SystemActivity.peekDuration, .tooHot: BatteryActivity.lowPeekDuration,
            .workingHard: SystemActivity.peekDuration, .outOfMemory: BatteryActivity.lowPeekDuration,
            .keepAwakeOff: KeepAwakeActivity.offPeekDuration, .prayer: PrayerActivity.peekDuration,
        ]
        for mascot in Mascot.allCases {
            #expect(mascot.samplePeek.duration == real[mascot], "\(mascot)")
            #expect(mascot.samplePeek.mascot == mascot)
        }
    }
}

/// Each phase the bird goes into, and when, as the model reports it.
@MainActor
private final class PhaseLog {
    private(set) var entries: [MascotPhase] = []
    private(set) var times: [ContinuousClock.Instant] = []

    init(_ model: IslandModel) {
        model.onMascotPhaseChange = { [unowned self] phase in
            entries.append(phase)
            times.append(.now)
        }
    }
}

/// The time the bird's visits are counted on, as a test moves it.
@MainActor
private final class TestClock {
    var now = ContinuousClock.now
}

/// Whether anyone can see the island, as a test sets it.
@MainActor
private final class TestScreen {
    var canBeSeen = true
}
