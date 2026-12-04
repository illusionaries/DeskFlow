import CoreGraphics
import Darwin
import Foundation

private typealias CGSConnectionID = Int32
private typealias CGSSpaceID = UInt64

@_silgen_name("CGSMainConnectionID")
private func CGSMainConnectionID() -> CGSConnectionID

@_silgen_name("CGSCopySpacesForWindows")
private func CGSCopySpacesForWindows(
    _ connection: CGSConnectionID,
    _ mask: Int,
    _ windowIDs: CFArray
) -> Unmanaged<CFArray>?

@_silgen_name("CGSCopyManagedDisplaySpaces")
private func CGSCopyManagedDisplaySpaces(_ connection: CGSConnectionID) -> Unmanaged<CFArray>?

private typealias SLSQueryWindows = @convention(c) (CGSConnectionID, CFArray, Int32) -> Unmanaged<CFTypeRef>?
private typealias SLSQueryResultCopyWindows = @convention(c) (CFTypeRef) -> Unmanaged<CFTypeRef>?
private typealias SLSIteratorAdvance = @convention(c) (CFTypeRef) -> Bool
private typealias SLSIteratorGetWindowID = @convention(c) (CFTypeRef) -> CGWindowID
private typealias SLSIteratorGetTags = @convention(c) (CFTypeRef) -> UInt64

private func loadSymbol<T>(_ name: String, _ type: T.Type) -> T? {
    guard let pointer = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
    return unsafeBitCast(pointer, to: type)
}

enum WindowSpaces {
    private static let queryWindows = loadSymbol("SLSWindowQueryWindows", SLSQueryWindows.self)
    private static let queryResultCopyWindows = loadSymbol("SLSWindowQueryResultCopyWindows", SLSQueryResultCopyWindows.self)
    private static let iteratorAdvance = loadSymbol("SLSWindowIteratorAdvance", SLSIteratorAdvance.self)
    private static let iteratorGetWindowID = loadSymbol("SLSWindowIteratorGetWindowID", SLSIteratorGetWindowID.self)
    private static let iteratorGetTags = loadSymbol("SLSWindowIteratorGetTags", SLSIteratorGetTags.self)

    static func tags(for windowIDs: [CGWindowID]) -> [CGWindowID: UInt64] {
        guard !windowIDs.isEmpty,
              let queryWindows,
              let queryResultCopyWindows,
              let iteratorAdvance,
              let iteratorGetWindowID,
              let iteratorGetTags,
              let query = queryWindows(CGSMainConnectionID(), windowIDs as CFArray, 0)?.takeRetainedValue(),
              let iterator = queryResultCopyWindows(query)?.takeRetainedValue() else { return [:] }
        var result: [CGWindowID: UInt64] = [:]
        while iteratorAdvance(iterator) {
            result[iteratorGetWindowID(iterator)] = iteratorGetTags(iterator)
        }
        return result
    }

    static func identifiers(for windowID: CGWindowID) -> [UInt64] {
        guard let spaces = CGSCopySpacesForWindows(CGSMainConnectionID(), 7, [windowID] as CFArray) else {
            return []
        }
        return spaces.takeRetainedValue() as? [CGSSpaceID] ?? []
    }

    static func visibleIdentifiers() -> Set<UInt64> {
        guard let displays = CGSCopyManagedDisplaySpaces(CGSMainConnectionID())?.takeRetainedValue() as? [[String: Any]] else {
            return []
        }
        return Set(displays.compactMap { display in
            (display["Current Space"] as? [String: Any])?["id64"] as? CGSSpaceID
        })
    }

    static func contains(_ windowID: CGWindowID) -> Bool {
        !identifiers(for: windowID).isEmpty
    }
}
