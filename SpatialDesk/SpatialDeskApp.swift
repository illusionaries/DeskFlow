import SwiftUI

@main
struct SpatialDeskApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("SpatialDesk", systemImage: "square.stack.3d.up") {
            PermissionsView()
                .environmentObject(appDelegate)
        }
        .menuBarExtraStyle(.window)
    }
}
