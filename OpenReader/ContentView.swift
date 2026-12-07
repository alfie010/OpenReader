//
//  ContentView.swift
//  OpenReader
//

import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppLanguageKeys.preference) private var appLanguageRaw: String = AppLanguage.system.rawValue
    @State private var library = LibraryStore()

    private var appLanguage: AppLanguage {
        AppLanguage(rawValue: appLanguageRaw) ?? .system
    }

    var body: some View {
        LibraryView()
            .environment(library)
            .environment(\.locale, appLanguage.resolvedLocale)
            .ignoresSafeArea(.keyboard)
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
