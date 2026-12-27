import SwiftUI

struct SettingsView: View {
    @AppStorage(SettingsKey.showGrid) private var showGrid = false
    @AppStorage(SettingsKey.showLevel) private var showLevel = false
    @AppStorage(SettingsKey.defaultProRAW) private var defaultProRAW = false
    @AppStorage(SettingsKey.defaultLogVideo) private var defaultLogVideo = false
    @AppStorage(SettingsKey.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(SettingsKey.preferHEIF) private var preferHEIF = true

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("三分构图网格", isOn: $showGrid)
                    Toggle("水平仪", isOn: $showLevel)
                    Toggle("默认开启 ProRAW", isOn: $defaultProRAW)
                    Toggle("视频默认开启 Apple Log", isOn: $defaultLogVideo)
                    Toggle("优先 HEIF 格式", isOn: $preferHEIF)
                    Toggle("触感反馈", isOn: $hapticsEnabled)
                } header: {
                    Text("相机")
                } footer: {
                    Text("ProRAW 仅在支持的后置镜头上可用，拍摄结果以 DNG 格式保存。Apple Log 需 iPhone 15 Pro 及以上机型，开启后在视频模式下以 HEVC 10-bit 录制，保留高光与阴影宽容度，可回到图库用内置 LOG 还原（Apple Log / S-Log3 / V-Log / C-Log3 / D-Log / F-Log2）调色。HEIF 在同等画质下体积更小；关闭后照片以 JPEG 保存。")
                }

                Section("图库与编辑") {
                    LabeledContent("照片格式", value: "HEIF / ProRAW (DNG)")
                    LabeledContent("视频", value: "HEVC · 支持 Apple Log 10-bit")
                    LabeledContent("编辑方式", value: "页面内联工作台 · 15 项调整 + LUT 面板")
                    LabeledContent("LUT 与 LOG", value: "12 款电影 LUT · .cube 导入 / 导出 · 6 种 LOG 还原")
                    LabeledContent("视频调色", value: "LOG 还原 · LUT · 曝光 / 对比 / 饱和 / 色温 / 高光 / 阴影 · 裁剪静音")
                    LabeledContent("人像与美妆", value: "多人脸 · 磨皮 · 妆容 · 一键美颜")
                    LabeledContent("裁剪与旋转", value: "9 种比例 · 拉直 · 镜像")
                    LabeledContent("水印边框", value: "白边 / 杂志 / 拍立得 · 副标题")
                    LabeledContent("文字与贴纸", value: "图层拖动 · 缩放 · 旋转 · 底色")
                    LabeledContent("拼图", value: "5 模板 · 间距 / 圆角 / 背景色板")
                    LabeledContent("相册管理", value: "时间线 · 多选 · 批量操作")
                    LabeledContent("智能工具", value: "直方图 · 自动增强 · 参数复用")
                    LabeledContent("处理位置", value: "全部在设备端完成")
                    Text("页面内操作优先使用内联面板与底部提示，减少弹窗打断。LUT 立方体解析、LOG 曲线与视频逐帧调色都在本机完成；照片、视频与编辑数据只保存在本机与系统相册，不会上传到任何服务器。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("关于") {
                    LabeledContent("应用", value: "PhotoApple")
                    LabeledContent("版本", value: Self.appVersion)
                    LabeledContent("构建号", value: Self.buildNumber)
                    LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "-")
                }
            }
            .tint(.yellow)
            .navigationTitle("设置")
        }
    }

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
    }

    private static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
    }
}