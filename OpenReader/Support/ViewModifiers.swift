import SwiftUI
import Observation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

#if canImport(UIKit)
/// Tracks software keyboard geometry and only reports a keyboard top edge when
/// the keyboard is full-width and docked to the bottom of the window.
/// Floating / undocked / split iPad keyboards and compact hardware shortcut bars
/// intentionally report `nil` so content never shifts or leaves empty gaps.
@Observable
@MainActor
final class AdaptiveKeyboardObserver {
    private(set) var dockedKeyboardTopY: CGFloat?
    private(set) var animationDuration: Double = 0.25

    @ObservationIgnored
    private var tokens: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        let changeToken = center.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let userInfo = notification.userInfo
            let endFrame = (userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
            let duration = (userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
            MainActor.assumeIsolated {
                self?.handleFrameChange(rawEndFrame: endFrame, duration: duration)
            }
        }

        let didChangeToken = center.addObserver(
            forName: UIResponder.keyboardDidChangeFrameNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let userInfo = notification.userInfo
            let endFrame = (userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
            MainActor.assumeIsolated {
                self?.handleFrameChange(rawEndFrame: endFrame, duration: 0.2)
            }
        }

        let hideToken = center.addObserver(
            forName: UIResponder.keyboardWillHideNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
            MainActor.assumeIsolated {
                self?.animationDuration = duration
                self?.dockedKeyboardTopY = nil
            }
        }

        tokens = [changeToken, didChangeToken, hideToken]
    }

    deinit {
        let center = NotificationCenter.default
        for token in tokens {
            center.removeObserver(token)
        }
    }

    private func handleFrameChange(rawEndFrame: CGRect?, duration: Double) {
        animationDuration = max(0.15, duration)
        guard let rawEndFrame, !rawEndFrame.isEmpty else {
            dockedKeyboardTopY = nil
            return
        }

        guard let window = activeKeyWindow() else {
            dockedKeyboardTopY = nil
            return
        }

        let windowBounds = window.bounds
        let frameInWindow = window.convert(rawEndFrame, from: nil)
        let intersection = frameInWindow.intersection(windowBounds)

        // Ignore hidden keyboards, floating mini-keyboards (narrow width ~320pt on iPad),
        // undocked/split keyboards (detached from bottom), and thin hardware shortcut bars.
        let isFullWidth = frameInWindow.width >= windowBounds.width - 24
        let isPadDockedWidth = UIDevice.current.userInterfaceIdiom == .pad ? frameInWindow.width >= 520 : true
        let isDockedAtBottom = frameInWindow.maxY >= windowBounds.height - 16
        let hasDockedSoftwareHeight = intersection.height >= 140

        if isFullWidth && isPadDockedWidth && isDockedAtBottom && hasDockedSoftwareHeight {
            dockedKeyboardTopY = frameInWindow.minY
        } else {
            dockedKeyboardTopY = nil
        }
    }

    private func activeKeyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return activeScene?.windows.first { $0.isKeyWindow } ?? activeScene?.windows.first
    }
}

private struct AdaptiveDockedKeyboardModifier: ViewModifier {
    @State private var observer = AdaptiveKeyboardObserver()
    @State private var containerMaxY: CGFloat = 0

    private var dockedBottomInset: CGFloat {
        guard let keyboardTopY = observer.dockedKeyboardTopY, containerMaxY > 0 else {
            return 0
        }
        return max(0, containerMaxY - keyboardTopY)
    }

    func body(content: Content) -> some View {
        content
            .padding(.bottom, dockedBottomInset)
            .animation(.easeOut(duration: observer.animationDuration), value: dockedBottomInset)
            .ignoresSafeArea(.keyboard)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.frame(in: .global).maxY
            } action: { newMaxY in
                containerMaxY = newMaxY
            }
    }
}
#endif

extension View {
    /// Prevents SwiftUI from shifting content when an iPad floating / undocked keyboard is shown,
    /// while still smoothly lifting the bottom edge for a full-width docked software keyboard.
    @ViewBuilder
    func adaptiveDockedKeyboardAvoidance() -> some View {
        #if canImport(UIKit)
        self.modifier(AdaptiveDockedKeyboardModifier())
        #else
        self
        #endif
    }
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

    /// Keeps the macOS window titlebar & toolbar tinted to the active reading theme
    /// (including across live window resize drags so AppKit never reverts the top bar to white).
    @ViewBuilder
    func macWindowToolbarTheme(backgroundColor: Color, colorScheme: ColorScheme?) -> some View {
        #if os(macOS)
        self
            .toolbarBackground(backgroundColor, for: .windowToolbar)
            .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
            .toolbarColorScheme(colorScheme, for: .windowToolbar)
            .background(
                MacWindowAppearanceSyncView(
                    backgroundColor: backgroundColor,
                    colorScheme: colorScheme
                )
            )
        #else
        self
        #endif
    }

