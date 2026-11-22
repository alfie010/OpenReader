import SwiftUI

extension View {
    @ViewBuilder
    func readerHiddenNavigationBar() -> some View {
        #if os(iOS)
        self
            .navigationBarBackButtonHidden(true)
            .toolbar(.hidden, for: .navigationBar)
        #else
        self
        #endif
    }

    @ViewBuilder
    func readerSettingsSheetPresentation() -> some View {
        #if os(iOS)
        self
            .presentationDetents([.height(374)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(28)
        #else
        self
        #endif
    }
}
