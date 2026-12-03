import SwiftUI
#if canImport(AppKit) && !canImport(UIKit)
import AppKit

/// Normalized scroll wheel payload delivered from AppKit's `NSEvent.scrollWheel`.
struct MacScrollEvent {
    let deltaX: CGFloat
    let deltaY: CGFloat
    let location: CGPoint
    let hasPreciseDeltas: Bool
    let phase: NSEvent.Phase
    let momentumPhase: NSEvent.Phase
    let modifierFlags: NSEvent.ModifierFlags
}

/// Normalized trackpad pinch-magnify payload delivered from AppKit's `NSEvent.magnify`.
struct MacMagnifyEvent {
    let magnification: CGFloat
    let location: CGPoint
    let phase: NSEvent.Phase
}

/// Native AppKit input stage for macOS reading views:
/// - Two-finger scroll / drag (`scrollWheel`) for 2D panning when zoomed or smooth page turns
/// - Trackpad pinch (`magnify`) anchored at the pointer
/// - Single-finger click & drag (`mouseDown` / `mouseDragged` / `mouseUp`) for immediate text selection
/// - Dynamic I-beam cursor when hovering over selectable text
struct MacReaderInputOverlay: NSViewRepresentable {
    let isEnabled: Bool
    let isHandwritingMode: Bool
    var isPointOverSelectableText: ((CGPoint) -> Bool)? = nil
    var onScroll: ((MacScrollEvent) -> Void)? = nil
    var onMagnify: ((MacMagnifyEvent) -> Void)? = nil
    var onClick: ((CGPoint, Int) -> Void)? = nil
    var onDragSelection: ((PageLongPressPhase, CGPoint) -> Void)? = nil

    func makeNSView(context: Context) -> MacReaderInputNSView {
        let view = MacReaderInputNSView(frame: .zero)
        sync(view)
        return view
    }

    func updateNSView(_ nsView: MacReaderInputNSView, context: Context) {
        sync(nsView)
    }

    private func sync(_ view: MacReaderInputNSView) {
        view.isInputEnabled = isEnabled
        view.isHandwritingMode = isHandwritingMode
        view.isPointOverSelectableText = isPointOverSelectableText
        view.onScroll = onScroll
        view.onMagnify = onMagnify
        view.onClick = onClick
        view.onDragSelection = onDragSelection
        if !isEnabled || isHandwritingMode {
            view.resetActivePointerState()
        }
    }
}

final class MacReaderInputNSView: NSView {
    var isInputEnabled: Bool = true
    var isHandwritingMode: Bool = false
    var isPointOverSelectableText: ((CGPoint) -> Bool)?
    var onScroll: ((MacScrollEvent) -> Void)?
    var onMagnify: ((MacMagnifyEvent) -> Void)?
    var onClick: ((CGPoint, Int) -> Void)?
    var onDragSelection: ((PageLongPressPhase, CGPoint) -> Void)?

    private var isMouseDown = false
    private var mouseDownLocation: CGPoint = .zero
    private var mouseDownClickCount: Int = 1
    private var didStartDragSelection = false
    private var trackingAreaRef: NSTrackingArea?
    private var isShowingIBeam = false

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    func resetActivePointerState() {
        if didStartDragSelection {
            didStartDragSelection = false
            onDragSelection?(.ended, mouseDownLocation)
        }
        isMouseDown = false
        if isShowingIBeam {
            isShowingIBeam = false
            NSCursor.arrow.set()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard isInputEnabled, let onScroll else {
            super.scrollWheel(with: event)
            return
        }
        let multiplier: CGFloat = event.hasPreciseScrollingDeltas ? 1.0 : 18.0
        let location = convert(event.locationInWindow, from: nil)
        onScroll(
            MacScrollEvent(
                deltaX: event.scrollingDeltaX * multiplier,
                deltaY: event.scrollingDeltaY * multiplier,
                location: location,
                hasPreciseDeltas: event.hasPreciseScrollingDeltas,
                phase: event.phase,
                momentumPhase: event.momentumPhase,
                modifierFlags: event.modifierFlags
            )
        )
    }

    override func magnify(with event: NSEvent) {
        guard isInputEnabled, let onMagnify else {
            super.magnify(with: event)
            return
        }
        let location = convert(event.locationInWindow, from: nil)
        onMagnify(
            MacMagnifyEvent(
                magnification: event.magnification,
                location: location,
                phase: event.phase
            )
        )
    }

    override func mouseDown(with event: NSEvent) {
        guard isInputEnabled, !isHandwritingMode else {
            super.mouseDown(with: event)
            return
        }
        let location = convert(event.locationInWindow, from: nil)
        isMouseDown = true
        mouseDownLocation = location
        mouseDownClickCount = max(1, event.clickCount)
        didStartDragSelection = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard isInputEnabled, !isHandwritingMode, isMouseDown else {
            super.mouseDragged(with: event)
            return
        }
        let location = convert(event.locationInWindow, from: nil)
        if !didStartDragSelection {
            let distance = hypot(location.x - mouseDownLocation.x, location.y - mouseDownLocation.y)
            guard distance >= 3.0 else { return }
            didStartDragSelection = true
            onDragSelection?(.began, mouseDownLocation)
        }
        onDragSelection?(.changed, location)
    }

    override func mouseUp(with event: NSEvent) {
        guard isMouseDown else {
            super.mouseUp(with: event)
            return
        }
        let location = convert(event.locationInWindow, from: nil)
        let wasDragging = didStartDragSelection
        let clickCount = mouseDownClickCount
        isMouseDown = false
        didStartDragSelection = false

        guard isInputEnabled, !isHandwritingMode else { return }
        if wasDragging {
            onDragSelection?(.ended, location)
        } else {
            onClick?(location, clickCount)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard isInputEnabled, !isHandwritingMode, !isMouseDown else {
            setIBeam(false)
            return
        }
        // Only change cursor when this stage is the topmost hit view under the pointer
        // (so chrome buttons, selection handles, and floating bars keep their native cursor).
        if let contentView = window?.contentView {
            let hit = contentView.hitTest(event.locationInWindow)
            guard hit === self || (hit?.isDescendant(of: self) ?? false) else {
                setIBeam(false)
                return
            }
        }
        let location = convert(event.locationInWindow, from: nil)
        let overText = isPointOverSelectableText?(location) ?? false
        setIBeam(overText)
    }

    override func mouseExited(with event: NSEvent) {
        setIBeam(false)
    }

    private func setIBeam(_ active: Bool) {
        guard active != isShowingIBeam else { return }
        isShowingIBeam = active
        if active {
            NSCursor.iBeam.set()
        } else {
            NSCursor.arrow.set()
        }
    }
}
#endif
