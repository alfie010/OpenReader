//
//  ContentView.swift
//  OpenReader
//

import SwiftUI

struct ContentView: View {
    @State private var library = LibraryStore()

    var body: some View {
        LibraryView()
            .environment(library)
    }
}

#Preview {
    ContentView()
}
