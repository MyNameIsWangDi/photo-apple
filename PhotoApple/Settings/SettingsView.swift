import SwiftUI

struct SettingsView: View {
    @AppStorage(SettingsKey.showGrid) private var showGrid = false
    @AppStorage(SettingsKey.showLevel) private var showLevel = false
    @AppStorage(SettingsKey.defaultProRAW) private var defaultProRAW = false
    @AppStorage(SettingsKey.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(SettingsKey.preferHEIF) private var preferHEIF = true

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("三分构图网格", isOn: $showGrid)
                    Toggle("水平仪", isOn: $showLevel)
                    Toggle("默认开启 ProRAW", isOn: $defaultProRAW)
                    Toggle("优先 HEIF 格式", isOn: $preferHEIF)
                    Toggle("触感反馈", isOn: $hapticsEnabled)
                } header: {
                    Text("相机")
                } footer: {
                    Text("ProRAW 仅在支持的后置镜头上可用，拍摄结果以 DNG 格式保存。HEIF 在同等画质下体积更小；关闭后照片以 JPEG 保存。")
                }

                Section("图库与编辑") {
                    LabeledContent("照片格式", value: "HEIF / ProRAW (DNG)")
                    LabeledContent("视频", value: "HEVC · 立体声 · 防抖")
                    LabeledContent("编辑方式", value: "非破坏性调整栈（11 参数）")
                    LabeledContent("裁剪与旋转", value: "比例裁剪 · 旋转 · 镜像")
                    LabeledContent("胶片质感", value: "单色颗粒 · 暗角")
                    LabeledContent("相册管理", value: "时间线 · 多选 · 批量操作")
                    LabeledContent("智能工具", value: "直方图 · 自动增强")
                    LabeledContent("编辑复用", value: "拷贝 / 粘贴参数")
                    LabeledContent("照片信息", value: "EXIF · 视频参数")
                    LabeledContent("处理位置", value: "全部在设备端完成")
                    Text("照片、视频与编辑数据只保存在本机与系统相册，不会上传到任何服务器。")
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