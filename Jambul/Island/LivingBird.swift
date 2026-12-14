import AppKit
import SwiftUI

/// Coordinates on the 152 × 100 pt stretch of fence, relative to the bird's face.
struct BirdAttention: Equatable {
    enum Proximity { case far, left, right, near, pet }
    var x: CGFloat = 0
    var y: CGFloat = 0
    var proximity = Proximity.far

    init() {}

    init(onFence point: CGPoint) {
        let dx = point.x - 76, dy = point.y - 51
        let distance = hypot(dx, point.y - 44.6)
        if abs(dx) < 17.6, (8...38).contains(point.y) {
            proximity = .pet
            return
        }
        if distance < 19 { proximity = .near }
        else if distance < 68 { proximity = dx < 0 ? .left : .right }
        x = min(1, max(-1, dx / 31))
        y = min(1, max(-1, dy / 33))
    }
}

struct LivingBird: NSViewRepresentable {
    enum Scene: Equatable {
        case home(HomeLight), peek(MascotIntro)

        var intro: MascotIntro? {
            if case .peek(let gesture) = self { return gesture }
            return nil
        }
    }
    let scene: Scene
    var attention = BirdAttention()
    var phase = MascotPhase.playing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandIsVisible) private var isVisible

    func makeNSView(context: Context) -> BirdView { BirdView() }

    func updateNSView(_ view: BirdView, context: Context) {
        view.show(scene, attention: attention, phase: phase, moving: isVisible && !reduceMotion)
    }

    static func dismantleNSView(_ view: BirdView, coordinator: ()) { view.stop() }
}

