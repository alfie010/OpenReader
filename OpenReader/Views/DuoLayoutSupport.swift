import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

private struct DuoRailCompactEnvironmentKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var duoRailCompact: Bool {
        get { self[DuoRailCompactEnvironmentKey.self] }
        set { self[DuoRailCompactEnvironmentKey.self] = newValue }
    }
}

/// Describes the physical geometry and vertical-rail layout state across ALL device postures:
/// - iPhone Duo unfolded landscape (`951×669 pt`) & 180° rotated landscape
/// - iPhone Duo unfolded portrait (`669×951 pt`)
/// - iPhone Duo folded/closed portrait (`466×678 pt`) & closed landscape (`678×466 pt`)
/// - Regular iPhone portrait/landscape (including asymmetric Dynamic Island safe areas), iPad, macOS
struct DuoLayoutContext: Equatable {
    /// True when the system exposes a vertical side toolbar/status edge (or unfolded Duo side strip)
    /// and we should present the vertical Liquid Glass action rail on the right edge.
    let isActive: Bool
    /// True when the vertical rail is shown in a compact-height posture (e.g. closed landscape `466 pt` tall).
    let isCompactRail: Bool
    /// True on iPhone Duo unfolded landscape (`951×669 pt`), where the right-edge system status bar
    /// overlaps wide content unless explicitly hidden.
    let isUnfoldedDuoLandscape: Bool
    /// True on iPhone Duo unfolded portrait (`669×951 pt`) where the time & Wi-Fi cluster sit only in
    /// the top-right corner, leaving the top-left/center open so the top toolbar sits side-by-side with the time.
    let isTopBarBesideStatus: Bool
    /// True when horizontal margins should be symmetrically balanced to keep content 100% physically centered
    /// (both in Duo vertical-rail mode AND in any landscape posture with asymmetric camera/status safe areas).
    let usesSymmetricHorizontalCentering: Bool
    let safeAreaInsets: EdgeInsets
    let fullSize: CGSize
    let statusOnTrailingEdge: Bool
    let leadingGlobalGap: CGFloat
    let trailingGlobalGap: CGFloat
    let topGlobalGap: CGFloat
    let bottomGlobalGap: CGFloat

    static let inactive = DuoLayoutContext(
        isActive: false,
        isCompactRail: false,
        isUnfoldedDuoLandscape: false,
        isTopBarBesideStatus: false,
        usesSymmetricHorizontalCentering: false,
        safeAreaInsets: EdgeInsets(),
        fullSize: .zero,
        statusOnTrailingEdge: false,
        leadingGlobalGap: 0,
        trailingGlobalGap: 0,
        topGlobalGap: 0,
        bottomGlobalGap: 0
    )

    var isLandscape: Bool {
        fullSize.width > fullSize.height
    }

    /// True across all 4 postures of iPhone Duo (unfolded landscape/portrait & closed landscape/portrait),
    /// and false on macOS, iPad, and regular iPhones.
    var isDuoDevice: Bool {
        isActive || isTopBarBesideStatus
    }

    /// Trailing clearance reserved for the top-right time + Wi-Fi cluster in Duo portrait.
    var topBarTrailingClearance: CGFloat {
        isTopBarBesideStatus ? 132 : 0
    }

    /// Top padding from the physical screen top edge that vertically centers a toolbar of `barHeight`
    /// alongside the iPhone Duo portrait status cluster (measured centerY ≈ 43.3 pt).
    func topBarTopPadding(barHeight: CGFloat, fallback: CGFloat = 6) -> CGFloat {
        guard isTopBarBesideStatus else { return fallback }
        return max(8, (43.3 - barHeight * 0.5).rounded())
    }

    /// Width of the sleek vertical Liquid Glass button rail on the right edge.
    var railWidth: CGFloat { isCompactRail ? 42 : 48 }

    /// Distance from the physical right screen edge to the outer edge of the vertical rail.
    /// Aligns the rail's horizontal center directly underneath the iPhone Duo status cluster.
    var railTrailingEdgePadding: CGFloat {
        guard isActive else { return 12 }
        let trailingSafe = safeAreaInsets.trailing
        let baseCenter: CGFloat = isCompactRail ? 30 : 35
        let targetCenterFromEdge = max(baseCenter, min(trailingSafe * 0.52, 46))
        return max(6, targetCenterFromEdge - railWidth / 2)
    }

    /// Trailing padding inside the `fullProxy` coordinate space so the rail aligns to the
    /// exact physical right edge of the window.
    var railTrailingPaddingInStage: CGFloat {
        max(4, railTrailingEdgePadding - trailingGlobalGap)
    }

