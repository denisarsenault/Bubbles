//
//  BubbleSimulation.swift
//  Bubbles
//
//  Author: Denis
//  Copyright © 2026 Denis Asrenault @ mybrightzone.org. All rights reserved.
//
//  A small 2D physics model: bubbles are pulled towards a gently drifting anchor,
//  push each other apart, and respond to touches (grab/fling, repel, pop, spawn).
//  All positions are in the view's local coordinate space (points).
//

import Foundation
import simd

struct Bubble {
    var position: SIMD2<Float>
    var velocity: SIMD2<Float> = .zero
    /// Size relative to the base radius, so bubbles keep their proportions when the view resizes.
    var sizeFactor: Float
    var radius: Float = 0
    var phase: Float
    var age: Float = 0
    var delay: Float = 0
    var alpha: Float = 1
    /// < 0 while alive, 0...1 while popping.
    var popProgress: Float = -1

    var isAlive: Bool { popProgress < 0 }
}

final class BubbleSimulation {
    private(set) var bubbles: [Bubble] = []

    private var bounds = SIMD2<Float>(400, 800)
    private var sizeScale: Float = 1
    private var cohesion: Float = 1
    private var lastTime: Double?
    private var hasLaidOut = false

    private var grabbedIndex: Int?
    private var grabOffset = SIMD2<Float>.zero
    private var touchPoint: SIMD2<Float>?

    static let maximumCount = 80

    private var center: SIMD2<Float> { bounds * 0.5 }
    private var baseRadius: Float { min(bounds.x, bounds.y) * 0.055 * sizeScale }

    // MARK: - Frame update

    /// Advances the simulation to `time` and returns the packed data for the shader.
    func advance(to time: Double, size: CGSize, settings: BubbleSettings) -> [Float] {
        bounds = SIMD2(Float(max(size.width, 1)), Float(max(size.height, 1)))
        sizeScale = Float(settings.bubbleSize)
        cohesion = Float(settings.cohesion)

        if !hasLaidOut && size.width > 1 && size.height > 1 {
            hasLaidOut = true
            reset(count: Int(settings.bubbleCount))
        }

        step(to: time)
        return packed()
    }

    private func step(to time: Double) {
        guard let last = lastTime else {
            lastTime = time
            return
        }
        lastTime = time
        let dt = min(max(Float(time - last), 0), 1.0 / 30.0)
        let substeps = 3
        let h = dt / Float(substeps)
        for _ in 0..<substeps {
            integrate(h, time: Float(time))
        }

        let before = bubbles.count
        bubbles.removeAll { $0.popProgress >= 1 }
        if bubbles.count != before { grabbedIndex = nil }
    }

    private func integrate(_ h: Float, time: Float) {
        let base = baseRadius
        let anchor = center + SIMD2(sin(time * 0.23), cos(time * 0.17)) * base * 0.6
        let spring: Float = 6 * cohesion
        let damping = exp(-3 * h)

        for i in bubbles.indices {
            var b = bubbles[i]
            b.age += h
            let target = base * b.sizeFactor

            if !b.isAlive {
                b.popProgress += h / 0.14
                b.radius = target * (1 + 0.35 * b.popProgress)
                b.alpha = max(0, 1 - b.popProgress)
                bubbles[i] = b
                continue
            }

            // Grow in (staggered after a reset), and follow size changes smoothly.
            if b.age > b.delay {
                b.radius += (target - b.radius) * (1 - exp(-h * 8))
            }

            if i == grabbedIndex, let touch = touchPoint {
                b.velocity = (touch + grabOffset - b.position) * 18
            } else {
                var force = (anchor - b.position) * spring
                // A gentle wander so the cluster breathes.
                force += SIMD2(sin(time * 0.9 + b.phase), cos(time * 0.7 + b.phase * 1.3)) * base * 0.8
                // Push bubbles away from a finger/pointer that isn't holding a bubble.
                if grabbedIndex == nil, let touch = touchPoint {
                    let delta = b.position - touch
                    let distance = simd_length(delta)
                    let reach = base * 5
                    if distance < reach && distance > 0.001 {
                        force += delta / distance * (1 - distance / reach) * base * 220
                    }
                }
                b.velocity += force * h
                b.velocity *= damping
            }

            b.position += b.velocity * h
            bubbles[i] = b
        }

        resolveCollisions()
        keepInBounds()
    }

