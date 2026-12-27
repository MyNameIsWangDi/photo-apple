import Foundation

/// 用户偏好设置键，SettingsView 与相机共用。
nonisolated enum SettingsKey {
    static let showGrid = "camera.showGrid"
    static let showLevel = "camera.showLevel"
    static let defaultProRAW = "camera.defaultProRAW"
    /// 视频拍摄默认启用 Apple Log（HEVC 10-bit，需 Pro 机型）
    static let defaultLogVideo = "camera.defaultLogVideo"
    static let hapticsEnabled = "camera.hapticsEnabled"
    static let preferHEIF = "camera.preferHEIF"
}