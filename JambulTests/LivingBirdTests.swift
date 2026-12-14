import AppKit
import SwiftUI
import Testing
@testable import Jambul

@MainActor
struct LivingBirdTests {
    private let rest = BirdAttention()

    private func animations(_ layer: CALayer) -> Set<String> {
        var keys = Set(layer.animationKeys() ?? [])
        for child in layer.sublayers ?? [] { keys.formUnion(animations(child)) }
        return keys
    }

    @Test func movingAcrossTheFenceDoesNotReplayTheGreeting() throws {
        let view = BirdView(frame: CGRect(x: 0, y: 0, width: 80, height: 80))
        let root = try #require(view.layer)
        view.show(.home(.morning), attention: rest, phase: .playing, moving: true)
        #expect(animations(root).contains("wave"))
        view.stop()
        let left = BirdAttention(onFence: CGPoint(x: 25, y: 52))
        view.show(.home(.morning), attention: left, phase: .playing, moving: true)
        #expect(animations(root) == ["turn"])
        view.show(.home(.morning), attention: rest, phase: .playing, moving: false)
        #expect(animations(root).isEmpty)
        view.show(.home(.night), attention: left, phase: .playing, moving: false)
        #expect(animations(root).isEmpty)
        #expect(view.hitTest(CGPoint(x: 40, y: 40)) == nil)
    }

    @Test func enablingMotionMidPeekDoesNotStartAnotherEntrance() throws {
        let view = BirdView(frame: CGRect(x: 0, y: 0, width: 76, height: 76))
        let root = try #require(view.layer)
        view.show(.peek(.timer), attention: rest, phase: .playing, moving: true)
        #expect(animations(root).contains("rise"))
        view.show(.peek(.timer), attention: rest, phase: .playing, moving: false)
        view.show(.peek(.timer), attention: rest, phase: .playing, moving: true)
        #expect(animations(root).isEmpty)
    }

    @Test func theSmilingLidWaitsForTheEyeToClose() throws {
        let view = BirdView(frame: CGRect(x: 0, y: 0, width: 80, height: 80))
        let root = try #require(view.layer)
        view.show(.home(.evening), attention: rest, phase: .playing, moving: true)
        let pet = BirdAttention(onFence: CGPoint(x: 76, y: 23))
        view.show(.home(.evening), attention: pet, phase: .playing, moving: true)
        func closingLids(_ layer: CALayer) -> [CAKeyframeAnimation] {
            let fade = layer.animation(forKey: "closeLid") as? CAKeyframeAnimation
            return [fade].compactMap { $0 } + (layer.sublayers ?? []).flatMap(closingLids)
        }
        let lids = closingLids(root)
        #expect(lids.count == 2)
        for lid in lids {
            #expect(lid.duration == Motion.Bird.glance)
            #expect(lid.keyTimes?[1].doubleValue ?? 0 > 0.75)
            #expect((lid.values as? [NSNumber])?.map(\.doubleValue) == [0, 0, 1])
        }
        view.show(.home(.evening), attention: rest, phase: .playing, moving: true)
        #expect(closingLids(root).isEmpty)
    }