    private func resolveCollisions() {
        let n = bubbles.count
        guard n > 1 else { return }
        for i in 0..<(n - 1) where bubbles[i].isAlive {
            for j in (i + 1)..<n where bubbles[j].isAlive {
                var delta = bubbles[j].position - bubbles[i].position
                var distance = simd_length(delta)
                let minimum = (bubbles[i].radius + bubbles[j].radius) * 0.98
                guard distance < minimum else { continue }
                if distance < 0.0001 {
                    delta = SIMD2(Float.random(in: -1...1), Float.random(in: -1...1))
                    distance = max(simd_length(delta), 0.0001)
                }
                let normal = delta / distance
                let overlap = minimum - distance

                let wi: Float = (i == grabbedIndex) ? 0 : 1
                let wj: Float = (j == grabbedIndex) ? 0 : 1
                let total = wi + wj
                guard total > 0 else { continue }

                bubbles[i].position -= normal * overlap * (wi / total)
                bubbles[j].position += normal * overlap * (wj / total)

                // Remove the approaching part of the relative velocity (soft, inelastic contact).
                let approaching = simd_dot(bubbles[j].velocity - bubbles[i].velocity, normal)
                if approaching < 0 {
                    bubbles[i].velocity += normal * approaching * (wi / total)
                    bubbles[j].velocity -= normal * approaching * (wj / total)
                }
            }
        }
    }

    private func keepInBounds() {
        for i in bubbles.indices {
            let r = bubbles[i].radius
            var p = bubbles[i].position
            var v = bubbles[i].velocity
            if p.x < r { p.x = r; v.x = abs(v.x) * 0.4 }
            if p.x > bounds.x - r { p.x = bounds.x - r; v.x = -abs(v.x) * 0.4 }
            if p.y < r { p.y = r; v.y = abs(v.y) * 0.4 }
            if p.y > bounds.y - r { p.y = bounds.y - r; v.y = -abs(v.y) * 0.4 }
            bubbles[i].position = p
            bubbles[i].velocity = v
        }
    }

    private func packed() -> [Float] {
        var data: [Float] = []
        data.reserveCapacity(max(bubbles.count, 1) * 5)
        for b in bubbles {
            data += [b.position.x, b.position.y, b.radius, b.phase, b.alpha]
        }
        if data.isEmpty {
            data = [0, 0, 0, 0, 0]   // keep the shader argument non-empty
        }
        return data
    }

    // MARK: - Layout

    /// Rebuilds the cluster on a golden-angle spiral; bubbles grow in one after another.
    func reset(count: Int) {
        bubbles.removeAll()
        grabbedIndex = nil
        touchPoint = nil
        let golden = Float.pi * (3 - sqrt(5))
        let base = baseRadius
        for i in 0..<count {
            let angle = Float(i) * golden
            let distance = base * 1.05 * sqrt(Float(i))
            var bubble = Bubble(position: center + SIMD2(cos(angle), sin(angle)) * distance,
                                sizeFactor: Float.random(in: 0.65...1.2),
                                phase: Float.random(in: 0...100))
            bubble.delay = Float(i) * 0.025
            bubbles.append(bubble)
        }
    }

