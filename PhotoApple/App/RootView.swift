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

/// 根容器：黑底 + 直角平面底栏，与修图工作台使用同一套视觉语言。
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
        ZStack {
            AppDesign.Palette.background.ignoresSafeArea()

            CameraView(isActive: selection == .camera, onOpenLibrary: { selection = .library })
                .opacity(selection == .camera ? 1 : 0)
                .allowsHitTesting(selection == .camera)
                .accessibilityHidden(selection != .camera)
                .zIndex(selection == .camera ? 1 : 0)

            LibraryView(isActive: selection == .library)
                .opacity(selection == .library ? 1 : 0)
                .allowsHitTesting(selection == .library)
                .accessibilityHidden(selection != .library)
                .zIndex(selection == .library ? 1 : 0)

            SettingsView()
                .opacity(selection == .settings ? 1 : 0)
                .allowsHitTesting(selection == .settings)
                .accessibilityHidden(selection != .settings)
                .zIndex(selection == .settings ? 1 : 0)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            AppDockBar(selection: $selection)
        }
        .background(AppDesign.Palette.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}

/// 全局平面底栏：56pt 高、顶部 0.5pt 分隔线、选中项黄色图标与顶部 2pt 指示条。
struct AppDockBar: View {
    @Binding var selection: AppTab

    private struct Item: Identifiable {
        let tab: AppTab
        let title: String
        let symbol: String
        var id: String { title }
    }

    private let items: [Item] = [
        Item(tab: .camera, title: "相机", symbol: "camera.aperture"),
        Item(tab: .library, title: "图库", symbol: "photo.on.rectangle.angled"),
        Item(tab: .settings, title: "设置", symbol: "gearshape"),
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                let isSelected = selection == item.tab
                Button {
                    guard selection != item.tab else { return }
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.16)) {
                        selection = item.tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
                            .frame(height: 24)
                        Text(item.title)
                            .appFont(size: 11, weight: isSelected ? .semibold : .medium, relativeTo: .caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(isSelected ? AppDesign.Palette.accent : AppDesign.Palette.textTertiary)
                    .frame(maxWidth: .infinity)
                    .frame(height: AppDesign.Layout.dockHeight)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(isSelected ? AppDesign.Palette.accent : Color.clear)
                            .frame(width: 28, height: AppDesign.Layout.indicatorHeight)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(FlatPressButtonStyle())
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("dock-\(item.title)")
            }
        }
        .frame(height: AppDesign.Layout.dockHeight)
        .background(AppDesign.Palette.dock.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(AppDesign.Palette.hairline)
                .frame(height: AppDesign.Layout.hairlineWidth)
        }
    }
}