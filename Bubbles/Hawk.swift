//
//  Hawk.swift
//  Bubbles
//
//  Author: Denis
//  Copyright © 2026 Denis Asrenault @ mybrightzone.org. All rights reserved.
//
//  A red-tailed hawk that now and then swoops in from off screen, dives at a
//  bubble, pops it (and maybe clips one or two more), then climbs away.
//  HawkController does the flight; HawkView draws it with a SwiftUI Canvas.
//

import SwiftUI
import simd

// MARK: - Pose (what the view draws)

struct HawkPose {
    var isVisible = false
    var position = CGPoint.zero
    /// Direction of flight in radians (screen space, y down).
    var heading: Double = 0
    var wingspan: Double = 120
    var flapPhase: Double = 0
    /// 0 = gliding, 1 = flapping.
    var flapAmount: Double = 0
    /// 0 = wings spread, 1 = wings tucked for a dive.
    var tuck: Double = 0
    /// -1...1, positive while turning clockwise (right).
    var bank: Double = 0
    /// 0...1, talons reaching forward for the strike.
    var talons: Double = 0
}

// MARK: - Flight

final class HawkController {
    private enum Phase { case waiting, approaching, diving, leaving }

    private var phase: Phase = .waiting
    /// Seconds (at frequency 1) until the next hunt; the first one comes soon after launch.
    private var countdown = Double.random(in: 3...6)
    private var lastTime: Double?

    private var position = SIMD2<Double>.zero
    private var heading: Double = 0
    private var speed: Double = 0
    private var turnRate: Double = 0
    private var target = SIMD2<Double>.zero
    private var exitPoint = SIMD2<Double>.zero
    private var huntTime: Double = 0
    private var strikeTime: Double = 0
    private var pops = 0
    private var pose = HawkPose()

    private static let maximumPops = 3

    /// Called by the reset button: an active hawk flies off, a waiting one waits a full interval.
    func sendAway() {
        switch phase {
        case .waiting:
            countdown = Double.random(in: 6...14)
        case .approaching, .diving:
            beginLeaving()
        case .leaving:
            break
        }
        strikeTime = 0
    }