    /// Adds or removes bubbles to match the Count setting without rebuilding the cluster.
    func setCount(_ count: Int) {
        let alive = bubbles.indices.filter { bubbles[$0].isAlive }
        if alive.count > count {
            for index in alive.suffix(alive.count - count) {
                bubbles[index].popProgress = 0
            }
        } else if alive.count < count {
            for _ in 0..<(count - alive.count) {
                let angle = Float.random(in: 0...(2 * .pi))
                let p = center + SIMD2(cos(angle), sin(angle)) * baseRadius * 6
                spawn(at: p)
            }
        }
    }

    // MARK: - Touch / pointer

    func beginTouch(at point: SIMD2<Float>) {
        touchPoint = point
        if let index = bubbleIndex(at: point) {
            grabbedIndex = index
            grabOffset = bubbles[index].position - point
        } else {
            grabbedIndex = nil
        }
    }

    func moveTouch(to point: SIMD2<Float>) {
        touchPoint = point
    }

    func endTouch(at point: SIMD2<Float>, isTap: Bool, popOnTap: Bool) {
        if isTap {
            if let index = bubbleIndex(at: point) {
                if popOnTap { bubbles[index].popProgress = 0 }
            } else {
                spawn(at: point)
            }
        }
        grabbedIndex = nil
        touchPoint = nil
    }

    private func spawn(at point: SIMD2<Float>) {
        guard bubbles.count < Self.maximumCount else { return }
        bubbles.append(Bubble(position: point,
                              sizeFactor: Float.random(in: 0.65...1.2),
                              phase: Float.random(in: 0...100)))
    }

    // MARK: - Hawk

    /// The base bubble radius in points (before each bubble's own size factor).
    var bubbleRadius: Float { baseRadius }
    var viewBounds: SIMD2<Float> { bounds }

    func randomAliveBubble() -> SIMD2<Float>? {
        bubbles.filter { $0.isAlive && $0.radius > 1 }.randomElement()?.position
    }

    /// The alive bubble closest to `point`, if one is within `maximumDistance`.
    func nearestAliveBubble(to point: SIMD2<Float>, within maximumDistance: Float) -> SIMD2<Float>? {
        var best: (position: SIMD2<Float>, distance: Float)?
        for b in bubbles where b.isAlive {
            let distance = simd_length(b.position - point)
            if distance <= maximumDistance, distance < (best?.distance ?? .infinity) {
                best = (b.position, distance)
            }
        }
        return best?.position
    }

    /// Pops up to `limit` alive bubbles that touch a circle of `reach` around `point`.
    @discardableResult
    func popBubbles(near point: SIMD2<Float>, reach: Float, limit: Int) -> Int {
        guard limit > 0 else { return 0 }
        var popped = 0
        for i in bubbles.indices where bubbles[i].isAlive && bubbles[i].radius > 1 {
            if simd_length(bubbles[i].position - point) < bubbles[i].radius + reach {
                bubbles[i].popProgress = 0
                popped += 1
                if popped >= limit { break }
            }
        }
        return popped
    }

    /// Nudges bubbles near a fast-moving body along its path and outwards (air wake).
    func applyWake(at point: SIMD2<Float>, velocity: SIMD2<Float>, reach: Float, dt: Float) {
        let speed = simd_length(velocity)
        guard reach > 0, speed > 1 else { return }
        for i in bubbles.indices where bubbles[i].isAlive {
            let delta = bubbles[i].position - point
            let distance = simd_length(delta)
            guard distance < reach, distance > 0.001 else { continue }
            let falloff = 1 - distance / reach
            let push = velocity * 0.5 + delta / distance * speed * 0.7
            bubbles[i].velocity += push * falloff * falloff * dt * 2.5
        }
    }

    private func bubbleIndex(at point: SIMD2<Float>) -> Int? {
        var best: (index: Int, distance: Float)?
        for (i, b) in bubbles.enumerated() where b.isAlive {
            let distance = simd_length(b.position - point)
            if distance <= b.radius * 1.05, distance < (best?.distance ?? .infinity) {
                best = (i, distance)
            }
        }
        return best?.index
    }
}
