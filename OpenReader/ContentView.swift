//
//  ContentView.swift
//  OpenReader
//

import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var library = LibraryStore()

    var body: some View {
        LibraryView()
            .environment(library)
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    library.syncEngine.scheduleAutoIncrementalSync()
                }
            }
    }
}

#Preview {
    ContentView()
}
