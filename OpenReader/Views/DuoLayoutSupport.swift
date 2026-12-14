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
    /// True when horizontal margins should be symmetrically balanced to keep content 100% physically centered
    /// (both in Duo vertical-rail mode AND in any landscape posture with asymmetric camera/status safe areas).
    let usesSymmetricHorizontalCentering: Bool
    let safeAreaInsets: EdgeInsets
    let fullSize: CGSize
    let statusOnTrailingEdge: Bool
    let leadingGlobalGap: CGFloat
    let trailingGlobalGap: CGFloat

    static let inactive = DuoLayoutContext(
        isActive: false,
        isCompactRail: false,
        usesSymmetricHorizontalCentering: false,
        safeAreaInsets: EdgeInsets(),
        fullSize: .zero,
        statusOnTrailingEdge: false,
        leadingGlobalGap: 0,
        trailingGlobalGap: 0
    )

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

    /// Symmetric horizontal margin applied to BOTH leading and trailing edges of the main content
    /// (measured from the full physical screen edges), guaranteeing exact 50% physical centering
    /// while leaving clean breathing room beside the right vertical button rail or asymmetric sensor bar.
    var symmetricHorizontalMargin: CGFloat {
        if isActive {
            let railOuterSpan = railTrailingEdgePadding + railWidth + (isCompactRail ? 12 : 16)
            return max(safeAreaInsets.leading, safeAreaInsets.trailing, railOuterSpan, isCompactRail ? 64 : 76)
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

        // Activate vertical right rail whenever iOS reports a vertical toolbar edge (any Duo posture/orientation
        // with side status chrome), or as a fallback on unfolded Duo asymmetric dimensions.
        let isActive = hasSystemVerticalEdge || (horizontalSafeDiff >= 34 && isUnfoldedDuoDimensions)
        let isCompactRail = isActive && height < 520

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

        return DuoLayoutContext(
            isActive: isActive,
            isCompactRail: isCompactRail,
            usesSymmetricHorizontalCentering: usesSymmetricCentering,
            safeAreaInsets: safeAreaInsets,
            fullSize: CGSize(width: width, height: height),
            statusOnTrailingEdge: statusOnTrailing,
            leadingGlobalGap: leadingGap,
            trailingGlobalGap: trailingGap
        )
        #else
        return DuoLayoutContext(
            isActive: false,
            isCompactRail: false,
            usesSymmetricHorizontalCentering: false,
            safeAreaInsets: safeAreaInsets,
            fullSize: fullGlobalFrame.size,
            statusOnTrailingEdge: false,
            leadingGlobalGap: 0,
            trailingGlobalGap: 0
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
                        .padding(.leading, duo.contentLeadingInset)
                        .padding(.trailing, duo.contentTrailingInset)
                        .frame(width: fullProxy.size.width, height: fullProxy.size.height)

                    if duo.isActive {
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            VStack(spacing: 0) {
                                Spacer(minLength: duo.railTopClearance)
                                rightRail(duo)
                                    .environment(\.duoRailCompact, duo.isCompactRail)
                                Spacer(minLength: duo.isCompactRail ? 12 : 24)
                            }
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
            }
            .ignoresSafeArea(.container, edges: .horizontal)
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
            ZStack(alignment: .topTrailing) {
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