    func step(to time: Double, simulation: BubbleSimulation, settings: BubbleSettings) -> HawkPose {
        defer { lastTime = time }
        guard let last = lastTime else { return pose }
        let dt = min(max(time - last, 0), 1.0 / 30.0)
        guard dt > 0 else { return pose }

        let bounds = SIMD2<Double>(simulation.viewBounds)
        let r = Double(simulation.bubbleRadius)
        let span = r * 2 * 2.75
        pose.wingspan = span

        switch phase {
        case .waiting:
            pose.isVisible = false
            guard settings.hawkEnabled else { return pose }
            countdown -= dt * settings.hawkFrequency
            if countdown <= 0 {
                if let bubble = simulation.randomAliveBubble() {
                    launch(toward: SIMD2<Double>(bubble), bounds: bounds, span: span)
                } else {
                    countdown = 1
                }
            }
            if phase == .waiting { return pose }

        case .approaching, .diving:
            huntTime += dt
            if !settings.hawkEnabled || huntTime > 9 {
                beginLeaving()
                break
            }
            // Follow the target bubble as it drifts; pick another if it's gone.
            if let p = simulation.nearestAliveBubble(to: SIMD2<Float>(target), within: Float(r * 2.5)) {
                target = SIMD2<Double>(p)
            } else if let p = simulation.randomAliveBubble() {
                target = SIMD2<Double>(p)
            } else {
                beginLeaving()
                break
            }
            let distance = simd_length(target - position)
            if phase == .approaching && distance < span * 1.6 {
                phase = .diving
            }

        case .leaving:
            break
        }

        // Steering and speed for the current phase.
        let goal: SIMD2<Double>
        let cruise: Double
        let agility: Double
        switch phase {
        case .approaching:
            goal = target; cruise = span * 1.8; agility = 2.0
        case .diving:
            goal = target; cruise = span * 3.6; agility = 5.0
        case .leaving, .waiting:
            goal = exitPoint; cruise = span * 2.4; agility = 1.8
        }
        steer(toward: goal, agility: agility, dt: dt)
        speed += (cruise - speed) * (1 - exp(-dt * 2.5))
        let direction = SIMD2(cos(heading), sin(heading))
        position += direction * speed * dt

        // Talons: pop what they touch while hunting, and just after a strike.
        let talonPoint = SIMD2<Float>(position + direction * span * 0.12)
        let reach = Float(span * 0.09)
        if phase == .approaching || phase == .diving {
            let hit = simulation.popBubbles(near: talonPoint, reach: reach, limit: Self.maximumPops - pops)
            if hit > 0 {
                pops += hit
                strikeTime = 0.45
                beginLeaving()
            }
        } else if strikeTime > 0 {
            strikeTime -= dt
            pops += simulation.popBubbles(near: talonPoint, reach: reach, limit: Self.maximumPops - pops)
        }

        simulation.applyWake(at: SIMD2<Float>(position),
                             velocity: SIMD2<Float>(direction * speed),
                             reach: Float(span * 0.65),
                             dt: Float(dt))

        // Body language.
        let smooth = { (rate: Double) in 1 - exp(-dt * rate) }
        let flapGoal: Double
        let tuckGoal: Double
        var talonGoal: Double = 0
        switch phase {
        case .approaching:
            // Flap, glide, flap: a few strong beats then a short glide.
            flapGoal = sin(huntTime * 2.4) > -0.3 ? 1 : 0
            tuckGoal = 0
        case .diving:
            flapGoal = 0
            tuckGoal = 1
            talonGoal = simd_length(target - position) < span * 1.1 ? 1 : 0
        case .leaving, .waiting:
            flapGoal = 1
            tuckGoal = 0
            talonGoal = strikeTime > 0 ? 1 : 0
        }
        pose.flapAmount += (flapGoal - pose.flapAmount) * smooth(5)
        pose.tuck += (tuckGoal - pose.tuck) * smooth(phase == .diving ? 4 : 2.5)
        pose.talons += (talonGoal - pose.talons) * smooth(8)
        // Faster beats while climbing out with a full stomach of adrenaline.
        pose.flapPhase += dt * 2 * .pi * (phase == .leaving ? 3.6 : 3.0)
        let bankGoal = max(-1, min(1, turnRate / 2.2))
        pose.bank += (bankGoal - pose.bank) * smooth(6)

        pose.position = CGPoint(x: position.x, y: position.y)
        pose.heading = heading
        pose.isVisible = true

        if phase == .leaving {
            let margin = span * 1.2
            if position.x < -margin || position.x > bounds.x + margin ||
                position.y < -margin || position.y > bounds.y + margin {
                phase = .waiting
                countdown = Double.random(in: 6...14)
                pose.isVisible = false
            }
        }
        return pose
    }

    private func launch(toward bubble: SIMD2<Double>, bounds: SIMD2<Double>, span: Double) {
        let offset = span * 1.1
        switch Int.random(in: 0..<3) {
        case 0:  position = SIMD2(-offset, Double.random(in: 0.05...0.55) * bounds.y)
        case 1:  position = SIMD2(bounds.x + offset, Double.random(in: 0.05...0.55) * bounds.y)
        default: position = SIMD2(Double.random(in: 0.1...0.9) * bounds.x, -offset)
        }
        target = bubble
        let toTarget = target - position
        // Start off-line so the approach is a sweeping curve rather than a straight dart.
        let swerve = Double.random(in: 0.35...0.7) * (Bool.random() ? 1 : -1)
        heading = atan2(toTarget.y, toTarget.x) + swerve
        speed = span * 1.8
        turnRate = 0
        huntTime = 0
        strikeTime = 0
        pops = 0
        pose.flapAmount = 1
        pose.tuck = 0
        pose.talons = 0
        pose.bank = 0
        phase = .approaching
        exitPoint = SIMD2(bounds.x * 0.5, -span * 2)
        self.bounds = bounds
    }

    private var bounds = SIMD2<Double>(400, 800)

    private func beginLeaving() {
        guard phase != .leaving, phase != .waiting else { return }
        phase = .leaving
        // Climb out on the far side, towards the upper part of the screen.
        let span = pose.wingspan
        let goingRight = cos(heading) >= 0
        exitPoint = SIMD2(goingRight ? bounds.x + span * 2.5 : -span * 2.5,
                          Double.random(in: -span...(bounds.y * 0.3)))
    }

