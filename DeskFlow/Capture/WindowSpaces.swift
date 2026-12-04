import CoreGraphics
import Darwin
import Foundation

enum WindowSpaces {
    private typealias ConnectionID = Int32
    private typealias SpaceID = UInt64
    private typealias MainConnection = @convention(c) () -> ConnectionID
    private typealias CopyManagedDisplaySpaces = @convention(c) (ConnectionID) -> Unmanaged<CFArray>?
    private typealias CopyWindows = @convention(c) (
        ConnectionID, UInt32, CFArray, UInt32, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>
    ) -> Unmanaged<CFArray>?

    private static let mainConnection = loadSymbol("CGSMainConnectionID", as: MainConnection.self)
    private static let copyManagedDisplaySpaces = loadSymbol(
        "CGSCopyManagedDisplaySpaces", as: CopyManagedDisplaySpaces.self
    )
    private static let copyWindows = loadSymbol("SLSCopyWindowsWithOptionsAndTags", as: CopyWindows.self)
        ?? loadSymbol("CGSCopyWindowsWithOptionsAndTags", as: CopyWindows.self)

    private static let orderedWindows: UInt32 = 0x2
    private static let minimizedTag: UInt64 = 1 << 60
    private static let hiddenApplicationTag: UInt64 = 1 << 39

    // Window ordering is relative to each Space, so an off-screen desktop can still have ordered windows.
    // nil means the private query is unavailable. An empty list is a valid result.
    static func orderedWindowIDs() -> Set<CGWindowID>? {
        guard let mainConnection, let copyManagedDisplaySpaces, let copyWindows else { return nil }
        let connection = mainConnection()
        guard let displays = copyManagedDisplaySpaces(connection)?.takeRetainedValue() as? [[String: Any]] else {
            return nil
        }
        let spaceIDs = Set(displays.flatMap { display in
            (display["Spaces"] as? [[String: Any]] ?? []).compactMap { $0["id64"] as? SpaceID }
        })
        guard !spaceIDs.isEmpty else { return nil }

        var requiredTags: UInt64 = 0
        var excludedTags = minimizedTag | hiddenApplicationTag
        guard let windows = copyWindows(
            connection, 0, Array(spaceIDs) as CFArray, orderedWindows, &requiredTags, &excludedTags
        )?.takeRetainedValue() as? [CGWindowID] else { return nil }
        return Set(windows)
    }

    private static func loadSymbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let pointer = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }
}
