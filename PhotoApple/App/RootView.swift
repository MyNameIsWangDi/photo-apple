import SwiftUI

#if DEBUG
/// CI 截图模式：由工作流通过 PHOTOAPPLE_SCREENSHOT_MODE=1 开启。
/// 该模式下不启动 AVCaptureSession，避免模拟器弹出系统相机权限弹窗遮挡截图。
nonisolated enum DebugScreenshotMode {
    static var isActive: Bool {
        ProcessInfo.processInfo.environment["PHOTOAPPLE_SCREENSHOT_MODE"] == "1"
    }
}
#endif

nonisolated enum AppTab: Hashable {
    case camera
    case library
    case settings
}

struct RootView: View {
    @State private var selection: AppTab = .camera

    init() {
        #if DEBUG
        // CI 截图场景：通过环境变量指定启动时所在 Tab
        switch ProcessInfo.processInfo.environment["PHOTOAPPLE_INITIAL_TAB"] ?? "" {
        case "library":
            _selection = State(initialValue: .library)
        case "settings":
            _selection = State(initialValue: .settings)
        default:
            _selection = State(initialValue: .camera)
        }
        #endif
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab("相机", systemImage: "camera.aperture", value: AppTab.camera) {
                CameraView(isActive: selection == .camera, onOpenLibrary: { selection = .library })
            }

            Tab("图库", systemImage: "photo.on.rectangle.angled", value: AppTab.library) {
                LibraryView(isActive: selection == .library)
            }

            Tab("设置", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView()
            }
        }
        .tint(.yellow)
        .preferredColorScheme(.dark)
    }
}