    /// Top clearance above the right vertical rail so it never collides with the clock/Wi-Fi cluster.
    var railTopClearance: CGFloat {
        if statusOnTrailingEdge {
            return isCompactRail ? 82 : 104
        }
        return isCompactRail ? 14 : 24
    }

    /// Symmetric horizontal margin applied to BOTH leading and trailing edges of the main content:
    /// - On iPhone Duo (`isActive == true`): ZERO added side padding — content spans the full
    ///   physical screen width edge-to-edge (100% centered), while the Liquid Glass action rail
    ///   floats directly over the right edge of the content.
    /// - On other landscape devices with hardware cutouts (e.g. Dynamic Island): symmetric safe-area margin.
    var symmetricHorizontalMargin: CGFloat {
        if isActive {
            return max(leadingGlobalGap, trailingGlobalGap)
        }
        if usesSymmetricHorizontalCentering {
            return max(safeAreaInsets.leading, safeAreaInsets.trailing)
        }
        return 0
    }

    /// Leading padding to apply inside the full-horizontal-bleed stage.
    var contentLeadingInset: CGFloat {
        if usesSymmetricHorizontalCentering {
            return max(0, symmetricHorizontalMargin - leadingGlobalGap)
        }
        return max(0, safeAreaInsets.leading - leadingGlobalGap)
    }

    /// Trailing padding to apply inside the full-horizontal-bleed stage.
    var contentTrailingInset: CGFloat {
        if usesSymmetricHorizontalCentering {
            return max(0, symmetricHorizontalMargin - trailingGlobalGap)
        }
        return max(0, safeAreaInsets.trailing - trailingGlobalGap)
    }

    /// Top padding to apply inside the full-bleed stage:
    /// - iPhone Duo portrait (`isTopBarBesideStatus`): ZERO top inset so the top toolbar aligns
    ///   directly beside the top-right time & Wi-Fi cluster and book pages extend edge-to-edge.
    /// - All other postures: preserves standard top safe-area inset.
    var contentTopInset: CGFloat {
        if isTopBarBesideStatus {
            return 0
        }
        return max(0, safeAreaInsets.top - topGlobalGap)
    }

    /// Bottom padding to apply inside the full-bleed stage:
    /// - iPhone Duo: ZERO bottom padding across all postures so content extends cleanly to the bottom edge.
    /// - iPad / regular iPhone: preserves standard bottom safe-area inset for the home indicator.
    var contentBottomInset: CGFloat {
        if isDuoDevice {
            return 0
        }
        return max(0, safeAreaInsets.bottom - bottomGlobalGap)
    }

