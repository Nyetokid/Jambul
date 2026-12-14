import AppKit
import Observation
import os
import SwiftUI

enum IslandPresentation: Equatable {
    /// Hidden behind the physical notch.
    case idle
    /// A live activity rests beside the notch.
    case compact
    /// The pointer is resting on the island: a small lift hints that it can open.
    case lifted
    /// A short message, shown on its own and dismissed after a moment.
    case peek
    /// Fully open.
    case expanded
}

/// Parts of the screen that count as "on the island".
enum PointerRegion: Hashable {
    case notch, island
}

/// The session glyph that was beside the notch when opening began.
struct SessionGlyphFlight {
    let glyph: String
    let slotID: String
    let view: AnyView
    let leadingWidth: CGFloat
    let trailingWidth: CGFloat
}

/// The island's state machine. Views are a pure function of it; its windows only follow along, through
/// `onPresentationChange` and `onWillChange`.
///
/// Hovering opens the island after a short intent delay and leaving closes it. A click toggles it: opening skips
/// the intent delay, and closing folds it back to the lifted pill while the pointer stays, so it never vanishes
/// from under the pointer.
///
/// Peeks show while the island rests. One that arrives while the owner has the island open, or is about to open it,
/// waits, and shows as the island closes if it is still fresh by then. One the owner must see also waits while nobody
/// can see the island, until someone can, and never gives way to another activity's peek: those wait their turn.
///
/// The open island shows one activity's tab at a time. It first opens on the first tab, Home, and from then on on the
/// tab it showed last. Only a click changes the tab, on another tab or the shortcut on Home; activities starting, running
/// or ending leave it where it is.
@MainActor
@Observable
final class IslandModel {
    private(set) var presentation: IslandPresentation
    /// The live activities the island shows, the most important first. They change together with `presentation`, so
    /// both animate as one.
    private(set) var liveActivities: [any IslandActivity]
    private(set) var peek: Peek?
    private(set) var sessionGlyphFlight: SessionGlyphFlight?
    /// With more than two live, the one of those past the first that shows left of the notch now: they take turns
    /// there. Kept by its id, so it stays as others start, end or change places; nil shows the second.
    private(set) var compactTurnHolder: String?
    /// How many turns have been taken, for tests.
    @ObservationIgnored private(set) var compactTurn = 0
    /// The command page leaves the last tab alone, but that tab isn't visible while the page is up.
    private var lastTab: String?
    private(set) var commandPage: CommandActivity?
    var selectedTab: String? { commandPage == nil ? lastTab : nil }
    @ObservationIgnored var pointerOffsetFromCamera: @MainActor () -> CGFloat = { 0 }
    /// The side the shown tab's content came in from: the side its tab lies on, seen from the tab before it.
    private(set) var tabArrivesFrom = HorizontalEdge.trailing
    /// Whether a full-screen app has the screen, hiding the menu bar and its clock. The open island shows the time then.
    var isFullScreen = false
    /// Room kept beside the notch for the pointer. An activity that ends while the pointer rests on the lifted island or
    /// a peek would otherwise narrow the island out from under it; the room goes once the island settles or opens.
    private(set) var heldSlotWidth: CGFloat?
    /// The same on the left of the notch. Each side holds its own room, so neither moves under the pointer.
    private(set) var heldLeadingWidth: CGFloat?
    /// Whether anyone can see the island: not while the display sleeps or the screen is locked, nor while it rests hidden
    /// for a full-screen app. Views that redraw by themselves, like a countdown, hold still meanwhile.
    private(set) var isVisible = true
    var notch: NotchMetrics

