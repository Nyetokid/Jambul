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

    @Test func aMomentWorthItBringsTheBirdInATallerPeek() {
        let model = makeModel()
        activities.peek(peek(.timerDone))
        #expect(model.peek?.mascot == .timerDone)
        #expect(model.layout.size == CGSize(width: 340, height: 32 + IslandLayout.mascotPeekRoom))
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
        let view = MascotPlayerView(mascot: .timerDone)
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

    /// The duck's first frame is the rest pose, so holding from the loop shows it, still, and nothing plays any more.
    @Test func holdingFromTheLoopShowsTheRestPoseStill() {
        let view = MascotPlayerView(mascot: .needsYou)
        defer { view.stop() }
        view.phase = .holding
        #expect(view.showsDuck)
        #expect(!view.isLooping)
        #expect(!view.isDucking)
    }

    @Test func nobodyLookingHoldsThePlayer() {
        let view = MascotPlayerView(mascot: .limitBack)
        defer { view.stop() }
        view.isVisible = false
        #expect(!view.isLooping)
        view.isVisible = true
        #expect(view.isLooping)
        view.stop()
        #expect(!view.isLooping)
    }

    @Test func everyClipShipsWithTheApp() {
        for mascot in Mascot.allCases {
            #expect(mascot.intro != nil, "\(mascot)")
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

        let peekLength: [Mascot: Duration] = [
            .timerDone: TimerActivity.donePeekDuration, .needsYou: AgentActivity.requestPeekDuration,
            .limitBack: UsageActivity.warningPeekDuration, .newVersion: UpdateCheck.versionPeekDuration,
        ]
        let playerStart = 0.25
        for mascot in Mascot.allCases {
            let intro = try #require(mascot.intro)
            let introLength = try await AVURLAsset(url: intro).load(.duration).seconds
            let ducksAt = (try #require(peekLength[mascot]) - Motion.Mascot.duck) / .seconds(1)
            #expect(introLength + playerStart < ducksAt, "\(mascot)")
        }
    }

    /// The longest line beside the bird today, "is out"'s second, fits the room there with a little to spare.
    @Test func theLinesBesideTheBirdHaveRoom() {
        let room = 340 - IslandLayout.mascotTextInset - IslandLayout.peekInset
        let line = NSAttributedString(string: "Get it from the bird in the menu bar",
                                      attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium)])
        #expect(line.size().width + 4 <= room)
    }

    @Test func theSamplePeeksLastAsLongAsTheRealOnes() {
        #expect(Mascot.timerDone.samplePeek.duration == TimerActivity.donePeekDuration)
        #expect(Mascot.needsYou.samplePeek.duration == AgentActivity.requestPeekDuration)
        #expect(Mascot.limitBack.samplePeek.duration == UsageActivity.warningPeekDuration)
        #expect(Mascot.newVersion.samplePeek.duration == UpdateCheck.versionPeekDuration)
        for mascot in Mascot.allCases {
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