    private func steer(toward goal: SIMD2<Double>, agility: Double, dt: Double) {
        let toGoal = goal - position
        let desired = atan2(toGoal.y, toGoal.x)
        var difference = desired - heading
        difference = atan2(sin(difference), cos(difference))
        let maximum = agility * dt
        let turn = max(-maximum, min(maximum, difference))
        heading += turn
        turnRate = turn / dt
    }
}

// MARK: - Drawing

struct HawkView: View {
    let pose: HawkPose

    var body: some View {
        Canvas { context, _ in
            guard pose.isVisible else { return }
            HawkRenderer(pose: pose).draw(in: context)
        }
    }
}

private struct HawkRenderer {
    let pose: HawkPose

    // Plumage (a red-tailed hawk seen from below).
    private let cream = Color(red: 0.95, green: 0.91, blue: 0.83)
    private let buff = Color(red: 0.86, green: 0.77, blue: 0.62)
    private let brown = Color(red: 0.42, green: 0.27, blue: 0.17)
    private let darkBrown = Color(red: 0.22, green: 0.14, blue: 0.09)
    private let rufous = Color(red: 0.80, green: 0.44, blue: 0.27)
    private let deepRufous = Color(red: 0.66, green: 0.29, blue: 0.16)
    private let yellow = Color(red: 0.93, green: 0.76, blue: 0.27)

    private var u: Double { pose.wingspan / 2 }