    /// Called right before the presentation changes, so the window can prepare for it.
    @ObservationIgnored var onPresentationChange: (@MainActor (_ from: IslandPresentation, _ to: IslandPresentation) -> Void)?
    /// Called right before the model moves or resizes the island, with the presentation it will have, before any of the
    /// change is stored: the island's panel makes room for the motion first (`IslandPanelFitter`). Changes from outside
    /// the model, like the screen's notch or an activity's own slot width, don't come through here, and neither does a
    /// tab changing in the open island, which keeps its size.
    @ObservationIgnored var onWillChange: (@MainActor (_ next: IslandPresentation) -> Void)?
    /// How long each of the activities taking turns left of the notch shows there.
    @ObservationIgnored var compactTurnLength = Motion.compactTurn {
        didSet {
            // A turn already waiting starts over on the new length.
            turnTask?.cancel()
            turnTask = nil
            updateTurns()
        }
    }
    /// How long the pointer has to rest on the notch before the island opens.
    @ObservationIgnored var hoverIntent = HoverSpeed.normal.intent
    /// Whether anyone can see the island right now: not while the display sleeps or the screen is locked. Asked as
    /// each peek arrives, since the notifications that say so can come after it.
    @ObservationIgnored var canBeSeen: @MainActor () -> Bool = { true }
    /// Whether the pointer is over the island as it is drawn now. Asked as a peek appears: a peek can grow under a
    /// pointer, which only reports arriving once it moves.
    @ObservationIgnored var isPointerOnIsland: @MainActor () -> Bool = { false }
    /// Asked to watch the pointer, and to stop, while hover waits for it to leave a peek that appeared under it. A pointer
    /// never reported on the island can move off it without being reported leaving; the watch says so instead
    /// (`pointerIsOffIsland`).
    @ObservationIgnored var watchesPointer: (@MainActor (_ watching: Bool) -> Void)?
    /// True while the owner has the island hidden for a full-screen app. Only a peek they must see comes out then,
    /// and the window controller shows the island until it is back at rest.
    @ObservationIgnored var isHidden = false {
        didSet { updateVisibility() }
    }
    /// Whether peeks may bring Si Jambul (`Peek.mascot`): the owner's setting.
    var showsMascot = true
    /// Whether Reduce Motion is on, asked as each peek shows. The bird is all motion, so the plain peek shows then.
    @ObservationIgnored var reducesMotion: @MainActor () -> Bool = {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    /// The clock the time between the bird's visits is kept on; tests pass their own.
    @ObservationIgnored var mascotClock: @MainActor () -> ContinuousClock.Instant = { .now }
    /// Picks one of `count` clips for the bird to come up with; tests pass their own.
    @ObservationIgnored var mascotPick: @MainActor (_ count: Int) -> Int = { Int.random(in: 0..<$0) }
    /// What Si Jambul does in the peek showing now.
    private(set) var mascotPhase = MascotPhase.playing
    /// Called as the bird starts to duck or holds still, for tests: those phases can be over before a test looks.
    @ObservationIgnored var onMascotPhaseChange: (@MainActor (MascotPhase) -> Void)?

    private let center: ActivityCenter
    @ObservationIgnored private var pointerRegions: Set<PointerRegion> = []
    @ObservationIgnored private var expandTask: Task<Void, Never>?
    /// Closing once the pointer has left.
    @ObservationIgnored private var collapseTask: Task<Void, Never>?
    /// The next turn left of the notch coming up.
    @ObservationIgnored private var turnTask: Task<Void, Never>?
    /// The showing peek's own time running out.
    @ObservationIgnored private var peekTask: Task<Void, Never>?
    /// Set while the pointer is on the island without having come to open it: a click closed the island under it, or a
    /// peek appeared under it. Hover leaves the island alone until the pointer has really left.
    @ObservationIgnored private var hoverHeldOff = false {
        didSet { updatePointerWatch() }
    }
    /// Set for a peek that appeared under the pointer. The pointer didn't come for it, so leaving doesn't cut it short.
    @ObservationIgnored private var peekKeepsItsTime = false {
        didSet { updatePointerWatch() }
    }
    @ObservationIgnored private var isWatchingPointer = false
    /// Set when the display sleeps or the screen locks, until someone can see the island again. Taken at its word, since
    /// what `canBeSeen` reads can lag behind the notification.
    @ObservationIgnored private var isOutOfSight = false
    /// Whether peeks that aren't must-see could show at the last change of visibility, to tell the activities once they
    /// can again.
    @ObservationIgnored private var peeksCouldShow = true
    /// Set when the open island's content changes, until the next fresh click. The rest of a double click begun before
    /// was aimed at what was there before, like the second click on "25 min" landing on the timer that replaced it.
    @ObservationIgnored private var pressesAimAtOldContent = false
    @ObservationIgnored private var pressedIssue: UUID?
    /// Peeks waiting for their turn: the ones the owner must see first, the rest in the order they came.
    @ObservationIgnored private var waiting: [WaitingPeek] = []
    /// When the peek showing now is due to close, for lining up the next one behind it.
    @ObservationIgnored private var peekEnds: ContinuousClock.Instant?
    /// When each moment last brought Si Jambul, in which peek and with which clip: that peek shows the bird again if it
    /// comes back after the screen was locked, since nobody saw it, and the moment's next peek comes with another clip.
    @ObservationIgnored private var mascotVisits: [Mascot: (at: ContinuousClock.Instant, peek: UUID, intro: MascotIntro)]
        = [:]
    /// The peek showing now as it was sent, before the bird was taken out of it: back in line after the screen locks,
    /// it is judged again.
    @ObservationIgnored private var peekAsSent: Peek?
    /// The bird ducking as its peek's time runs out.
    @ObservationIgnored private var mascotTask: Task<Void, Never>?

    init(notch: NotchMetrics, activities: ActivityCenter, presentation: IslandPresentation? = nil, peek: Peek? = nil) {
        let live = activities.liveActivities
        self.notch = notch
        self.center = activities
        self.liveActivities = live
        self.peek = peek
        self.presentation = presentation ?? (live.isEmpty ? .idle : .compact)
        if self.presentation == .expanded { lastTab = tabOnOpening }
        activities.onLiveActivityChange = { [weak self] in self?.liveActivityDidChange() }
        activities.onPeek = { [weak self] in self?.show($0) }
        activities.onWithdrawPeeks = { [weak self] in self?.withdrawPeeks(from: $0, topic: $1) }
        activities.onResolvePeek = { [weak self] in self?.resolvePeek(from: $0, topic: $1) }
        activities.onCanShowPeeks = { [weak self] in self?.peeksCanShow ?? true }
        updateTurns()
    }

    /// Whether a peek that isn't must-see would show now: `show(_:)` drops it otherwise.
    private var peeksCanShow: Bool { !isOutOfSight && !isHidden && canBeSeen() }

    /// The most important live activity.
    var activity: (any IslandActivity)? { liveActivities.first }

    /// The activities beside the notch: the most important one, which keeps the right, and one other, whose glyph
    /// shows on the left. With more than two live, the others take turns there (`compactTurn`), so each is seen.
    var compactActivities: [any IslandActivity] {
        guard liveActivities.count > 2 else { return Array(liveActivities.prefix(2)) }
        let others = liveActivities.dropFirst()
        return [liveActivities[0], others.first { $0.id == compactTurnHolder } ?? liveActivities[1]]
    }

    /// Gives the next of the activities past the first its turn left of the notch, after the one showing there now.
    func takeNextCompactTurn() {
        let others = liveActivities.dropFirst().map(\.id)
        guard others.count > 1 else { return }
        let current = others.firstIndex { $0 == compactTurnHolder } ?? 0
        Logger.island.debug("next activity's turn beside the notch")
        compactTurn += 1
        withAnimation(Motion.tabStateChange) { compactTurnHolder = others[(current + 1) % others.count] }
    }

    var currentCommand: CommandActivity.Run? { center.commands?.current }

    /// The activities with a tab in the open island, in the order they were registered.
    var tabs: [any IslandActivity] { center.activities.filter(\.hasTab) }

    /// The width of the slot right of the notch: what the most important compact activity needs there, or the room
    /// held for the pointer if that is wider.
    var compactSlotWidth: CGFloat? {
        // The first activity's, whoever has the turn on the left: the island keeps its size as turns change.
        let own = liveActivities.first?.compactSlotWidth
        guard let heldSlotWidth else { return own }
        return max(heldSlotWidth, own ?? 0)
    }

    /// The width of the slot left of the notch: what the glyph there needs, the second activity's if there are two,
    /// or the room held for the pointer if that is wider. Each side is as wide as what it holds, so the island needn't
    /// be centered on the notch.
    var compactLeadingWidth: CGFloat? {
        // Every activity that takes a turn there fits, so the island keeps its size as they change.
        let own = liveActivities.count > 1 ? liveActivities.dropFirst().map(\.compactLeadingWidth).max()
            : liveActivities.first?.compactLeadingWidth
        guard let heldLeadingWidth else { return own }
        return max(heldLeadingWidth, own ?? 0)
    }

    /// The island's size and corners as it is drawn now, for the view and for finding the pointer on it alike.
    var layout: IslandLayout {
        IslandLayout(presentation, notch: notch, compactSlotWidth: compactSlotWidth,
                     compactLeadingWidth: compactLeadingWidth,
                     peekHasSubtitle: presentation == .peek && peek?.subtitle != nil,
                     peekHasMascot: presentation == .peek && peek?.mascotIntro != nil,
                     showsClock: presentation == .expanded && isFullScreen)
    }

    /// Home also offers a running command that doesn't currently have a turn beside the notch.
    func selectFromHome(_ id: String) {
        guard id == CommandActivity.source else {
            selectTab(id, replacingWhatWasClicked: true)
            return
        }
        guard presentation == .expanded, let commands = center.commands, commands.isLive else { return }
        pressesAimAtOldContent = true
        withAnimation(Motion.tabChange) { commandPage = commands }
    }

    /// Shows another activity's tab in the open island, from a click on its tab or Home's shortcut. The island
    /// opens on it from then on, until another is chosen.
    /// - Parameter replacingWhatWasClicked: The click came from the content below the notch, like Home's shortcut, which
    ///   the tab now replaces under the pointer. The rest of a double click begun there would land on the tab, so it is
    ///   ignored, as when a control gives way to another (`acceptsPress`). A tab's own button stays where it is.
    func selectTab(_ id: String, replacingWhatWasClicked: Bool = false) {
        let tabs = self.tabs
        guard let next = tabs.firstIndex(where: { $0.id == id }) else { return }
        guard presentation == .expanded, id != selectedTab else { return }
        let current = tabs.firstIndex { $0.id == selectedTab } ?? next
        if id != PrayerActivity.source { Logger.island.notice("tab → \(id, privacy: .public)") }
        if replacingWhatWasClicked { pressesAimAtOldContent = true }
        withAnimation(Motion.tabChange) {
            tabArrivesFrom = next > current ? .trailing : .leading
            commandPage = nil
            lastTab = id
        }
        clearVisibleTabNews()
    }

    func pointer(_ region: PointerRegion, isInside: Bool) {
        if isInside {
            pointerRegions.insert(region)
        } else {
            pointerRegions.remove(region)
        }
        if pointerRegions.isEmpty { pointerLeft() } else { pointerArrived() }
    }

    /// The pointer watch saw the pointer away from the island. A pointer under a peek it never came for has now left it,
    /// so coming back to the peek is coming for it.
    func pointerIsOffIsland() {
        // A pointer the island knows about reports leaving on its own.
        guard hoverHeldOff, peekKeepsItsTime, pointerRegions.isEmpty else { return }
        Logger.island.notice("pointer moved off a peek it never came for")
        hoverHeldOff = false
    }

    /// Asked before each press on the island or the notch reaches it. A fresh click always counts; the rest of a double
    /// click begun before the open island's content changed doesn't, since it was aimed at what was there before.
    func acceptsPress(clickCount: Int) -> Bool {
        guard clickCount > 1 else {
            pressesAimAtOldContent = false
            pressedIssue = commandPage?.problems.first?.id
            return true
        }
        // Dismiss can replace a row without changing which activities are live.
        if let commandPage, commandPage.problems.first?.id != pressedIssue { pressesAimAtOldContent = true }
        if pressesAimAtOldContent {
            Logger.island.notice("press ignored: the rest of a double click on content that has changed")
        }
        return !pressesAimAtOldContent
    }

    /// Toggles the island. Closing folds it back to the lifted pill while the pointer is still on it, and hover
    /// leaves it closed until the pointer goes away; another click opens it again.
    func clicked() {
        Logger.island.notice("click while \(String(describing: self.presentation), privacy: .public)")
        cancelPendingTransitions()
        if presentation == .expanded {
            if pointerRegions.isEmpty {
                settle()
            } else {
                hoverHeldOff = true
                present(.lifted)
            }
        } else {
            hoverHeldOff = false
            present(.expanded, page: commandAtPointer())
        }
    }

    /// VoiceOver can activate an indicator without moving the physical pointer over its slot.
    func openCommandPage() {
        guard presentation == .compact || presentation == .lifted || (presentation == .peek && peek?.isCommandDeparture == true),
              let commands = center.commands, commands.isLive else { return }
        cancelPendingTransitions()
        hoverHeldOff = false
        present(.expanded, page: commands)
    }

    /// Forgets the pointer and settles the island at rest, for when its windows go away. A peek the owner must see,
    /// showing or waiting, still comes out, as it does while the island is hidden.
    func reset() {
        pointerRegions.removeAll()
        cancelPendingTransitions()
        keepUnseenNews()
        present(resting)
        if canBeSeen(), let next = nextWaitingPeek() { presentPeek(next) }
    }

    func show(_ peek: Peek) {
        if let expires = peek.expiresAt, expires <= .now { return }
        // Newer news from the same activity, on the same topic, replaces any still waiting.
        waiting.removeAll { $0.peek.isSameNews(as: peek) }
        // With nobody to see it, a peek the owner must see waits for them, and any other would be missed anyway.
        guard canBeSeen() else {
            if peek.mustBeSeen { line(up: peek, until: nil) }
            return
        }
        guard !isHidden || peek.mustBeSeen else { return }
        if presentation == .expanded, peek.priority == .request, sessionRequestIsVisible(peek) { return }
        if presentation == .peek, let showing = self.peek, !showing.isSameNews(as: peek),
           showing.mustBeSeen || showing.mascotIntro != nil && showing.mascot == peek.mascot
            || (!showing.isCommandDeparture && !peek.mustBeSeen && (peek.expiresAt != nil || showing.expiresAt != nil)) {
            // Never cut short a peek the owner must see: this one follows it. Nor a bird for news of the same kind, like
            // a second session finishing as the first one's peek shows: within its ten minutes the newer one would come
            // without the bird, taking it away mid-peek. A reminder and other news arriving together on unlock
            // also take turns, rather than reporting both as seen in a single frame.
            line(up: peek, until: peek.mustBeSeen ? nil : max(peekEnds ?? .now, .now) + peek.duration)
            return
        }
        // Don't interrupt someone who is looking at the island, or whose hover is about to open it: the peek waits
        // until it closes. Replacing the peek under the pointer would only flash it before the island opens. A lifted
        // island that isn't about to open, as after a click closed it, takes the peek at once, since it only grows from
        // there; unless others are waiting, which go first.
        let liftedAndFree = presentation == .lifted && expandTask == nil && waiting.isEmpty
        guard isResting || (presentation == .peek && expandTask == nil) || liftedAndFree else {
            // Shows as the island closes. News about what the island shows, like the timer ending on its tab, was
            // seen there and only keeps for its own time; other news the owner must see waits as long as it takes.
            // Open, the island shows one tab, so a live activity on another tab hasn't been seen.
            let isAboutWhatShows = presentation == .expanded
                ? (peek.priority == .request ? sessionRequestIsVisible(peek) : selectedTab == peek.source)
                : liveActivities.contains { $0.id == peek.source }
            line(up: peek, until: peek.mustBeSeen && !isAboutWhatShows ? nil : .now + peek.duration,
                 seenOnItsTab: presentation == .expanded && isAboutWhatShows)
            return
        }
        presentPeek(peek)
    }

    /// Drops the peeks from `source` still waiting, or only those about `topic`; one showing stays for its time.
    func withdrawPeeks(from source: String, topic: String? = nil) {
        waiting.removeAll { $0.peek.source == source && (topic == nil || $0.peek.topic == topic) }
    }

    private func resolvePeek(from source: String, topic: String) {
        guard presentation == .peek, let peek, peek.priority == .request,
              peek.source == source, peek.topic == topic else { return }
        if expandTask == nil { settle() }
    }

    private func sessionRequestIsVisible(_ peek: Peek) -> Bool {
        guard selectedTab == peek.source, let topic = peek.topic,
              let agent = center.activities.first(where: { $0.id == peek.source }) as? AgentActivity else { return false }
        return agent.visibleSessions(in: agent.shownSessions).contains { $0.id == topic }
    }

    private func clearVisibleTabNews() {
        waiting.removeAll { entry in
            if entry.peek.source == PrayerActivity.source { return selectedTab == entry.peek.source }
            return entry.peek.priority == .request && sessionRequestIsVisible(entry.peek)
        }
    }

    /// Shows the next waiting peek if someone can see the island now and it is at rest. Called whenever that may have
    /// changed, such as when the display wakes or the screen unlocks.
    func visibilityMayHaveChanged() {
        isOutOfSight = !canBeSeen()
        updateVisibility()
        guard isResting, !isOutOfSight, let next = nextWaitingPeek() else { return }
        presentPeek(next)
    }

    /// Nobody can see the island any more: the screen locked, the display slept. Peeks the owner must see wait for them
    /// again, a showing one too, to show in full once someone can; the others would be missed anyway.
    func islandWentOutOfSight() {
        isOutOfSight = true
        updateVisibility()
        keepUnseenNews()
        guard presentation == .peek, peek?.mustBeSeen == true else { return }
        cancelPendingTransitions()
        present(resting)
    }

    /// At rest, a peek can show without interrupting anyone.
    var isResting: Bool { presentation == .idle || presentation == .compact }

    private func updateVisibility() {
        // Hidden for a full-screen app, the island still shows while it is out for a peek, and while that is open.
        let visible = !isOutOfSight && (!isHidden || !isResting)
        if visible != isVisible { isVisible = visible }
        // Peeks can reach someone again: tell the activities a turn later, once must-see news that waited is out, so
        // what they send follows it rather than cutting it short.
        let peeksCanShowNow = !isOutOfSight && !isHidden
        if peeksCanShowNow != peeksCouldShow {
            peeksCouldShow = peeksCanShowNow
            if peeksCanShowNow { Task { [center] in center.peeksCanShowAgain() } }
        }
        updateTurns()
    }

    /// Lets the activities past the first take turns left of the notch, only while more than two are live and the
    /// island rests beside the notch where someone can see it. Under the pointer, open or out of sight, whoever shows
    /// there stays, and nothing wakes Jambul.
    private func updateTurns() {
        let takesTurns = liveActivities.count > 2 && presentation == .compact && isVisible
        guard takesTurns != (turnTask != nil) else { return }
        turnTask?.cancel()
        turnTask = nil
        guard takesTurns else { return }
        turnTask = Task { [weak self] in
            while let length = self?.compactTurnLength {
                // A turn may come a little late, so the system can line it up with other work.
                try? await Task.sleep(for: length, tolerance: min(Motion.compactTurnTolerance, length / 10))
                guard !Task.isCancelled, let self else { return }
                self.takeNextCompactTurn()
            }
        }
    }

    /// Watches the pointer only while hover waits for it to leave a peek it never came for.
    private func updatePointerWatch() {
        let watch = hoverHeldOff && peekKeepsItsTime
        guard watch != isWatchingPointer else { return }
        isWatchingPointer = watch
        watchesPointer?(watch)
    }

    /// Must-see news waits indefinitely. An unseen reminder keeps its own absolute expiry, even across a lock.
    private func keepUnseenNews() {
        waiting = waiting.filter { $0.peek.mustBeSeen || $0.peek.expiresAt != nil }
            .map { WaitingPeek(peek: $0.peek, until: nil) }
        if presentation == .peek, let peek, peek.mustBeSeen {
            let sent = peekAsSent?.id == peek.id ? peekAsSent ?? peek : peek
            waiting.insert(WaitingPeek(peek: sent, until: nil), at: 0)
        }
    }

    /// Puts `peek` in line, behind the others the owner must see if it is one, otherwise at the back. With no deadline
    /// it waits as long as it takes.
    private func line(up peek: Peek, until: ContinuousClock.Instant?, seenOnItsTab: Bool = false) {
        let entry = WaitingPeek(peek: peek, until: peek.expiresAt == nil ? until : nil, seenOnItsTab: seenOnItsTab)
        if peek.mustBeSeen, let firstOther = waiting.firstIndex(where: {
            !$0.peek.mustBeSeen || $0.peek.priority.rawValue < peek.priority.rawValue
        }) {
            waiting.insert(entry, at: firstOther)
        } else {
            waiting.append(entry)
        }
    }

    /// The island closing is when waiting peeks are judged: those still fresh then show in turn after `first`. One that
    /// only keeps for a while keeps it from when its turn comes, rather than spend it behind the ones ahead, like Keep
    /// Awake's turning off behind the low-battery warning that turned it off.
    private func giveWaitingPeeksTheirTurn(after first: Peek) {
        var turn = ContinuousClock.now + first.duration
        waiting = waiting.map { entry in
            defer { turn += entry.peek.duration }
            return WaitingPeek(peek: entry.peek, until: entry.until.map { _ in turn + entry.peek.duration },
                               seenOnItsTab: entry.seenOnItsTab)
        }
    }

    /// The first waiting peek still worth showing, dropping any whose time has passed.
    private func nextWaitingPeek() -> Peek? {
        let now = ContinuousClock.now
        let wallClock = Date.now
        waiting.removeAll { entry in
            if let expires = entry.peek.expiresAt, expires <= wallClock { return true }
            return entry.until.map { $0 <= now } ?? false
        }
        guard let first = waiting.first, first.peek.expiresAt == nil || peeksCanShow else { return nil }
        return waiting.removeFirst().peek
    }

    /// Shows `peek` from whatever the island shows now, and closes it after its duration.
    private func presentPeek(_ peek: Peek, alongside changes: () -> Void = {}) {
        // Only a pending close gives way; a hover in progress still opens the island.
        collapseTask?.cancel()
        peekTask?.cancel()
        let sent = peek
        let peek = withMascotIfItMayShow(peek)
        present(.peek) {
            changes()
            self.peek = peek
            self.peekAsSent = sent
            self.mascotPhase = .playing
        }
        letMascotLeave(peek)
        defer { center.peekWasShown(peek) }
        // A pointer the peek grew under didn't come for it, and only reports arriving once it moves. Any other pointer
        // has gone, even if a close it started was just cancelled, so hover counts for it.
        peekKeepsItsTime = !pointerRegions.isEmpty || isPointerOnIsland()
        hoverHeldOff = peekKeepsItsTime
        if peekKeepsItsTime { Logger.island.notice("peek came under the pointer") }
        peekEnds = .now + peek.duration
        peekTask = Task { [weak self] in
            // Without a tolerance the system may stretch a 5 s peek by half a second (measured: 342 ms).
            try? await Task.sleep(for: peek.duration, tolerance: Motion.timerTolerance)
            // Only a peek closes this way, never an island that has opened since, and never from under the pointer:
            // one resting on the peek keeps it, or hovers it open.
            guard !Task.isCancelled, let self, presentation == .peek else { return }
            guard pointerRegions.isEmpty else {
                // Kept under the pointer, the bird holds still in its rest pose, coming back up if it had started to
                // duck, rather than loop on for as long as the pointer rests there.
                if self.peek?.mascotIntro != nil { changeMascotPhase(to: .holding) }
                return
            }
            settle()
        }
    }

    private var resting: IslandPresentation { liveActivities.isEmpty ? .idle : .compact }

    /// How long a moment waits before it brings Si Jambul again, so sessions that keep finishing or asking don't keep
    /// the bird popping up.
    static let mascotRest: Duration = .seconds(10 * 60)

    /// `peek` as it shows: with Si Jambul only when the owner wants the bird, Reduce Motion is off, the island isn't
    /// out for a full-screen app, and the same moment hasn't brought the bird in a while, unless in this very peek.
    private func withMascotIfItMayShow(_ peek: Peek) -> Peek {
        var plain = peek
        plain.mascot = nil
        plain.mascotIntro = nil
        guard let mascot = peek.mascot else { return plain }
        let now = mascotClock()
        let visit = mascotVisits[mascot]
        let isRepeat = visit.map { $0.peek != peek.id && $0.at.duration(to: now) < Self.mascotRest } ?? false
        guard showsMascot, !reducesMotion(), !isHidden, !isRepeat else { return plain }
        let intro = visit.flatMap { $0.peek == peek.id ? $0.intro : nil }
            ?? nextIntro(for: mascot, after: visit?.intro, peek: peek.id)
        // A clip missing from the app would leave the bird's room empty.
        guard intro.url != nil else { return plain }
        var shown = peek
        shown.mascotIntro = intro
        // Counted from the latest time the owner saw it, the same peek back after a lock too.
        mascotVisits[mascot] = (now, peek.id, intro)
        if mascot != .prayer {
            Logger.island.notice("Si Jambul, \(mascot.rawValue, privacy: .public) (\(intro.rawValue, privacy: .public))")
        }
        return shown
    }

    /// One of the moment's clips, other than the one it came with last time, so a moment with several takes turns
    /// without repeating itself.
    private func nextIntro(for mascot: Mascot, after last: MascotIntro?, peek: UUID) -> MascotIntro {
        #if DEBUG
        if let forced = nextMascotIntro, forced.peek == peek {
            nextMascotIntro = nil
            return forced.intro
        }
        #endif
        let intros = mascot.intros
        let others = intros.filter { $0 != last }
        let choices = others.isEmpty ? intros : others
        return choices[min(max(mascotPick(choices.count), 0), choices.count - 1)]
    }

    /// Lets the bird duck below the edge for the last moments of its peek, which closes as it disappears. Under the
    /// pointer then, the peek stays, and so does the bird, until it leaves with the rest of the peek.
    private func letMascotLeave(_ peek: Peek) {
        mascotTask?.cancel()
        guard peek.mascotIntro != nil else { return }
        let id = peek.id
        mascotTask = Task { [weak self] in
            try? await Task.sleep(for: peek.duration - Motion.Mascot.duck, tolerance: Motion.timerTolerance)
            guard !Task.isCancelled, let self, presentation == .peek, self.peek?.id == id, pointerRegions.isEmpty,
                  expandTask == nil else { return }
            changeMascotPhase(to: .leaving)
        }
    }

    private func changeMascotPhase(to phase: MascotPhase) {
        guard phase != mascotPhase else { return }
        mascotPhase = phase
        onMascotPhaseChange?(phase)
    }

    #if DEBUG
    /// The clip the bird comes up with in the given peek, whatever its moment, for trying each on the notch.
    @ObservationIgnored var nextMascotIntro: (peek: UUID, intro: MascotIntro)?

    /// Forgets when each moment last brought the bird, for trying them on the notch one after another.
    func forgetMascotVisits() {
        mascotVisits.removeAll()
    }
    #endif

    /// The tab the island opens on: the one it showed last, and the first time the first, Home. What is live doesn't
    /// pull it anywhere: it already shows beside the notch, and its symbol among the tabs keeps its color.
    private var tabOnOpening: String? {
        let tabs = self.tabs
        if let lastTab, tabs.contains(where: { $0.id == lastTab }) { return lastTab }
        return tabs.first?.id
    }

    /// Read the slots when the hover begins, before an activity can give its place to another.
    private func commandAtPointer() -> CommandActivity? {
        guard let commands = center.commands, commands.isLive else { return nil }
        if presentation == .peek {
            return peek?.isCommandDeparture == true && !pointerRegions.contains(.notch) ? commands : nil
        }
        guard presentation == .compact || presentation == .lifted else { return nil }
        let x = pointerOffsetFromCamera()
        let half = notch.size.width / 2
        if x < -half, compactActivities.last is CommandActivity { return commands }
        if x >= half, compactActivities.first is CommandActivity { return commands }
        return nil
    }

    private func pointerArrived() {
        collapseTask?.cancel()
        switch presentation {
        case .idle, .compact:
            present(.lifted)
            scheduleExpand()
        case .lifted, .peek:
            if expandTask == nil, !hoverHeldOff { scheduleExpand() }
        case .expanded:
            break
        }
    }

    private func pointerLeft() {
        cancelExpand()
        guard !isResting else { return }
        collapseTask?.cancel()
        collapseTask = Task { [weak self] in
            try? await Task.sleep(for: Motion.exitGrace, tolerance: Motion.timerTolerance)
            guard !Task.isCancelled, let self else { return }
            // The pointer has really gone, so hover counts again.
            hoverHeldOff = false
            // A peek that grew under the pointer keeps its own time, unless that ran out while the pointer rested on it.
            if presentation == .peek, peekKeepsItsTime, let peekEnds, peekEnds > .now { return }
            settle()
        }
    }

    /// Closes the island, showing a held peek on the way if it is still fresh. The island never vanishes from under a
    /// resting pointer: while a hover is about to open it, it stays as it is, and otherwise it stops at the lifted pill.
    /// Today nothing settles the island with the pointer on it: the pointer's arrival cancels a pending close, and a
    /// peek whose time runs out under the pointer stays. The pointer checks keep the promise should a new path ever
    /// settle it anyway.
    private func settle() {
        let isClosing = presentation != .peek
        if presentation == .expanded { clearVisibleTabNews() }
        if canBeSeen(), let next = nextWaitingPeek() {
            if isClosing { giveWaitingPeeksTheirTurn(after: next) }
            presentPeek(next)
            return
        }
        if pointerRegions.isEmpty {
            present(resting)
        } else if expandTask == nil {
            present(.lifted)
            if !hoverHeldOff { scheduleExpand() }
        }
    }

    private func liveActivityDidChange() {
        let live = center.liveActivities
        guard live.map(\.id) != liveActivities.map(\.id) else { return }
        // A departure is only useful now. Never queue it behind news or take over an open island.
        if isResting, !liveActivities.contains(where: { $0 is CommandActivity }),
           let departure = center.commands?.departure, peeksCanShow, waiting.isEmpty {
            presentPeek(departure) { self.liveActivities = live }
            return
        }
        let next: IslandPresentation = isResting ? (live.isEmpty ? .idle : .compact) : presentation
        if next == .expanded { pressesAimAtOldContent = true }
        // A pointer resting on the lifted island or a peek keeps the old activity's room, so the island doesn't narrow
        // from under it.
        let holds = !pointerRegions.isEmpty && (next == .lifted || next == .peek)
        let room = holds ? compactSlotWidth : nil, leadingRoom = holds ? compactLeadingWidth : nil
        present(next) {
            if let room { self.heldSlotWidth = room }
            if let leadingRoom { self.heldLeadingWidth = leadingRoom }
            self.liveActivities = live
        }
    }

    private func scheduleExpand() {
        let intent = hoverIntent
        let page = commandAtPointer()
        expandTask = Task { [weak self] in
            try? await Task.sleep(for: intent, tolerance: Motion.timerTolerance)
            guard !Task.isCancelled, let self else { return }
            expandTask = nil
            // A close still pending would otherwise fold the island under the pointer.
            collapseTask?.cancel()
            present(.expanded, page: page)
        }
    }

    private func cancelExpand() {
        expandTask?.cancel()
        expandTask = nil
    }

    private func cancelPendingTransitions() {
        cancelExpand()
        collapseTask?.cancel()
    }

    private func present(_ next: IslandPresentation, page: CommandActivity? = nil, alongside changes: () -> Void = {}) {
        // The island window stops tracking the pointer once idle, so it can't report leaving.
        if next == .idle { pointerRegions.remove(.island) }
        // Back at rest, nothing holds off hover any more; the pointer leaving clears it too (`pointerLeft`).
        if next == .idle || next == .compact { hoverHeldOff = false }
        // Only the open island's new content needs guarding, so the guard ends when the island closes.
        if next != .expanded { pressesAimAtOldContent = false }
        // A peek's own time ends with the peek, and so does its bird's.
        if next != .peek {
            peekTask?.cancel()
            mascotTask?.cancel()
            peekKeepsItsTime = false
        }
        if next != presentation {
            Logger.island.notice("""
                \(String(describing: self.presentation), privacy: .public) → \(String(describing: next), privacy: .public)
                """)
            onPresentationChange?(presentation, next)
        }
        onWillChange?(next)
        let opening = next == .expanded && presentation != .expanded
        let sessionFlight = opening ? captureSessionGlyph() : nil
        withAnimation(Motion.animation(from: presentation, to: next)) {
            // At rest or open, the island no longer keeps room for the pointer.
            if next != .lifted && next != .peek { (heldSlotWidth, heldLeadingWidth) = (nil, nil) }
            // The next bird starts up.
            if next != .peek, mascotPhase != .playing { mascotPhase = .playing }
            changes()
            // Opening on the tab it showed last, or the first time on the first.
            if opening {
                sessionGlyphFlight = sessionFlight
                lastTab = tabOnOpening
                commandPage = page
            } else if next != .expanded {
                commandPage = nil
                sessionGlyphFlight = nil
            }
            presentation = next
        }
        if opening {
            if let selectedTab, selectedTab != PrayerActivity.source {
                Logger.island.notice("opened on the \(selectedTab, privacy: .public) tab")
            }
            clearVisibleTabNews()
            // Open, the island shows one tab. News the owner must see about anything else hasn't been seen, so it waits
            // as long as it takes, even if it lined up while the hover was about to open the island, when all that was
            // live still showed beside the notch. News the owner saw on its own tab before stays seen.
            waiting = waiting.map { entry in
                let isAboutOtherContent = entry.peek.priority == .request || entry.peek.source != selectedTab
                guard entry.peek.mustBeSeen, !entry.seenOnItsTab, isAboutOtherContent else { return entry }
                return WaitingPeek(peek: entry.peek, until: nil)
            }
        }
        // Hidden for a full-screen app, the island is only on screen while it is out.
        updateVisibility()
    }

    private func captureSessionGlyph() -> SessionGlyphFlight? {
        guard presentation == .compact || presentation == .lifted else { return nil }
        let compact = compactActivities
        guard let agent = compact.last as? AgentActivity, let glyph = agent.compactGlyph,
              let leadingWidth = compactLeadingWidth, let trailingWidth = compactSlotWidth else { return nil }
        return SessionGlyphFlight(glyph: glyph, slotID: CompactContent.leadingID(of: compact),
                                  view: AnyView(agent.compactLeading), leadingWidth: leadingWidth,
                                  trailingWidth: trailingWidth)
    }
}

extension IslandModel {
    /// Register once. Changing cities never changes the tab order or starts a second scheduler.
    func installPrayer(preferences: Preferences, store: PrayerStore = PrayerStore(),
                       now: @escaping () -> Date = Date.init,
                       playSound: @escaping () -> Void = { Feedback.play("Glass") }) -> PrayerActivity {
        if let existing = center.activities.first(where: { $0 is PrayerActivity }) as? PrayerActivity { return existing }
        let prayer = PrayerActivity(store: store, now: now, canShow: { [weak self] in
            self?.peeksCanShow == true
        }, announce: { [weak self] reminder in
            guard let self, presentation != .expanded || selectedTab != PrayerActivity.source else { return false }
            let news = reminder.peek
            center.peek(news)
            return presentation == .peek && peek?.id == news.id
        }, withdraw: { [weak self] in
            guard let self else { return }
            withdrawPeeks(from: PrayerActivity.source)
            if presentation == .peek, peek?.source == PrayerActivity.source {
                cancelExpand()
                settle()
            }
        }, playSound: playSound)
        center.register(prayer)
        let previous = center.onPeeksCanShowAgain
        center.onPeeksCanShowAgain = { [weak self, weak prayer] in
            previous?()
            prayer?.peeksCanShowAgain()
            // Leaving a hidden full-screen space doesn't deliver an unlock notification.
            if let self, isResting, peeksCanShow, let next = nextWaitingPeek() { presentPeek(next) }
        }
        preferences.onPrayerChange = { [weak self, weak prayer] settings in
            guard let self, let prayer else { return }
            let hadTab = prayer.hasTab
            prayer.configure(settings)
            guard hadTab != prayer.hasTab else { return }
            if presentation == .expanded { pressesAimAtOldContent = true }
            if lastTab == prayer.id, !prayer.hasTab { lastTab = tabs.first?.id }
        }
        prayer.configure(preferences.prayer.settings)
        return prayer
    }
}

/// A peek waiting for its turn, and until when it stays worth showing; with no deadline, as long as it takes.
private struct WaitingPeek {
    var peek: Peek
    var until: ContinuousClock.Instant?
    /// Lined up while the open island showed its activity's tab, so the owner saw the news there: it keeps its deadline,
    /// whichever tab the island opens on next.
    var seenOnItsTab = false
}
