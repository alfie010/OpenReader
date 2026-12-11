//
//  OpenReaderApp.swift
//  OpenReader
//

import SwiftUI

@main
struct OpenReaderApp: App {
    @SceneBuilder
    var body: some Scene {
        #if os(macOS)
        WindowGroup {
            ContentView()
                .frame(minWidth: 760, minHeight: 620)
        }
        .defaultSize(width: 1040, height: 760)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified(showsTitle: true))
        #else
        WindowGroup {
            ContentView()
        }
        #endif
    }
}
