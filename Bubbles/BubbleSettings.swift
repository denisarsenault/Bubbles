//
//  BubbleSettings.swift
//  Bubbles
//
//  Author: Denis
//  Copyright © 2026 Denis Asrenault @ mybrightzone.org. All rights reserved.
//

import Foundation
import Observation

@Observable
final class BubbleSettings {
    var bubbleCount: Double = 26
    var bubbleSize: Double = 1.0
    var iridescence: Double = 1.0
    var refraction: Double = 0.65
    var cohesion: Double = 1.0
    var cloudSpeed: Double = 1.0
    var popOnTap: Bool = true
    var hawkEnabled: Bool = true
    var hawkFrequency: Double = 1.0

    func restoreDefaults() {
        let defaults = BubbleSettings()
        bubbleCount = defaults.bubbleCount
        bubbleSize = defaults.bubbleSize
        iridescence = defaults.iridescence
        refraction = defaults.refraction
        cohesion = defaults.cohesion
        cloudSpeed = defaults.cloudSpeed
        popOnTap = defaults.popOnTap
        hawkEnabled = defaults.hawkEnabled
        hawkFrequency = defaults.hawkFrequency
    }
}