    static func resolve(
        safeAreaInsets: EdgeInsets,
        safeSize: CGSize,
        fullGlobalFrame: CGRect,
        toolbarVerticalEdge: HorizontalEdge?
    ) -> DuoLayoutContext {
        #if os(iOS)
        let windowBounds: CGRect = {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let window = scenes
                .first(where: { $0.activationState == .foregroundActive })?
                .windows.first(where: \.isKeyWindow)
                ?? scenes.first?.windows.first
            return window?.bounds ?? fullGlobalFrame
        }()

        let width = windowBounds.width > 0
            ? windowBounds.width
            : (fullGlobalFrame.width > 0 ? fullGlobalFrame.width : safeSize.width + safeAreaInsets.leading + safeAreaInsets.trailing)
        let height = windowBounds.height > 0
            ? windowBounds.height
            : (fullGlobalFrame.height > 0 ? fullGlobalFrame.height : safeSize.height + safeAreaInsets.top + safeAreaInsets.bottom)

        let hasSystemVerticalEdge = (toolbarVerticalEdge != nil)
        let horizontalSafeDiff = abs(safeAreaInsets.trailing - safeAreaInsets.leading)
        let isUnfoldedDuoDimensions = width >= 680 && height >= 480
        // Uniquely matches iPhone Duo unfolded landscape (`951×669 pt`, invariant to status bar visibility;
        // regular iPhones are <= 440 pt tall in landscape, iPads are >= 744 pt tall in landscape).
        let isUnfoldedDuoLandscape = width > height && width >= 820 && height >= 560 && height < 720

        // Activate vertical right rail whenever iOS reports a vertical toolbar edge (any Duo posture/orientation
        // with side status chrome), on unfolded Duo landscape, or as a fallback on asymmetric Duo dimensions.
        let isActive = hasSystemVerticalEdge || isUnfoldedDuoLandscape || (horizontalSafeDiff >= 34 && isUnfoldedDuoDimensions)
        let isCompactRail = isActive && height < 520

        // Detect iPhone Duo unfolded portrait (`669×951 pt`): portrait width >= 560 with tall top safe area
        // (unlike regular iPhone width <= 466 or iPad top safe area == 24 pt).
        let isTopBarBesideStatus = !isActive && height > width && width >= 560 && safeAreaInsets.top >= 52

        // Keep content 100% physically centered in Duo rail mode AND in any landscape posture
        // where one side has a larger safe area (e.g. closed Duo landscape or iPhone Dynamic Island landscape).
        let isLandscapeAsymmetric = width > height && horizontalSafeDiff >= 12
        let usesSymmetricCentering = isActive || isLandscapeAsymmetric

        let statusOnTrailing: Bool = {
            if let edge = toolbarVerticalEdge {
                return edge == .trailing
            }
            return safeAreaInsets.trailing >= safeAreaInsets.leading
        }()

        let leadingGap = fullGlobalFrame.width > 0 ? fullGlobalFrame.minX : 0
        let trailingGap = fullGlobalFrame.width > 0 ? (width - fullGlobalFrame.maxX) : 0
        let topGap = fullGlobalFrame.height > 0 ? fullGlobalFrame.minY : 0
        let bottomGap = fullGlobalFrame.height > 0 ? (height - fullGlobalFrame.maxY) : 0

        return DuoLayoutContext(
            isActive: isActive,
            isCompactRail: isCompactRail,
            isUnfoldedDuoLandscape: isUnfoldedDuoLandscape,
            isTopBarBesideStatus: isTopBarBesideStatus,
            usesSymmetricHorizontalCentering: usesSymmetricCentering,
            safeAreaInsets: safeAreaInsets,
            fullSize: CGSize(width: width, height: height),
            statusOnTrailingEdge: statusOnTrailing,
            leadingGlobalGap: leadingGap,
            trailingGlobalGap: trailingGap,
            topGlobalGap: topGap,
            bottomGlobalGap: bottomGap
        )
        #else
        return DuoLayoutContext(
            isActive: false,
            isCompactRail: false,
            isUnfoldedDuoLandscape: false,
            isTopBarBesideStatus: false,
            usesSymmetricHorizontalCentering: false,
            safeAreaInsets: safeAreaInsets,
            fullSize: fullGlobalFrame.size,
            statusOnTrailingEdge: false,
            leadingGlobalGap: 0,
            trailingGlobalGap: 0,
            topGlobalGap: 0,
            bottomGlobalGap: 0
        )
        #endif
    }
}

/// Full-bleed adaptive container that:
/// 1. Probes the true system `safeAreaInsets` and `@Environment(\.toolbarVerticalEdge)`.
/// 2. Hosts the main `content` symmetrically centered on the physical screen across folded, unfolded,
///    portrait, and landscape postures.
/// 3. Places an optional vertical `rightRail` inside the physical right edge strip whenever vertical
///    rail mode is active, fully within bounds for native hit-testing, menus, and popovers.
struct DuoAdaptiveShell<Background: View, Content: View, RightRail: View>: View {
    #if os(iOS)
    @Environment(\.toolbarVerticalEdge) private var toolbarVerticalEdge
    #endif

    @State private var measuredSafeInsets = EdgeInsets()
    @State private var measuredSafeSize: CGSize = .zero

    private let railVisible: Bool
    private let background: () -> Background
    private let content: (DuoLayoutContext) -> Content
    private let rightRail: (DuoLayoutContext) -> RightRail

    init(
        railVisible: Bool = true,
        @ViewBuilder background: @escaping () -> Background,
        @ViewBuilder content: @escaping (DuoLayoutContext) -> Content,
        @ViewBuilder rightRail: @escaping (DuoLayoutContext) -> RightRail
    ) {
        self.railVisible = railVisible
        self.background = background
        self.content = content
        self.rightRail = rightRail
    }

    private var resolvedVerticalEdge: HorizontalEdge? {
        #if os(iOS)
        return toolbarVerticalEdge
        #else
        return nil
        #endif
    }

