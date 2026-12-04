import SwiftUI

struct PermissionsView: View {
    @EnvironmentObject private var appDelegate: AppDelegate

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("SpatialDesk", systemImage: "square.stack.3d.up.fill")
                .font(.title2.weight(.semibold))
            Text("Arrange live windows in a navigable 3D workspace. Press Option–Space to enter or leave.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            permissionRow(
                title: "Screen Recording",
                detail: "Captures live window contents with ScreenCaptureKit.",
                granted: appDelegate.screenRecordingGranted,
                action: appDelegate.requestScreenRecording
            )
            permissionRow(
                title: "Accessibility",
                detail: "Maps clicks, scrolling, and keyboard input to windows.",
                granted: appDelegate.accessibilityGranted,
                action: appDelegate.requestAccessibility
            )

            Button(appDelegate.isSpatialActive ? "Leave Spatial Desktop" : "Enter Spatial Desktop") {
                appDelegate.toggleSpatialMode()
            }
            .buttonStyle(.borderedProminent)
            .disabled(!appDelegate.permissionsGranted)
            .frame(maxWidth: .infinity)

            Button("Check Permissions Again") {
                appDelegate.refreshPermissions()
            }
            .buttonStyle(.link)
            .font(.caption)

            Divider()
            HStack {
                Text("Option–Space · Esc to exit")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .font(.caption)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func permissionRow(title: String, detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? .green : .orange)
                .font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted {
                Button("Allow", action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }
}
