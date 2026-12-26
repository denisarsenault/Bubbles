//
//  ContentView.swift
//  Bubbles
//
//  Author: Denis
//  Copyright © 2026 Denis Asrenault @ mybrightzone.org. All rights reserved.
//

import SwiftUI

struct ContentView: View {
    @State private var settings = BubbleSettings()
    @State private var simulation = BubbleSimulation()
    @State private var hawk = HawkController()
    @State private var showSettings = false
    @State private var startDate = Date()
    @State private var touchStartDate: Date?

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation) { timeline in
                let time = timeline.date.timeIntervalSince(startDate)
                let data = simulation.advance(to: time, size: geometry.size, settings: settings)
                let hawkPose = hawk.step(to: time, simulation: simulation, settings: settings)

                ZStack {
                    Rectangle()
                        .fill(.black)
                        .colorEffect(ShaderLibrary.sunsetClouds(
                            .float2(geometry.size),
                            .float(time),
                            .float(settings.cloudSpeed)))
                        .layerEffect(ShaderLibrary.bubbles(
                            .float2(geometry.size),
                            .float(time),
                            .floatArray(data),
                            .float(settings.iridescence),
                            .float(settings.refraction)),
                                     maxSampleOffset: CGSize(width: 300, height: 300))

                    HawkView(pose: hawkPose)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(touchGesture)
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) { controls }
        .onChange(of: settings.bubbleCount) {
            simulation.setCount(Int(settings.bubbleCount))
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(settings: settings)
        }
        #if os(iOS)
        .preferredColorScheme(.dark)
        #else
        .frame(minWidth: 320, minHeight: 480)
        #endif
    }

    // MARK: - Controls

    private var controls: some View {
        HStack {
            RoundIconButton(systemName: "arrow.counterclockwise", help: "Reset bubbles") {
                simulation.reset(count: Int(settings.bubbleCount))
                hawk.sendAway()
            }
            Spacer()
            RoundIconButton(systemName: "gearshape.fill", help: "Settings") {
                showSettings = true
            }
        }
        .padding(.horizontal, 20)
        #if os(macOS)
        .padding(.top, 28)
        #else
        .padding(.top, 8)
        #endif
    }

    // MARK: - Touch / click handling

    private var touchGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let point = SIMD2<Float>(Float(value.location.x), Float(value.location.y))
                if touchStartDate == nil {
                    touchStartDate = Date()
                    simulation.beginTouch(at: point)
                } else {
                    simulation.moveTouch(to: point)
                }
            }
            .onEnded { value in
                let point = SIMD2<Float>(Float(value.location.x), Float(value.location.y))
                let moved = hypot(value.translation.width, value.translation.height)
                let held = Date().timeIntervalSince(touchStartDate ?? Date())
                simulation.endTouch(at: point,
                                    isTap: moved < 8 && held < 0.35,
                                    popOnTap: settings.popOnTap)
                touchStartDate = nil
            }
    }
}

private struct RoundIconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.black.opacity(0.35)))
                .background(Circle().fill(.ultraThinMaterial))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

#Preview {
    ContentView()
}
