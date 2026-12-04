import AppKit
import ApplicationServices
import CoreGraphics

enum WindowActivator {
    static func activate(_ node: SpatialWindowNode) {
        guard AXIsProcessTrusted(),
              let application = NSRunningApplication(processIdentifier: node.processID) else { return }
        guard let axWindow = bestMatch(for: node) else {
            application.activate()
            return
        }
        AXUIElementSetAttributeValue(axWindow, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(axWindow, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        application.activate()
        AXUIElementPerformAction(axWindow, kAXRaiseAction as CFString)
    }

    static func windowExists(title: String, processID: pid_t, frame: CGRect) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let node = SpatialWindowNode(descriptor: WindowDescriptor(
            id: 0,
            title: title,
            processID: processID,
            frame: frame
        ))
        return bestMatch(for: node, requireScore: true) != nil
    }

    private static func bestMatch(for node: SpatialWindowNode, requireScore: Bool = false) -> AXUIElement? {
        let application = AXUIElementCreateApplication(node.processID)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement], !windows.isEmpty else { return nil }
        if windows.count == 1, !requireScore {
            return windows[0]
        }
        return windows.max { lhs, rhs in
            score(lhs, for: node) < score(rhs, for: node)
        }.flatMap { score($0, for: node) > 0 ? $0 : nil }
    }

    private static func score(_ window: AXUIElement, for node: SpatialWindowNode) -> Int {
        var result = 0
        if stringAttribute(kAXTitleAttribute, of: window) == node.title {
            result += 4
        }
        if sizeAttribute(of: window).map({ approximatelyEqual($0, node.originalQuartzFrame.size) }) == true {
            result += 2
        }
        if pointAttribute(of: window).map({ approximatelyEqual($0, node.originalQuartzFrame.origin) }) == true {
            result += 1
        }
        return result
    }

    private static func stringAttribute(_ name: String, of window: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, name as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func sizeAttribute(of window: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &value) == .success,
              let axValue = value, CFGetTypeID(axValue) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(axValue as! AXValue, .cgSize, &size) else { return nil }
        return size
    }

    private static func pointAttribute(of window: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &value) == .success,
              let axValue = value, CFGetTypeID(axValue) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(axValue as! AXValue, .cgPoint, &point) else { return nil }
        return point
    }

    private static func approximatelyEqual(_ lhs: CGSize, _ rhs: CGSize) -> Bool {
        abs(lhs.width - rhs.width) < 3 && abs(lhs.height - rhs.height) < 3
    }

    private static func approximatelyEqual(_ lhs: CGPoint, _ rhs: CGPoint) -> Bool {
        abs(lhs.x - rhs.x) < 3 && abs(lhs.y - rhs.y) < 3
    }
}
