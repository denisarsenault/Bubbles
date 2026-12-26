//
//  SettingsView.swift
//  Bubbles
//
//  Author: Denis
//  Copyright © 2026 Denis Asrenault @ mybrightzone.org. All rights reserved.
//

import SwiftUI

struct SettingsView: View {
    @Bindable var settings: BubbleSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Bubbles") {
                    SliderRow(title: "Count", value: $settings.bubbleCount, range: 5...60, step: 1, format: "%.0f")
                    SliderRow(title: "Size", value: $settings.bubbleSize, range: 0.5...1.8, format: "%.2f×")
                    SliderRow(title: "Iridescence", value: $settings.iridescence, range: 0...1.6, format: "%.2f")
                    SliderRow(title: "Refraction", value: $settings.refraction, range: 0...1, format: "%.2f")
                    SliderRow(title: "Cohesion", value: $settings.cohesion, range: 0.1...2.5, format: "%.2f")
                }
                Section {
                    Toggle("Pop bubbles on tap", isOn: $settings.popOnTap)
                } header: {
                    Text("Interaction")
                } footer: {
                    Text("Drag a bubble to move or fling it. Drag on empty sky to push bubbles away. Tap empty sky to blow a new bubble.")
                }
                Section {
                    Toggle("Hawk hunts bubbles", isOn: $settings.hawkEnabled)
                    SliderRow(title: "Hawk frequency", value: $settings.hawkFrequency, range: 0.25...3, format: "%.2f×")
                        .disabled(!settings.hawkEnabled)
                } header: {
                    Text("Hawk")
                } footer: {
                    Text("Every so often a red-tailed hawk swoops in and pops a bubble or two.")
                }
                Section("Sky") {
                    SliderRow(title: "Cloud speed", value: $settings.cloudSpeed, range: 0...4, format: "%.2f")
                }
                Section {
                    Button("Restore Defaults") { settings.restoreDefaults() }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 520)
        #else
        .presentationDetents([.medium, .large])
        #endif
    }
}

private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double? = nil
    let format: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: format, value))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if let step {
                Slider(value: $value, in: range, step: step)
            } else {
                Slider(value: $value, in: range)
            }
        }
    }
}
