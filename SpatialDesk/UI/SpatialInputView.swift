import AppKit
import MetalKit

final class SpatialInputView: MTKView {
    var onHover: ((CGPoint?) -> Void)?
    var onLeftDown: ((CGPoint, Int) -> Void)?
    var onLeftUp: ((CGPoint, Int) -> Void)?
    var onOrbit: ((Float, Float) -> Void)?
    var onPan: ((Float, Float) -> Void)?
    var onZoom: ((Float) -> Void)?
    var onScroll: ((CGPoint, NSEvent) -> Void)?
    var onKey: ((NSEvent, Bool) -> Void)?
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
        onLeftDown?(location(for: event), event.clickCount)
    }

    override func mouseUp(with event: NSEvent) {
        onLeftUp?(location(for: event), event.clickCount)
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
            onScroll?(location(for: event), event)
        }
    }

    override func magnify(with event: NSEvent) {
        onZoom?(-Float(event.magnification) * 8)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onEscape?()
        } else {
            onKey?(event, true)
        }
    }

    override func keyUp(with event: NSEvent) {
        onKey?(event, false)
    }

    private func location(for event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }
}
