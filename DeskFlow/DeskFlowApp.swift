import SwiftUI

@main
struct DeskFlowApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("DeskFlow", systemImage: "square.stack.3d.up") {
            PermissionsView()
                .environmentObject(appDelegate)
        }
        .menuBarExtraStyle(.window)
    }
}
