import AppKit
import ApplicationServices
import CoreGraphics

@MainActor
final class EventPassthrough {
    static let syntheticEventTag: Int64 = 0x5350414349414C31
    weak var overlayWindow: NSWindow?
    private(set) var focusedNode: SpatialWindowNode?

    func mouseDown(_ hit: RayHit, clickCount: Int) {
        focusedNode = hit.node
        injectMouse(type: .leftMouseDown, hit: hit, clickCount: clickCount)
    }

    func mouseUp(_ hit: RayHit, clickCount: Int) {
        injectMouse(type: .leftMouseUp, hit: hit, clickCount: clickCount)
    }

    func scroll(_ event: NSEvent, hit: RayHit) {
        prepareTarget(for: hit.node)
        let precise = event.hasPreciseScrollingDeltas
        guard let scrollEvent = CGEvent(
            scrollWheelEvent2Source: CGEventSource(stateID: .hidSystemState),
            units: precise ? .pixel : .line,
            wheelCount: 1,
            wheel1: Int32(clamping: Int(event.scrollingDeltaY)),
            wheel2: 0,
            wheel3: 0
        ) else { return }
        scrollEvent.location = hit.quartzPoint
        scrollEvent.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        scrollEvent.post(tap: .cghidEventTap)
        restoreOverlay()
    }

    func key(_ event: NSEvent, down: Bool) {
        guard let node = focusedNode,
              let keyEvent = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState),
                                     virtualKey: CGKeyCode(event.keyCode), keyDown: down) else { return }
        keyEvent.flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue))
        if down, let characters = event.characters {
            let characters = Array(characters.utf16)
            keyEvent.keyboardSetUnicodeString(stringLength: characters.count, unicodeString: characters)
        }
        keyEvent.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        keyEvent.postToPid(node.processID)
    }

    func clearFocus() {
        focusedNode = nil
    }

    private func injectMouse(type: CGEventType, hit: RayHit, clickCount: Int) {
        prepareTarget(for: hit.node)
        guard let event = CGEvent(
            mouseEventSource: CGEventSource(stateID: .hidSystemState),
            mouseType: type,
            mouseCursorPosition: hit.quartzPoint,
            mouseButton: .left
        ) else { return }
        event.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
        event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        event.post(tap: .cghidEventTap)
        restoreOverlay()
    }

    private func prepareTarget(for node: SpatialWindowNode) {
        overlayWindow?.ignoresMouseEvents = true
        NSRunningApplication(processIdentifier: node.processID)?.activate()
        raiseWindow(for: node)
    }

    private func restoreOverlay() {
        DispatchQueue.main.async { [weak self] in
            self?.overlayWindow?.ignoresMouseEvents = false
            NSApp.activate(ignoringOtherApps: true)
            self?.overlayWindow?.makeKey()
        }
    }

    private func raiseWindow(for node: SpatialWindowNode) {
        let application = AXUIElementCreateApplication(node.processID)
        var windowsValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &windowsValue) == .success,
              let windows = windowsValue as? [AXUIElement] else { return }
        for window in windows {
            var positionValue: CFTypeRef?
            var sizeValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionValue) == .success,
                  AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeValue) == .success,
                  let positionValue, let sizeValue else { continue }
            var position = CGPoint.zero
            var size = CGSize.zero
            guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
                  AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { continue }
            let frame = CGRect(origin: position, size: size)
            guard abs(frame.minX - node.originalQuartzFrame.minX) < 3,
                  abs(frame.minY - node.originalQuartzFrame.minY) < 3,
                  abs(frame.width - node.originalQuartzFrame.width) < 3,
                  abs(frame.height - node.originalQuartzFrame.height) < 3 else { continue }
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            break
        }
    }
}
