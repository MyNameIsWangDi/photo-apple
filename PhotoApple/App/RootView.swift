import SwiftUI

nonisolated enum AppTab: Hashable {
    case camera
    case library
    case settings
}

struct RootView: View {
    @State private var selection: AppTab = .camera

    var body: some View {
        TabView(selection: $selection) {
            Tab("相机", systemImage: "camera.aperture", value: AppTab.camera) {
                CameraView(onOpenLibrary: { selection = .library })
            }

            Tab("图库", systemImage: "photo.on.rectangle.angled", value: AppTab.library) {
                LibraryView()
            }

            Tab("设置", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView()
            }
        }
        .tint(.yellow)
        .preferredColorScheme(.dark)
    }
}