    private func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * u, y: y * u) }
    private func p(_ v: SIMD2<Double>) -> CGPoint { p(v.x, v.y) }

    private func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    func draw(in base: GraphicsContext) {
        let tail = tailPath()
        let body = bodyPath()
        let wings = [wing(side: -1), wing(side: 1)]

        // Soft shadow cast on the sky below.
        var shadow = base
        shadow.translateBy(x: pose.position.x + u * 0.25, y: pose.position.y + u * 0.45)
        shadow.rotate(by: .radians(pose.heading))
        shadow.scaleBy(x: 0.92, y: 0.92)
        shadow.addFilter(.blur(radius: u * 0.07))
        shadow.opacity = 0.22
        var silhouette = Path()
        silhouette.addPath(tail.outline)
        silhouette.addPath(body)
        for w in wings {
            silhouette.addPath(w.arm)
            for f in w.fingers { silhouette.addPath(f.path) }
        }
        shadow.fill(silhouette, with: .color(.black))

        var c = base
        c.translateBy(x: pose.position.x, y: pose.position.y)
        c.rotate(by: .radians(pose.heading))

        // Tail fan.
        c.fill(tail.outline, with: .linearGradient(Gradient(colors: [rufous, deepRufous]),
                                                  startPoint: p(-0.22, 0), endPoint: p(-0.58, 0)))
        c.stroke(tail.band, with: .color(darkBrown.opacity(0.55)), lineWidth: u * 0.022)
        c.stroke(tail.tip, with: .color(cream.opacity(0.75)), lineWidth: u * 0.012)

        // Wings.
        for w in wings {
            for f in w.fingers {
                c.fill(f.path, with: .linearGradient(
                    Gradient(stops: [.init(color: buff, location: 0),
                                     .init(color: cream, location: 0.45),
                                     .init(color: darkBrown, location: 0.88)]),
                    startPoint: p(f.root), endPoint: p(f.tip)))
            }
            c.fill(w.arm, with: .linearGradient(Gradient(colors: [buff, cream]),
                                               startPoint: p(w.shoulder), endPoint: p(w.wrist)))
            c.stroke(w.trailingEdge, with: .color(darkBrown.opacity(0.45)), lineWidth: u * 0.022)
            c.fill(w.patagial, with: .color(darkBrown.opacity(0.8)))
            c.fill(w.carpal, with: .color(darkBrown.opacity(0.85)))
        }

        // Body: brown head, cream chest, streaky belly band.
        c.fill(body, with: .linearGradient(
            Gradient(stops: [.init(color: brown, location: 0),
                             .init(color: cream, location: 0.28),
                             .init(color: cream, location: 0.75),
                             .init(color: buff, location: 1)]),
            startPoint: p(0.36, 0), endPoint: p(-0.32, 0)))
        c.fill(Path(ellipseIn: CGRect(origin: p(-0.08, -0.075), size: CGSize(width: u * 0.12, height: u * 0.15))),
               with: .color(brown.opacity(0.55)))
        for i in 0..<3 {
            let y = Double(i - 1) * 0.04
            var streak = Path()
            streak.move(to: p(-0.02, y))
            streak.addLine(to: p(-0.1, y * 1.2))
            c.stroke(streak, with: .color(darkBrown.opacity(0.5)), lineWidth: u * 0.014)
        }
        c.fill(Path(ellipseIn: CGRect(origin: p(0.20, -0.066), size: CGSize(width: u * 0.14, height: u * 0.132))),
               with: .color(brown))

        // Hooked beak with a yellow cere.
        var beak = Path()
        beak.move(to: p(0.325, -0.024))
        beak.addQuadCurve(to: p(0.392, 0.004), control: p(0.37, -0.026))
        beak.addLine(to: p(0.325, 0.024))
        beak.closeSubpath()
        c.fill(beak, with: .color(Color(white: 0.22)))
        c.fill(Path(ellipseIn: CGRect(origin: p(0.315, -0.022), size: CGSize(width: u * 0.03, height: u * 0.044))),
               with: .color(yellow))

        // Talons reach forward for the strike.
        if pose.talons > 0.02 {
            for side in [-1.0, 1.0] {
                var leg = Path()
                leg.move(to: p(0.02, 0.035 * side))
                let foot = p(0.02 + 0.24 * pose.talons, 0.05 * side)
                leg.addLine(to: foot)
                c.stroke(leg, with: .color(yellow.opacity(pose.talons)),
                         style: StrokeStyle(lineWidth: u * 0.032, lineCap: .round))
                for k in -1...1 {
                    var claw = Path()
                    claw.move(to: foot)
                    claw.addLine(to: CGPoint(x: foot.x + u * 0.035, y: foot.y + u * 0.022 * Double(k)))
                    c.stroke(claw, with: .color(darkBrown.opacity(pose.talons)),
                             style: StrokeStyle(lineWidth: u * 0.014, lineCap: .round))
                }
            }
        }
    }

    // MARK: Parts

    private func bodyPath() -> Path {
        var path = Path()
        path.move(to: p(0.34, 0))
        for side in [1.0, -1.0] {
            if side < 0 { path.move(to: p(0.34, 0)) }
            path.addCurve(to: p(0.02, 0.09 * side), control1: p(0.33, 0.07 * side), control2: p(0.16, 0.09 * side))
            path.addCurve(to: p(-0.30, 0.035 * side), control1: p(-0.12, 0.09 * side), control2: p(-0.24, 0.06 * side))
            path.addLine(to: p(-0.30, 0))
        }
        return path
    }

    private func tailPath() -> (outline: Path, band: Path, tip: Path) {
        let spread = mix(0.45, 0.18, pose.tuck) + 0.15 * abs(pose.bank)
        let center = p(-0.18, 0)
        let radius = u * 0.40
        var outline = Path()
        outline.move(to: p(-0.24, 0.06))
        outline.addArc(center: center, radius: radius,
                       startAngle: .radians(.pi - spread), endAngle: .radians(.pi + spread), clockwise: false)
        outline.addLine(to: p(-0.24, -0.06))
        outline.closeSubpath()

        var band = Path()
        band.addArc(center: center, radius: radius * 0.86,
                    startAngle: .radians(.pi - spread * 0.95), endAngle: .radians(.pi + spread * 0.95), clockwise: false)
        var tip = Path()
        tip.addArc(center: center, radius: radius * 0.985,
                   startAngle: .radians(.pi - spread), endAngle: .radians(.pi + spread), clockwise: false)
        return (outline, band, tip)
    }

    private struct Feather {
        var path: Path
        var root: SIMD2<Double>
        var tip: SIMD2<Double>
    }

    private struct Wing {
        var arm: Path
        var fingers: [Feather]
        var patagial: Path
        var carpal: Path
        var trailingEdge: Path
        var shoulder: SIMD2<Double>
        var wrist: SIMD2<Double>
    }

    /// Builds one wing. `side` is +1 for the wing on the hawk's right (screen-down when flying right).
    private func wing(side s: Double) -> Wing {
        let beat = sin(pose.flapPhase) * pose.flapAmount
        let lift = (0.5 + 0.5 * sin(pose.flapPhase)) * pose.flapAmount
        // Foreshortening: wings look shorter at the ends of the stroke, tucked in a dive,
        // and the inside wing of a turn looks shorter as the bird banks.
        var e = mix(1.0, 0.62, pose.tuck) * (1 - 0.18 * lift)
        e *= 1 - 0.25 * pose.bank * s
        let armAngle = mix(0.12, 0.55, pose.tuck) + 0.18 * beat
        let sweep = mix(0.20, 1.15, pose.tuck) - 0.12 * beat
        let spread = mix(0.11, 0.05, pose.tuck)

        func m(_ v: SIMD2<Double>) -> SIMD2<Double> { SIMD2(v.x, v.y * s) }

        let shoulderFront = SIMD2<Double>(0.08, 0.06)
        let shoulderBack = SIMD2<Double>(-0.15, 0.05)
        let wrist = shoulderFront + 0.46 * e * SIMD2(sin(armAngle), cos(armAngle))
        let handDirection = SIMD2(-sin(sweep), cos(sweep))
        let backward = SIMD2(-cos(sweep), -sin(sweep))
        let handFront = wrist + handDirection * 0.15 * e
        let handBack = handFront + backward * 0.27
        let armBack = wrist + backward * 0.34

        var arm = Path()
        arm.move(to: p(m(shoulderFront)))
        arm.addQuadCurve(to: p(m(wrist)), control: p(m((shoulderFront + wrist) * 0.5 + SIMD2(0.035, 0))))
        arm.addLine(to: p(m(handFront)))
        arm.addLine(to: p(m(handBack)))
        arm.addLine(to: p(m(armBack)))
        let trailingControl = (armBack + shoulderBack) * 0.5 + SIMD2(-0.12, 0)
        arm.addQuadCurve(to: p(m(shoulderBack)), control: p(m(trailingControl)))
        arm.closeSubpath()

        var trailingEdge = Path()
        trailingEdge.move(to: p(m(handBack)))
        trailingEdge.addLine(to: p(m(armBack)))
        trailingEdge.addQuadCurve(to: p(m(shoulderBack)), control: p(m(trailingControl)))

        // Five separated primaries: the "fingers" of a soaring buteo.
        let lengths = [0.28, 0.34, 0.35, 0.31, 0.26]
        var fingers: [Feather] = []
        for j in 0..<5 {
            let t = Double(j) / 4
            let root = handFront + (handBack - handFront) * (0.1 + 0.8 * t)
            let angle = sweep - 2 * spread + Double(j) * spread
            let direction = SIMD2(-sin(angle), cos(angle))
            let normal = SIMD2(-cos(angle), -sin(angle))
            let tip = root + direction * lengths[j] * e * mix(1, 0.9, pose.tuck)
            let rootWidth = 0.075, tipWidth = 0.05
            var path = Path()
            path.move(to: p(m(root - normal * rootWidth / 2 - direction * 0.04)))
            path.addLine(to: p(m(tip - normal * tipWidth / 2)))
            path.addQuadCurve(to: p(m(tip + normal * tipWidth / 2)), control: p(m(tip + direction * 0.035)))
            path.addLine(to: p(m(root + normal * rootWidth / 2 - direction * 0.04)))
            path.closeSubpath()
            fingers.append(Feather(path: path, root: m(root), tip: m(tip)))
        }

        // Dark patagial bar along the leading edge, and the dark "comma" at the wrist.
        var patagial = Path()
        patagial.move(to: p(m(shoulderFront)))
        patagial.addQuadCurve(to: p(m(wrist)), control: p(m((shoulderFront + wrist) * 0.5 + SIMD2(0.035, 0))))
        patagial.addLine(to: p(m(wrist + backward * 0.045)))
        patagial.addQuadCurve(to: p(m(shoulderFront + SIMD2(-0.035, 0))),
                              control: p(m((shoulderFront + wrist) * 0.5 + SIMD2(0.0, 0))))
        patagial.closeSubpath()

        let carpalCenter = m(wrist + backward * 0.08 + handDirection * 0.03)
        let carpal = Path(ellipseIn: CGRect(x: (carpalCenter.x - 0.026) * u, y: (carpalCenter.y - 0.026) * u,
                                            width: 0.052 * u, height: 0.052 * u))

        return Wing(arm: arm, fingers: fingers, patagial: patagial, carpal: carpal,
                    trailingEdge: trailingEdge, shoulder: m(shoulderFront), wrist: m(wrist))
    }
}
