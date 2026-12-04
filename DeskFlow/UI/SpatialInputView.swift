import AppKit
import MetalKit

final class SpatialInputView: MTKView {
    var onHover: ((CGPoint?) -> Void)?
    var onLeftDown: ((CGPoint) -> Void)?
    var onOrbit: ((Float, Float) -> Void)?
    var onPan: ((Float, Float) -> Void)?
    var onZoom: ((Float) -> Void)?
    var onCycle: ((Float) -> Void)?
    var onMoveSelection: ((Int) -> Void)?
    var onActivateSelection: (() -> Void)?
    var onEscape: (() -> Void)?
    private var trackingAreaRef: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self
        )
        addTrackingArea(trackingArea)
        trackingAreaRef = trackingArea
    }

    override func mouseMoved(with event: NSEvent) {
        onHover?(location(for: event))
    }

    override func mouseExited(with event: NSEvent) {
        onHover?(nil)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        onLeftDown?(location(for: event))
    }

    override func mouseDragged(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers.contains([.shift, .option]) {
            onPan?(Float(event.deltaX), Float(event.deltaY))
        } else if modifiers.contains(.option) {
            onOrbit?(Float(event.deltaX), Float(event.deltaY))
        } else {
            onHover?(location(for: event))
        }
    }

    override func rightMouseDragged(with event: NSEvent) {
        onOrbit?(Float(event.deltaX), Float(event.deltaY))
    }

    override func otherMouseDragged(with event: NSEvent) {
        onPan?(Float(event.deltaX), Float(event.deltaY))
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.option) {
            onZoom?(Float(event.scrollingDeltaY) * 0.15)
        } else {
            let horizontal = event.scrollingDeltaX
            let vertical = event.scrollingDeltaY
            onCycle?(Float(abs(horizontal) > abs(vertical) ? -horizontal : vertical))
        }
    }

    override func magnify(with event: NSEvent) {
        onZoom?(-Float(event.magnification) * 8)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53:
            onEscape?()
        case 123:
            onMoveSelection?(-1)
        case 124:
            onMoveSelection?(1)
        case 36, 76:
            onActivateSelection?()
        default:
            super.keyDown(with: event)
        }
    }

    private func location(for event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }
}