    @ViewBuilder
    func readerSettingsSheetPresentation() -> some View {
        #if os(iOS)
        self
            .presentationDetents([.height(640), .large])
            .presentationDragIndicator(.visible)
        #else
        self
            .frame(minWidth: 460, idealWidth: 500, minHeight: 600, idealHeight: 630)
        #endif
    }

    /// Native Liquid Glass capsule surface (toolbars, floating bars, pills, action buttons).
    func liquidGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        let base: Glass = tint.map { Glass.regular.tint($0) } ?? .regular
        let resolved: Glass = interactive ? base.interactive() : base
        return self.glassEffect(resolved, in: .capsule)
    }

    /// Native Liquid Glass circular control surface (icon buttons, close buttons).
    func liquidGlassCircle(
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        let base: Glass = tint.map { Glass.regular.tint($0) } ?? .regular
        let resolved: Glass = interactive ? base.interactive() : base
        return self.glassEffect(resolved, in: .circle)
    }

    /// Native Liquid Glass rounded card surface (floating overlays, popovers, translation card, search results).
    func liquidGlassCard(
        cornerRadius: CGFloat = 18,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        let base: Glass = tint.map { Glass.regular.tint($0) } ?? .regular
        let resolved: Glass = interactive ? base.interactive() : base
        return self.glassEffect(resolved, in: .rect(cornerRadius: cornerRadius))
    }

    /// Warm translucent Liquid Glass sheet surface that honors Paper / Sage / Night themes
    /// while letting iOS/macOS Liquid Glass sheet chrome shine around edges.
    @ViewBuilder
    func readerGlassSheetBackground(theme: ReaderTheme) -> some View {
        #if os(iOS)
        self
            .background(theme.pageColor.opacity(0.68).ignoresSafeArea())
            .presentationBackground(.regularMaterial)
        #else
        self
            .background(theme.pageColor.opacity(0.82).ignoresSafeArea())
            .presentationBackground(.regularMaterial)
        #endif
    }

    /// Surface modifier for panels that render either as a modal `.sheet` (portrait)
    /// or inside the right-hand inspector sidebar (landscape).
    @ViewBuilder
    func readerPanelSurface(theme: ReaderTheme, isSidebar: Bool) -> some View {
        if isSidebar {
            self
                .background(theme.pageColor.opacity(theme == .night ? 0.84 : 0.78))
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(theme.inkColor.opacity(theme == .night ? 0.14 : 0.09), lineWidth: 0.8)
                }
                .shadow(color: .black.opacity(theme == .night ? 0.34 : 0.10), radius: 22, x: -4, y: 6)
        } else {
            self.readerGlassSheetBackground(theme: theme)
        }
    }
}

#if os(macOS)
private struct MacWindowAppearanceSyncView: NSViewRepresentable {
    let backgroundColor: Color
    let colorScheme: ColorScheme?

    func makeNSView(context: Context) -> MacWindowAppearanceObserverNSView {
        let view = MacWindowAppearanceObserverNSView(frame: .zero)
        view.apply(backgroundColor: backgroundColor, colorScheme: colorScheme)
        return view
    }

    func updateNSView(_ nsView: MacWindowAppearanceObserverNSView, context: Context) {
        nsView.apply(backgroundColor: backgroundColor, colorScheme: colorScheme)
    }
}

private final class MacWindowAppearanceObserverNSView: NSView {
    private var targetColor: NSColor = .windowBackgroundColor
    private var targetAppearance: NSAppearance?
    private var resizeObservers: [NSObjectProtocol] = []

    deinit {
        removeObservers()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeObservers()
        guard let window else { return }
        syncWindow(window)
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.willStartLiveResizeNotification,
            NSWindow.didResizeNotification,
            NSWindow.didEndLiveResizeNotification,
            NSWindow.didBecomeKeyNotification
        ]
        resizeObservers = names.map { name in
            center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let win = self.window else { return }
                    self.syncWindow(win)
                }
            }
        }
    }

    func apply(backgroundColor: Color, colorScheme: ColorScheme?) {
        targetColor = NSColor(backgroundColor)
        switch colorScheme {
        case .dark:
            targetAppearance = NSAppearance(named: .darkAqua)
        case .light:
            targetAppearance = NSAppearance(named: .aqua)
        case nil:
            targetAppearance = nil
        @unknown default:
            targetAppearance = nil
        }
        if let window {
            syncWindow(window)
        }
    }

    private func syncWindow(_ window: NSWindow) {
        window.titlebarAppearsTransparent = true
        window.backgroundColor = targetColor
        if window.appearance != targetAppearance {
            window.appearance = targetAppearance
        }
        window.contentView?.wantsLayer = true
    }

    private func removeObservers() {
        let center = NotificationCenter.default
        for token in resizeObservers {
            center.removeObserver(token)
        }
        resizeObservers.removeAll()
    }
}
#endif