    /// Render the model layer to check where a movement lands without waiting on the display clock.
    private func drawing(_ view: BirdView) throws -> Data {
        view.layoutSubtreeIfNeeded()
        let side = Int(view.bounds.width * 2)
        let bitmap = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                            space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.scaleBy(x: 2, y: 2)
        try #require(view.layer).render(in: bitmap)
        return Data(bytes: try #require(bitmap.data), count: bitmap.bytesPerRow * bitmap.height)
    }

    @Test func atNightTheBirdPeeksOnTheNearSideThenWakesAndSettlesAgain() throws {
        let view = BirdView(frame: CGRect(x: 0, y: 0, width: 80, height: 80))
        func pose(_ point: CGPoint?, moving: Bool = true) throws -> Data {
            view.show(.home(.night), attention: point.map(BirdAttention.init(onFence:)) ?? rest,
                      phase: .playing, moving: moving)
            return try drawing(view)
        }
        let asleep = try pose(nil)
        let left = try pose(CGPoint(x: 24, y: 51)), right = try pose(CGPoint(x: 128, y: 51))
        let awake = try pose(CGPoint(x: 76, y: 51)), pet = try pose(CGPoint(x: 76, y: 23))
        #expect(Set([asleep, left, right, awake, pet]).count == 5)
        #expect(try pose(nil) == asleep)
        #expect(try pose(CGPoint(x: 76, y: 51), moving: false) == asleep)
    }

    @Test(arguments: MascotIntro.allCases)
    func aHeldBirdReturnsToItsRestingPoseWithoutAnotherEntrance(_ intro: MascotIntro) throws {
        let view = BirdView(frame: CGRect(x: 0, y: 0, width: 76, height: 76))
        let root = try #require(view.layer)
        view.show(.peek(intro), attention: rest, phase: .playing, moving: true)
        let landed = try drawing(view)
        #expect(landed.contains { $0 != 0 })
        #expect(animations(root).contains("rise"))
        view.show(.peek(intro), attention: rest, phase: .leaving, moving: true)
        let lowered = try drawing(view)
        #expect(lowered.filter { $0 != 0 }.count == 0)
        view.show(.peek(intro), attention: rest, phase: .holding, moving: true)
        #expect(try drawing(view) == landed)
        #expect(animations(root).isSubset(of: ["turn"]))
        view.show(.peek(intro), attention: rest, phase: .holding, moving: false)
        #expect(animations(root).isEmpty)
    }

    @Test func everyGestureSettlesBeforeTheBirdDucks() throws {
        func check(_ layer: CALayer, before deadline: TimeInterval) throws {
            for key in layer.animationKeys() ?? [] {
                let animation = try #require(layer.animation(forKey: key))
                #expect(animation.duration < deadline)
                #expect(animation.repeatCount == 0)
            }
            for child in layer.sublayers ?? [] { try check(child, before: deadline) }
        }
        let view = BirdView(frame: CGRect(origin: .zero, size: IslandLayout.mascotSize))
        let root = try #require(view.layer)
        for moment in Mascot.allCases {
            for intro in moment.intros {
                view.show(.peek(intro), attention: rest, phase: .playing, moving: true)
                try check(root, before: (moment.samplePeek.duration - Motion.Mascot.duck) / .seconds(1))
                #expect(animations(root).contains("rise"))
            }
        }
    }

    @Test func doneHasThreeDistinctReactions() throws {
        let view = BirdView(frame: CGRect(origin: .zero, size: IslandLayout.mascotSize))
        let root = try #require(view.layer)
        for (intro, expected) in [(MascotIntro.doneNod, "nod"), (.doneWink, "shut"), (.doneClap, "clap")] {
            view.show(.peek(intro), attention: rest, phase: .playing, moving: true)
            #expect(animations(root).contains(expected))
        }
    }

    @Test(arguments: MascotIntro.allCases)
    func theIllustratedBirdStaysLeftOfTheMessage(_ intro: MascotIntro) async throws {
        let notch = NotchMetrics(size: CGSize(width: 179, height: 32), compactHeight: 33)
        let peek = Peek(symbol: "bell.fill", tint: .orange, title: "News", duration: .seconds(5))
        let view = MascotPeekContent(peek: peek, intro: intro, notch: notch, phase: .playing)
        let window = IslandPanel(contentRect: CGRect(x: -20_000, y: -20_000, width: 340, height: 96))
        let host = NSHostingView(rootView: view.frame(width: 340, height: 96))
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        func find<T: NSView>(_ type: T.Type, in parent: NSView) -> T? {
            if let match = parent as? T { return match }
            for child in parent.subviews {
                if let match = find(type, in: child) { return match }
            }
            return nil
        }
        try await waitUntil { find(BirdView.self, in: host) != nil }
        let bird = try #require(find(BirdView.self, in: host))
        let frame = bird.convert(bird.bounds, to: host)
        #expect(frame.maxX < IslandLayout.mascotTextInset)
        #expect(frame.size == IslandLayout.mascotSize)
    }
}
