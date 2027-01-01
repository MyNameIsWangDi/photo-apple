#if DEBUG
import Foundation

/// CI 截图同步：截图场景下由视图在完成数据加载与面板切换后写入标记文件，
/// 工作流里的 shoot() 轮询该标记后再截图，避免固定等待时间在慢速模拟器上拍到加载中或未切换完成的画面。
nonisolated enum DebugScreenshotMarker {
    static var expectedName: String? {
        guard let name = ProcessInfo.processInfo.environment["PHOTOAPPLE_SHOT_MARKER"],
              !name.isEmpty else { return nil }
        return name
    }

    static func markReady() {
        guard let name = expectedName,
              let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("shot-ready-\(name).txt")
        try? Data("ready".utf8).write(to: url, options: .atomic)
    }
}
#endif
