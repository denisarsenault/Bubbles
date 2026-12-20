//
//  BubblesApp.swift
//  Bubbles
//
//  Author: Denis
//  Copyright © 2026 Denis Asrenault @ mybrightzone.org. All rights reserved.
//

import SwiftUI

@main
struct BubblesApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        #if os(macOS)
        .defaultSize(width: 430, height: 900)
        .windowStyle(.hiddenTitleBar)
        #endif
    }
}
