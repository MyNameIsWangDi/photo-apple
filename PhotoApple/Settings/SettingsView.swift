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
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 18)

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
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineSpacing(3)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 22)

                sectionHeader("图库与编辑")
                VStack(spacing: 0) {
                    specRow("照片格式", "HEIF / ProRAW (DNG)")
                    specRow("视频", "HEVC · 支持 Apple Log 10-bit")
                    specRow("编辑方式", "页面内联工作台 · 15 项调整 + 曲线 + 分色 + 局部 + 背景 + LUT 面板")
                    specRow("LUT 与 LOG", "12 款电影 LUT · .cube 导入 / 导出 · 6 种 LOG 还原")
                    specRow("视频调色", "LOG 还原 · LUT · 曝光 / 对比 / 饱和 / 色温 / 高光 / 阴影 · 裁剪静音")
                    specRow("人像与美妆", "多人脸 · 磨皮 · 妆容 · 一键美颜")
                    specRow("裁剪与旋转", "9 种比例 · 拉直 · 镜像")
                    specRow("水印边框", "白边 / 杂志 / 拍立得 · 副标题")
                    specRow("文字与贴纸", "图层拖动 · 缩放 · 旋转 · 底色")
                    specRow("拼图", "5 模板 · 间距 / 圆角 / 背景色板")
                    specRow("相册管理", "时间线 · 多选 · 批量操作")
                    specRow("智能工具", "直方图 · 自动增强 · 参数复用")
                    specRow("处理位置", "全部在设备端完成", showsSeparator: false)
                }
                .background(EditorPalette.panel)

                Text("页面内操作优先使用内联面板与底部提示，减少弹窗打断。LUT 立方体解析、LOG 曲线与视频逐帧调色都在本机完成；照片、视频与编辑数据只保存在本机与系统相册，不会上传到任何服务器。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineSpacing(3)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 22)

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
            .font(.system(size: 12, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.white.opacity(0.48))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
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
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                    Spacer(minLength: 8)
                    Text(isOn.wrappedValue ? "开" : "关")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(isOn.wrappedValue ? EditorPalette.yellow : Color.white.opacity(0.5))
                    flatSwitch(isOn: isOn.wrappedValue)
                }
                .padding(.horizontal, 16)
                .frame(height: 52)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(isOn.wrappedValue ? "开启" : "关闭")
            .accessibilityAddTraits(isOn.wrappedValue ? [.isButton, .isSelected] : [.isButton])
            .accessibilityIdentifier("setting-toggle-\(title)")

            if showsSeparator {
                Rectangle()
                    .fill(EditorPalette.softHairline)
                    .frame(height: 0.5)
                    .padding(.leading, 16)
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
        .frame(width: 46, height: 26)
        .background(isOn ? EditorPalette.yellow : Color.white.opacity(0.12))
        .overlay {
            Rectangle().stroke(isOn ? EditorPalette.yellow : Color.white.opacity(0.3), lineWidth: 1)
        }
    }

    private func specRow(_ title: String, _ value: String, showsSeparator: Bool = true) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                Text(value)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.48))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)

            if showsSeparator {
                Rectangle()
                    .fill(EditorPalette.softHairline)
                    .frame(height: 0.5)
                    .padding(.leading, 16)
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