/// Each joint has a fixed pivot in the same 200 × 200 drawing. The feet travel with a hop but not a
/// bow. The head can follow a pointer without restarting the greeting or moving the tracking area.
final class BirdView: NSView {
    private let sheet = TabImage.Art.plumage.load()
    private let rise = CALayer(), hop = CALayer(), body = CALayer(), chest = CALayer()
    private let coat = CALayer(), crest = CALayer(), face = CALayer(), gaze = CALayer(), beak = CALayer()
    // Keep one-shot transforms off joints that get retargeted while the pointer moves. Otherwise the
    // presentation transform already contains the greeting, and a new turn adds it a second time.
    private let blink = CALayer(), yawn = CALayer(), bob = CALayer()
    private let wings = [CALayer(), CALayer()], flap = [CALayer(), CALayer()]
    private let eyes = [CALayer(), CALayer()], lids = [CALayer(), CALayer()]
    private let brows = [CALayer(), CALayer()], feet = [CALayer(), CALayer()]
    private let perchShadow = CALayer(), drop = CALayer(), glints = CALayer()
    private var scene: LivingBird.Scene?
    private var moving = false
    private var attention = BirdAttention()
    private var phase = MascotPhase.playing

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        guard let layer else { return }
        joint(rise, in: layer, x: 0, y: 0)
        joint(hop, in: rise, x: 100, y: 182)
        joint(body, in: hop, x: 100, y: 172)
        joint(chest, in: body, x: 100, y: 172)
        joint(bob, in: chest, x: 100, y: 56)
        joint(crest, in: bob, x: 100, y: 56)
        part(in: crest, from: (102, 140, 48, 42), at: (54, 24))
        part(in: crest, from: (190, 140, 44, 46), at: (100, 20))
        part(in: crest, from: (150, 140, 40, 60), at: (72, 4))
        chest.addSublayer(coat)
        coat.frame = CGRect(x: 32, y: 43, width: 136, height: 140)
        joint(face, in: chest, x: 100, y: 112)
        part(in: face, from: (0, 140, 102, 100), at: (49, 77))
        joint(blink, in: face, x: 100, y: 110)
        joint(gaze, in: blink, x: 100, y: 110)
        for i in 0...1 {
            let x: CGFloat = i == 0 ? 79 : 121
            part(eyes[i], in: gaze, from: (278, 140, 28, 36), at: (x - 14, 92))
            part(lids[i], in: face, from: (306, 140, 24, 14), at: (x - 12, 104))
            let side = CALayer()
            joint(side, in: chest, x: 100, y: 100)
            if i == 1 { side.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1)) }
            joint(flap[i], in: side, x: 49, y: 116)
            joint(wings[i], in: flap[i], x: 49, y: 116)
            part(in: wings[i], from: (234, 140, 44, 66), at: (19, 94))
            part(feet[i], in: hop, from: (372, 140, 32, 18), at: (i == 0 ? 57 : 111, 168))
            part(brows[i], in: face, from: (404, 140, 20, 14), at: (x - 10, 85))
        }
        brows[0].setAffineTransform(CGAffineTransform(scaleX: -1, y: 1))
        part(drop, in: chest, from: (110, 207, 18, 22), at: (137, 73))
        joint(glints, in: hop, x: 100, y: 100)
        part(in: glints, from: (135, 207, 20, 26), at: (28, 70))
        part(in: glints, from: (135, 207, 20, 26), at: (148, 51))
        drop.opacity = 0
        glints.opacity = 0
        joint(yawn, in: face, x: 100, y: 120)
        joint(beak, in: yawn, x: 100, y: 120)
        part(in: beak, from: (354, 140, 18, 12), at: (91, 119))
        part(in: face, from: (330, 140, 24, 16), at: (88, 113))
        part(perchShadow, in: rise, from: (424, 140, 96, 16), at: (52, 174))
        perchShadow.zPosition = -1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func joint(_ child: CALayer, in parent: CALayer, x: CGFloat, y: CGFloat) {
        child.bounds = CGRect(x: 0, y: 0, width: 200, height: 200)
        child.anchorPoint = CGPoint(x: x / 200, y: y / 200)
        child.position = CGPoint(x: x, y: y)
        parent.addSublayer(child)
    }

    private func part(_ child: CALayer = CALayer(), in parent: CALayer,
                      from tile: (Int, Int, Int, Int), at point: (CGFloat, CGFloat)) {
        let rect = CGRect(x: tile.0, y: tile.1, width: tile.2, height: tile.3)
        child.contents = sheet?.cropping(to: rect)
        child.frame = CGRect(origin: CGPoint(x: point.0, y: point.1), size: rect.size)
        parent.addSublayer(child)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rise.setAffineTransform(CGAffineTransform(scaleX: bounds.width / 200, y: bounds.height / 200))
        CATransaction.commit()
    }

    func show(_ next: LivingBird.Scene, attention input: BirdAttention, phase nextPhase: MascotPhase, moving active: Bool) {
        let focus = active ? input : BirdAttention()
        let newScene = next != scene
        let changed = newScene || active != moving
        guard changed || focus != attention || phase != nextPhase else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if changed {
            stop()
            let column: Int = switch next {
            case .home(.morning): 0
            case .home(.afternoon), .peek: 1
            case .home(.evening): 2
            case .home(.night): 3
            }
            coat.contents = sheet?.cropping(to: CGRect(x: column * 136, y: 0, width: 136, height: 140))
            perchShadow.isHidden = next.intro != nil
            drop.position = next.intro == .oops ? CGPoint(x: 74, y: 125) : CGPoint(x: 146, y: 84)
            scene = next
            moving = active
        }
        if changed || focus != attention {
            attention = focus
            pose(animated: active && !changed)
        }
        if newScene && active && nextPhase == .playing { greet(next) }
        if changed || phase != nextPhase {
            if !changed && nextPhase != .playing { stop() }
            let leaving = next.intro != nil && nextPhase == .leaving
            let duration = leaving ? Motion.Mascot.duck / .seconds(1) : Motion.Bird.lean
            turn(hop, CGAffineTransform(translationX: 0, y: leaving ? 202 : 0),
                 over: active && !changed ? duration : 0)
        }
        phase = nextPhase
    }

    func stop() {
        func clear(_ layer: CALayer) {
            layer.removeAllAnimations()
            layer.sublayers?.forEach(clear)
        }
        clear(rise)
    }

    private func pose(animated: Bool) {
        let pet = attention.proximity == .pet
        let intro = scene?.intro
        let sleepy = intro == .sleepy || (scene == .home(.night) && !pet && attention.proximity != .near)
        let curious = scene == .home(.afternoon) || intro == .needs || intro == .asks || intro == .hmm
        let startled = intro == .timer || intro == .doubleTake
        let worried = intro == .oops || intro == .hot
        let pleased = intro == .doneNod || intro == .doneWink || intro == .doneClap || intro == .full
        let x = attention.x, y = attention.y
        let tilt: CGFloat = (curious ? -12 : sleepy ? 10 : worried ? -6 : 0) + x * 6 + (pet ? 3 : 0)
        let press: CGFloat = pet || sleepy ? 0.12 : startled ? -0.025 : worried ? 0.06 : 0
        let lean = animated ? Motion.Bird.lean : 0, glance = animated ? Motion.Bird.glance : 0
        func rotate(_ degrees: CGFloat) -> CGAffineTransform { CGAffineTransform(rotationAngle: degrees * .pi / 180) }
        turn(body, rotate(tilt * 0.52).scaledBy(x: 1 + press * 0.52, y: 1 - press), over: lean)
        turn(crest, rotate(-tilt * 0.66 + (pet || sleepy ? 28 : startled ? -12 : worried ? 16 : 0)),
             over: animated ? Motion.Bird.follow : 0)
        turn(face, CGAffineTransform(translationX: x * 4, y: y * 2).rotated(by: tilt * 0.42 * .pi / 180), over: lean)
        turn(gaze, CGAffineTransform(translationX: x * 3, y: y * 3 - (startled ? 3 : 0)), over: glance)
        brows[0].isHidden = !worried
        brows[1].isHidden = !worried && (!curious || pet)
        for i in 0...1 {
            let peeking = sleepy && attention.proximity == (i == 0 ? .left : .right)
            let closed = pet || (sleepy && !peeking)
            let openness: CGFloat = switch intro {
            case .hot: 0.65
            case .oops: 0.82
            default: closed ? 0.001 : peeking ? 0.5 : startled ? 1.22 : curious && i == 0 ? 0.87 : 1
            }
            turn(eyes[i], CGAffineTransform(scaleX: startled ? 1.08 : 1, y: openness), over: glance)
            let lid = lids[i]
            if !closed {
                lid.removeAnimation(forKey: "closeLid")
            } else if animated && lid.isHidden {
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.duration = glance
                fade.keyTimes = Motion.Bird.lidTimes
                fade.values = [0, 0, 1]
                lid.add(fade, forKey: "closeLid")
            }
            lid.opacity = closed ? 1 : 0
            lid.isHidden = !closed && intro == nil
            let smile = pet || pleased || intro == .zap || intro == .back
            lid.setAffineTransform(CGAffineTransform(scaleX: 1, y: smile ? -1 : 1))
            let wing: CGFloat = startled ? 48 : pet ? 14 : pleased ? -14 : 0
            turn(wings[i], rotate(wing), over: lean)
        }
        let mouth: CGFloat = switch intro {
        case .hot: 1.49
        case .oops: 0.21
        case .timer, .doubleTake: 1.95
        default: pet ? 0.67 : curious ? 0.83 : 0.43
        }
        turn(beak, CGAffineTransform(scaleX: startled || intro == .hot ? 0.77 : 1, y: mouth), over: lean)
    }

    /// Retarget a moving joint at its visible position, not at the end of its last movement.
    private func turn(_ layer: CALayer, _ target: CGAffineTransform, over duration: TimeInterval) {
        guard layer.affineTransform() != target else { return }
        let start = (layer.presentation() ?? layer).transform
        layer.setAffineTransform(target)
        guard duration > 0 else { return }
        let animation: CABasicAnimation
        if layer === crest {
            animation = CASpringAnimation(perceptualDuration: duration, bounce: Motion.Bird.crestBounce)
            animation.keyPath = "transform"
        } else {
            animation = CABasicAnimation(keyPath: "transform")
            animation.timingFunction = CAMediaTimingFunction(name: layer === hop ? .easeInEaseOut : .easeOut)
        }
        animation.fromValue = NSValue(caTransform3D: start)
        animation.toValue = NSValue(caTransform3D: layer.transform)
        animation.duration = (animation as? CASpringAnimation)?.settlingDuration ?? duration
        layer.add(animation, forKey: "turn")
    }

    private func greet(_ scene: LivingBird.Scene) {
        typealias Cue = Motion.Bird
        func play(_ track: Cue.Track, on layer: CALayer, _ property: String, name: String) {
            guard let duration = track.last?.0 else { return }
            let animation = CAKeyframeAnimation(keyPath: property)
            animation.duration = duration
            animation.keyTimes = track.map { NSNumber(value: $0.0 / duration) }
            animation.values = track.map { _, value in property.hasSuffix("rotation.z") ? value * .pi / 180 : value }
            animation.isAdditive = true
            animation.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: track.count - 1)
            layer.add(animation, forKey: name)
        }
        func swing(_ track: Cue.Track, _ layer: CALayer, _ name: String) {
            play(track, on: layer, "transform.rotation.z", name: name)
        }
        switch scene {
        case .home(.morning):
            play(Cue.wake, on: blink, "transform.scale.y", name: "wake")
            play(Cue.stretch, on: chest, "transform.scale.y", name: "stretch")
            swing(Cue.spread, flap[0], "spread")
            swing(Cue.wave, flap[1], "wave")
        case .home(.afternoon): swing(Cue.curious, chest, "tilt")
        case .home(.evening): play(Cue.sunset, on: gaze, "position.x", name: "sunset")
        case .home(.night):
            play(Cue.yawn, on: yawn, "transform.scale.y", name: "yawn")
            swing(Cue.doze, bob, "doze")
        case .peek(let intro):
            play(Cue.rise, on: hop, "position.y", name: "rise")
            func glance() { play(Cue.read, on: gaze, "position.x", name: "read") }
            func shine() { play(Cue.shine, on: glints, "opacity", name: "shine") }
            func jump() {
                play(Cue.hop, on: hop, "position.y", name: "hop")
                play(Cue.startled, on: chest, "transform.scale.y", name: "startled")
                swing(Cue.bounce, bob, "bounce")
            }
            func close(_ track: Cue.Track, eye: Int) {
                play(track.map { ($0.0, -0.99 * $0.1) }, on: eyes[eye], "transform.scale.y", name: "shut")
                play(track, on: lids[eye], "opacity", name: "lid")
            }
            func smile() { for i in 0...1 { close(Cue.smile, eye: i) } }
            func shedDrop() {
                play(Cue.drop, on: drop, "opacity", name: "drop")
                play(Cue.trickle, on: drop, "position.y", name: "trickle")
            }
            switch intro {
            case .timer:
                jump()
                for wing in flap { swing(Cue.flutter, wing, "flutter") }
                swing(Cue.point, flap[1], "point")
                glance()
            case .needs:
                play(Cue.tap, on: feet[0], "position.y", name: "tap")
                swing(Cue.point, flap[1], "point")
                glance()
            case .asks:
                swing(Cue.question, chest, "question")
                play(Cue.aside, on: flap[1], "position.x", name: "aside")
                swing(Cue.raise, flap[1], "raise")
                glance()
            case .back:
                jump()
                smile()
                for wing in flap { swing(Cue.flutter, wing, "flutter") }
                glance()
            case .update:
                swing(Cue.greet, flap[1], "hello")
                glance()
            case .doneNod:
                play(Cue.proud, on: chest, "transform.scale.y", name: "proud")
                play(Cue.nod, on: face, "position.y", name: "nod")
                play(Cue.hop, on: hop, "position.y", name: "hop")
                shine()
                glance()
            case .doneWink:
                close(Cue.wink, eye: 1)
                swing(Cue.raise, flap[1], "raise")
                shine()
                glance()
            case .doneClap:
                smile()
                for wing in flap {
                    swing(Cue.clap, wing, "clap")
                    play(Cue.reach, on: wing, "position.x", name: "reach")
                    play(Cue.lower, on: wing, "position.y", name: "lower")
                }
                glance()
            case .oops:
                swing(Cue.shake, face, "shake")
                shedDrop()
            case .hmm:
                glance()
                swing(Cue.ponder, chest, "ponder")
            case .doubleTake:
                play(Cue.twice, on: gaze, "position.x", name: "twice")
                swing(Cue.bounce, bob, "bounce")
            case .sleepy:
                play(Cue.tired, on: yawn, "transform.scale.y", name: "yawn")
                play(Cue.sag, on: chest, "transform.scale.y", name: "sag")
                swing(Cue.doze, bob, "doze")
                return
            case .zap:
                play(Cue.jolt, on: bob, "transform.scale.y", name: "jolt")
                jump()
                smile()
                shine()
            case .hot:
                swing(Cue.fan, flap[0], "fan")
                play(Cue.pant, on: yawn, "transform.scale.y", name: "pant")
                shedDrop()
            case .dizzy:
                swing(Cue.wobble, chest, "wobble")
                play(Cue.roll, on: gaze, "position.y", name: "roll")
                play(Cue.twice, on: gaze, "position.x", name: "twice")
            case .unplug:
                swing(Cue.unplug, chest, "unplug")
                glance()
            case .full:
                play(Cue.proud, on: chest, "transform.scale.y", name: "proud")
                smile()
                shine()
            case .bow:
                play(Cue.bow, on: face, "position.y", name: "bow")
                for i in 0...1 { close(Cue.reverence, eye: i) }
                return
            }
        }
        if scene != .home(.night) { play(Cue.blink, on: blink, "transform.scale.y", name: "blink") }
    }
}
