# Bubbles

An iOS + macOS SwiftUI app: an iridescent soap-bubble cluster floating over an animated sunset sky, with a reset button and a settings panel. Bubbles react to touch and mouse.

## Requirements
- Xcode 16 or later (the project uses folder-synchronized groups, so new files dropped into `Bubbles/` are picked up automatically)
- iOS 17+ / iPadOS 17+ / macOS 14+ (SwiftUI Metal shader effects)

## Run
1. Open `Bubbles.xcodeproj`.
2. Pick the **Bubbles** scheme, then an iPhone simulator, a device, or **My Mac**.
3. For a device, set your team under Signing & Capabilities and change the bundle id (`com.example.Bubbles`).

## Interaction
| Gesture | Result |
| --- | --- |
| Drag a bubble | Grab it, move it, release to fling |
| Drag on empty sky | Pushes nearby bubbles away |
| Tap a bubble | Pops it (toggle in Settings) |
| Tap empty sky | Blows a new bubble there |
| ↺ button | Rebuilds the cluster |
| ⚙ button | Count, size, iridescence, refraction, cohesion, cloud speed |

## How it works
- `Shaders.metal`
  - `sunsetClouds` (`.colorEffect`): domain-warped fbm clouds lit from a sun behind them.
  - `bubbles` (`.layerEffect`): for each pixel inside a bubble it samples the sky through a lens, adds thin-film interference colour (real 650/532/450 nm wavelengths over a swirling film thickness), a rim and two specular highlights. Bubble data arrives as a float array (x, y, radius, phase, alpha).
- `BubbleSimulation.swift`: plain Swift physics. Spring toward a drifting anchor, soft inelastic collisions, damping, wall bounds, grab/repel/pop/spawn.
- `ContentView.swift`: `TimelineView(.animation)` steps the simulation each frame and feeds the shaders; a `DragGesture` drives touch on iOS and mouse on macOS.

## Copyright
Author: Denis

Copyright © 2026 Denis Arsenault, mybrightzone.org. All rights reserved.
