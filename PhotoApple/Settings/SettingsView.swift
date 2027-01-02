import SwiftUI

/// 设置页：与修图工作台一致的黑底、直角分组、细线分隔与亮黄开关，不使用圆角卡片与弹窗。
struct SettingsView: View {
    @AppStorage(SettingsKey.showGrid) private var showGrid = false
    @AppStorage(SettingsKey.showLevel) private var showLevel = false
    @AppStorage(SettingsKey.defaultProRAW) private var defaultProRAW = false
    @AppStorage(SettingsKey.defaultLogVideo) private var defaultLogVideo = false
    @AppStorage(SettingsKey.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(SettingsKey.preferHEIF) private var preferHEIF = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("设置")
                    .appFont(size: 32, weight: .bold, relativeTo: .largeTitle)
                    .foregroundStyle(AppDesign.Palette.textPrimary)
                    .padding(.horizontal, AppDesign.Spacing.lg)
                    .padding(.top, AppDesign.Spacing.sm)
                    .padding(.bottom, AppDesign.Spacing.xl)

                sectionHeader("相机")
                VStack(spacing: 0) {
                    toggleRow("三分构图网格", isOn: $showGrid)
                    toggleRow("水平仪", isOn: $showLevel)
                    toggleRow("默认开启 ProRAW", isOn: $defaultProRAW)
                    toggleRow("视频默认开启 Apple Log", isOn: $defaultLogVideo)
                    toggleRow("优先 HEIF 格式", isOn: $preferHEIF)
                    toggleRow("触感反馈", isOn: $hapticsEnabled, showsSeparator: false)
                }
                .background(EditorPalette.panel)

                Text("ProRAW 仅在支持的后置镜头上可用，拍摄结果以 DNG 格式保存。Apple Log 需 iPhone 15 Pro 及以上机型，开启后在视频模式下以 HEVC 10-bit 录制，保留高光与阴影宽容度，可回到图库用内置 LOG 还原（Apple Log / S-Log3 / V-Log / C-Log3 / D-Log / F-Log2）调色。HEIF 在同等画质下体积更小；关闭后照片以 JPEG 保存。")
                    .appFont(size: 12.5, relativeTo: .footnote)
                    .foregroundStyle(AppDesign.Palette.textPrimary.opacity(0.62))
                    .lineSpacing(4)
                    .padding(.horizontal, AppDesign.Spacing.lg)
                    .padding(.top, AppDesign.Spacing.md)
                    .padding(.bottom, AppDesign.Spacing.xxl)

                sectionHeader("图库与编辑")
                VStack(spacing: 0) {
                    specRow("照片格式", "HEIF / ProRAW (DNG)")
                    specRow("视频", "HEVC · 支持 Apple Log 10-bit")
                    specRow("编辑方式", "页面内联工作台 · 16 项调整 + RGB 直方图 + 曲线 + 分色 + 局部 + 背景 + LUT")
                    specRow("界面规范", "黑底直角平面 · 44pt 触控 · 动态字体 · 无弹窗")
                    specRow("LUT 与 LOG", "12 款电影 LUT · .cube 导入 / 导出 · 6 种 LOG 还原")
                    specRow("视频调色", "LOG 还原 · LUT · 8 项调色 · 裁剪变速 / 静音")
                    specRow("人像与美妆", "多人脸 · 磨皮 · 妆容 · 一键美颜")
                    specRow("裁剪与旋转", "9 种比例 · 拉直 · 镜像")
                    specRow("水印边框", "白边 / 杂志 / 拍立得 · 副标题")
                    specRow("文字与贴纸", "图层拖动 · 缩放 · 旋转 · 底色")
                    specRow("拼图", "5 模板 · 后台渲染 · 间距 / 圆角 / 背景")
                    specRow("相册管理", "时间线 · 多选 · 批量操作")
                    specRow("智能工具", "直方图 · 自动增强 · 参数复用")
                    specRow("处理位置", "全部在设备端完成", showsSeparator: false)
                }
                .background(EditorPalette.panel)

                Text("页面内操作优先使用内联面板与底部提示，减少弹窗打断。LUT 立方体解析、LOG 曲线与视频逐帧调色都在本机完成；照片、视频与编辑数据只保存在本机与系统相册，不会上传到任何服务器。")
                    .appFont(size: 12.5, relativeTo: .footnote)
                    .foregroundStyle(AppDesign.Palette.textPrimary.opacity(0.62))
                    .lineSpacing(4)
                    .padding(.horizontal, AppDesign.Spacing.lg)
                    .padding(.top, AppDesign.Spacing.md)
                    .padding(.bottom, AppDesign.Spacing.xxl)

                sectionHeader("关于")
                VStack(spacing: 0) {
                    specRow("应用", "PhotoApple")
                    specRow("版本", Self.appVersion)
                    specRow("构建号", Self.buildNumber)
                    specRow("Bundle ID", Bundle.main.bundleIdentifier ?? "-", showsSeparator: false)
                }
                .background(EditorPalette.panel)
                .padding(.bottom, 28)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .appFont(size: 12.5, weight: .semibold, relativeTo: .footnote)
            .tracking(0.6)
            .foregroundStyle(AppDesign.Palette.textSecondary)
            .padding(.horizontal, AppDesign.Spacing.lg)
            .padding(.bottom, AppDesign.Spacing.sm)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>, showsSeparator: Bool = true) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    isOn.wrappedValue.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Text(title)
                        .appFont(size: 15, weight: .medium, relativeTo: .body)
                        .foregroundStyle(AppDesign.Palette.textPrimary.opacity(0.94))
                    Spacer(minLength: 8)
                    Text(isOn.wrappedValue ? "开" : "关")
                        .appFont(size: 11, weight: .bold, relativeTo: .caption2)
                        .foregroundStyle(isOn.wrappedValue ? AppDesign.Palette.accent : AppDesign.Palette.textTertiary)
                    flatSwitch(isOn: isOn.wrappedValue)
                }
                .padding(.horizontal, AppDesign.Spacing.lg)
                .frame(height: AppDesign.Layout.rowHeight)
                .contentShape(.rect)
            }
            .buttonStyle(FlatPressButtonStyle(pressedOpacity: 0.78))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(isOn.wrappedValue ? "开启" : "关闭")
            .accessibilityAddTraits(isOn.wrappedValue ? [.isButton, .isSelected] : [.isButton])
            .accessibilityIdentifier("setting-toggle-\(title)")

            if showsSeparator {
                Rectangle()
                    .fill(EditorPalette.softHairline)
                    .frame(height: 0.5)
                    .padding(.leading, AppDesign.Spacing.lg)
            }
        }
    }

    /// 与全局平面直角设计一致的开关：直角轨道 + 方形滑块，不使用系统圆角胶囊。
    private func flatSwitch(isOn: Bool) -> some View {
        HStack(spacing: 0) {
            if isOn { Spacer(minLength: 0) }
            Rectangle()
                .fill(isOn ? Color.black : Color.white.opacity(0.82))
                .frame(width: 16, height: 16)
                .padding(4)
            if !isOn { Spacer(minLength: 0) }
        }
        .frame(width: 48, height: 28)
        .background(isOn ? AppDesign.Palette.accent : AppDesign.Palette.textPrimary.opacity(0.12))
        .overlay {
            Rectangle().stroke(isOn ? AppDesign.Palette.accent : AppDesign.Palette.hairlineStrong, lineWidth: 1)
        }
    }

    private func specRow(_ title: String, _ value: String, showsSeparator: Bool = true) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .appFont(size: 15, weight: .medium, relativeTo: .body)
                    .foregroundStyle(AppDesign.Palette.textPrimary.opacity(0.94))
                Text(value)
                    .appFont(size: 12.5, relativeTo: .footnote)
                    .foregroundStyle(AppDesign.Palette.textPrimary.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, AppDesign.Spacing.lg)
            .padding(.vertical, AppDesign.Spacing.md)

            if showsSeparator {
                Rectangle()
                    .fill(EditorPalette.softHairline)
                    .frame(height: 0.5)
                    .padding(.leading, AppDesign.Spacing.lg)
            }
        }
    }

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
    }

    private static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
    }
}