    var body: some View {
        ZStack {
            background()
                .ignoresSafeArea()

            // Probe layer: respects system safe areas so we always read true leading/trailing insets
            // across live fold/unfold and rotation transitions.
            GeometryReader { safeProxy in
                Color.clear
                    .onAppear {
                        measuredSafeInsets = safeProxy.safeAreaInsets
                        measuredSafeSize = safeProxy.size
                    }
                    .onChange(of: safeProxy.safeAreaInsets) { _, newInsets in
                        measuredSafeInsets = newInsets
                    }
                    .onChange(of: safeProxy.size) { _, newSize in
                        measuredSafeSize = newSize
                    }
            }
            .allowsHitTesting(false)

            // Full-horizontal-width stage: guarantees both exact 50% physical centering
            // and 100% hit-testable right-edge rail buttons across all orientations.
            GeometryReader { fullProxy in
                let duo = DuoLayoutContext.resolve(
                    safeAreaInsets: measuredSafeInsets,
                    safeSize: measuredSafeSize,
                    fullGlobalFrame: fullProxy.frame(in: .global),
                    toolbarVerticalEdge: resolvedVerticalEdge
                )

                ZStack {
                    content(duo)
                        .padding(.top, duo.contentTopInset)
                        .padding(.leading, duo.contentLeadingInset)
                        .padding(.trailing, duo.contentTrailingInset)
                        .padding(.bottom, duo.contentBottomInset)
                        .frame(width: fullProxy.size.width, height: fullProxy.size.height)

                    if duo.isActive {
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            VStack(spacing: 0) {
                                Spacer(minLength: duo.isUnfoldedDuoLandscape ? 16 : duo.railTopClearance)
                                rightRail(duo)
                                    .environment(\.duoRailCompact, duo.isCompactRail)
                            }
                            .padding(.bottom, duo.isCompactRail ? 54 : 68)
                            .padding(.trailing, duo.railTrailingPaddingInStage)
                        }
                        .frame(width: fullProxy.size.width, height: fullProxy.size.height)
                        .opacity(railVisible ? 1 : 0)
                        .offset(x: railVisible ? 0 : 12)
                        .allowsHitTesting(railVisible)
                        .animation(.easeInOut(duration: 0.2), value: railVisible)
                        .zIndex(20)
                    }
                }
                #if os(iOS)
                .statusBarHidden(duo.isUnfoldedDuoLandscape)
                #endif
            }
            .ignoresSafeArea(.container, edges: [.horizontal, .top, .bottom])
        }
    }
}

/// Vertical Liquid Glass capsule holding quick-access tool buttons along the right edge of iPhone Duo.
struct DuoRightActionRail<Content: View>: View {
    @Environment(\.duoRailCompact) private var isCompact
    let tint: Color
    let content: () -> Content

    init(tint: Color, @ViewBuilder content: @escaping () -> Content) {
        self.tint = tint
        self.content = content
    }

    var body: some View {
        VStack(spacing: isCompact ? 2 : 4) {
            content()
        }
        .padding(.vertical, isCompact ? 5 : 6)
        .frame(width: isCompact ? 42 : 48)
        .liquidGlassCapsule(tint: tint, interactive: true)
    }
}

/// Subtle horizontal divider inside a `DuoRightActionRail`.
struct DuoRailDivider: View {
    @Environment(\.duoRailCompact) private var isCompact
    let color: Color

    var body: some View {
        Rectangle()
            .fill(color.opacity(0.14))
            .frame(width: isCompact ? 18 : 22, height: 1)
            .padding(.vertical, isCompact ? 2 : 3)
    }
}

/// Uniform circular icon button designed for `DuoRightActionRail`.
struct DuoRailButton: View {
    @Environment(\.duoRailCompact) private var isCompact
    let systemName: String
    let label: String
    var foreground: Color
    var badgeColor: Color? = nil
    var filledAccent: Color? = nil
    var iconSize: CGFloat = 15.5
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        let hitSize: CGFloat = isCompact ? 34 : 40
        let fillSize: CGFloat = isCompact ? 30 : 36
        let resolvedIconSize: CGFloat = isCompact ? max(13, iconSize - 1.5) : iconSize

        Button(action: action) {
            ZStack {
                if let filledAccent {
                    Circle()
                        .fill(filledAccent)
                        .frame(width: fillSize, height: fillSize)
                }

                Image(systemName: systemName)
                    .font(.system(size: resolvedIconSize, weight: .semibold))
                    .foregroundStyle(filledAccent != nil ? Color.white : foreground)
                    .frame(width: hitSize, height: hitSize)
                    .contentShape(Circle())
            }
            .overlay(alignment: .topTrailing) {
                if let badgeColor {
                    Circle()
                        .fill(badgeColor)
                        .frame(width: 6, height: 6)
                        .offset(x: isCompact ? -5 : -7, y: isCompact ? 6 : 8)
                }
            }
            .frame(width: hitSize, height: hitSize)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1)
        .accessibilityLabel(label)
    }
}
