import Foundation

/// 用户偏好设置键，SettingsView 与相机共用。
nonisolated enum SettingsKey {
    static let showGrid = "camera.showGrid"
    static let showLevel = "camera.showLevel"
    static let defaultProRAW = "camera.defaultProRAW"
    static let hapticsEnabled = "camera.hapticsEnabled"
    static let preferHEIF = "camera.preferHEIF"
}