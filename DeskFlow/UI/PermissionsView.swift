import SwiftUI

struct PermissionsView: View {
    @EnvironmentObject private var appDelegate: AppDelegate

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 44, height: 44)
                Text("DeskFlow")
                    .font(.title2.weight(.semibold))
            }
            Text("Arrange live windows in Cover Flow. Use the menu, a shortcut, or a raised-hand gesture to enter.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            permissionRow(
                title: "Screen Recording",
                detail: "Captures live window contents with ScreenCaptureKit.",
                granted: appDelegate.screenRecordingGranted,
                action: appDelegate.requestScreenRecording
            )
            permissionRow(
                title: "Cross-Space Navigation",
                detail: appDelegate.accessibilityGranted ? "Exact window focus is enabled." : "Accessibility is required to focus a specific window on another Space.",
                granted: appDelegate.accessibilityGranted,
                action: appDelegate.requestAccessibility
            )
            Divider()
            Toggle("Camera Hand Gestures", isOn: $appDelegate.gesturesEnabled)
                .toggleStyle(.switch)
            Text("Hold an open palm up to enter. Wave to move windows, and hold a fist to select the current window. Processing stays on this Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if appDelegate.gesturesEnabled {
                permissionRow(
                    title: "Camera",
                    detail: appDelegate.gestureStatus,
                    granted: appDelegate.cameraGranted,
                    action: appDelegate.requestCamera
                )
            }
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
                Text("\(appDelegate.hotKeyDisplay) · Esc to exit")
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
