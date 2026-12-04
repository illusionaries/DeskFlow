import SwiftUI

struct SpatialHUDView: View {
    @EnvironmentObject private var appDelegate: AppDelegate

    var body: some View {
        HStack(spacing: 18) {
            Picker("Layout", selection: $appDelegate.layout) {
                ForEach(LayoutKind.allCases) { layout in
                    Text(layout.rawValue).tag(layout)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 265)

            Divider().frame(height: 22)
            Toggle("Reflections", isOn: $appDelegate.reflectionsEnabled)
            Toggle("Bloom", isOn: $appDelegate.bloomEnabled)
            Toggle("Passthrough", isOn: $appDelegate.interactionEnabled)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.white.opacity(0.14), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
    }
}
