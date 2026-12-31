import CoreImage
import Foundation
import simd

/// 导入的 .cube LUT 元数据。
nonisolated struct ImportedLUT: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var name: String
    var fileName: String
    var dimension: Int
    var createdAt: Date

    var listID: String { id.uuidString }
}

/// LUT 面板展示条目（内置 + 导入）。
nonisolated struct LUTItem: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let isBuiltIn: Bool
    let importedID: UUID?

    static let builtInItems: [LUTItem] = BuiltInLUT.allCases.map { lut in
        LUTItem(id: lut.id, title: lut.title, subtitle: lut.subtitle, isBuiltIn: true, importedID: nil)
    }

    static func imported(_ item: ImportedLUT) -> LUTItem {
        LUTItem(
            id: item.id.uuidString,
            title: item.name,
            subtitle: "导入 · \(item.dimension)³ .cube",
            isBuiltIn: false,
            importedID: item.id
        )
    }
}

/// Core Image 可直接消费的立方体负载。
nonisolated struct CubePayload: Sendable {
    let data: Data
    let dimension: Int
}

/// 线程安全的 LUT 仓库：内置 LUT 生成、`.cube` 导入/删除、混合强度缓存与 LOG 还原立方体缓存。
nonisolated final class LUTStore: @unchecked Sendable {
    static let shared = LUTStore()

    private let lock = NSLock()
    private var cubeCache: [String: LUTCube] = [:]
    private var payloadCache: [String: CubePayload] = [:]
    private var payloadOrder: [String] = []
    private let maxPayloadEntries = 72

    private init() {}

    // MARK: - Paths

    private var lutsDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("PhotoApple", isDirectory: true)
            .appendingPathComponent("LUTs", isDirectory: true)
    }

    private var indexURL: URL {
        lutsDirectory.appendingPathComponent("index.json")
    }

    @discardableResult
    private func ensureDirectory() throws -> URL {
        let dir = lutsDirectory
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    // MARK: - Imported LUT persistence

    func importedLUTs() -> [ImportedLUT] {
        guard let data = try? Data(contentsOf: indexURL),
              let items = try? JSONDecoder().decode([ImportedLUT].self, from: data) else {
            return []
        }
        return items.sorted { $0.createdAt > $1.createdAt }
    }

    func importCube(from url: URL) throws -> ImportedLUT {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw LUTCubeError.unreadable
        }
        let fallbackName = url.deletingPathExtension().lastPathComponent
        let cube = try LUTCubeParser.parse(data: data, fallbackName: fallbackName)

        let dir = try ensureDirectory()
        let id = UUID()
        let fileName = "\(id.uuidString).cube"
        try data.write(to: dir.appendingPathComponent(fileName), options: .atomic)

        let displayName = fallbackName.isEmpty ? cube.name : fallbackName
        let item = ImportedLUT(
            id: id,
            name: displayName,
            fileName: fileName,
            dimension: cube.dimension,
            createdAt: Date()
        )
        var items = importedLUTs()
        items.insert(item, at: 0)
        try saveIndex(items)

        lock.lock()
        cubeCache[id.uuidString] = cube
        lock.unlock()
        return item
    }

    func deleteImported(_ id: UUID) {
        var items = importedLUTs()
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let removed = items.remove(at: index)
        try? saveIndex(items)
        let fileURL = lutsDirectory.appendingPathComponent(removed.fileName)
        try? FileManager.default.removeItem(at: fileURL)

        lock.lock()
        cubeCache.removeValue(forKey: id.uuidString)
        let prefix = "lut.\(id.uuidString)."
        for key in payloadCache.keys where key.hasPrefix(prefix) {
            payloadCache.removeValue(forKey: key)
        }
        payloadOrder.removeAll { $0.hasPrefix(prefix) }
        lock.unlock()
    }

    private func saveIndex(_ items: [ImportedLUT]) throws {
        let dir = try ensureDirectory()
        let data = try JSONEncoder().encode(items)
        try data.write(to: dir.appendingPathComponent("index.json"), options: .atomic)
    }

    // MARK: - Cube lookup

    func cube(forID id: String) -> LUTCube? {
        lock.lock()
        if let cached = cubeCache[id] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let loaded: LUTCube?
        if id.hasPrefix("builtin.") {
            let raw = String(id.dropFirst("builtin.".count))
            loaded = BuiltInLUT(rawValue: raw)?.makeCube()
        } else if let uuid = UUID(uuidString: id),
                  let item = importedLUTs().first(where: { $0.id == uuid }) {
            loaded = try? LUTCubeParser.parse(url: lutsDirectory.appendingPathComponent(item.fileName))
        } else {
            loaded = nil
        }

        if let loaded {
            lock.lock()
            cubeCache[id] = loaded
            lock.unlock()
        }
        return loaded
    }

    // MARK: - Core Image payloads

    /// 创意 LUT（含强度混合）的 Core Image 负载。
    func lutPayload(id: String, intensity: Double) -> CubePayload? {
        let clamped = min(max(intensity, 0), 1)
        let step = Int((clamped * 100).rounded())
        let key = "lut.\(id).\(step)"
        if let cached = cachedPayload(key) { return cached }
        guard let cube = cube(forID: id) else { return nil }
        let mixed = cube.mixedWithIdentity(amount: Double(step) / 100.0)
        let payload = CubePayload(data: mixed.coreImageData(), dimension: mixed.dimension)
        storePayload(payload, key: key)
        return payload
    }

    /// 照片曲线（RGB 主曲线 + 分通道曲线）的动态立方体负载。
    func curvePayload(settings: ToneCurveSettings) -> CubePayload? {
        guard !settings.isIdentity else { return nil }
        let key = "curve.\(settings.cacheKey)"
        if let cached = cachedPayload(key) { return cached }
        let payload = ToneCurveCubeBuilder.makePayload(settings: settings)
        storePayload(payload, key: key)
        return payload
    }

    /// 照片分色（八条色相带的色相 / 饱和度 / 明度）的动态立方体负载。
    func hslPayload(settings: HSLSettings) -> CubePayload? {
        guard !settings.isIdentity else { return nil }
        let key = "hsl.\(settings.cacheKey)"
        if let cached = cachedPayload(key) { return cached }
        let payload = HSLCubeBuilder.makePayload(settings: settings)
        storePayload(payload, key: key)
        return payload
    }

    /// LOG 还原（曲线解码 + 曝光/白平衡 + 色域矩阵 + Rec.709 编码 + 还原强度）的动态立方体负载。
    func logPayload(
        profile: LogProfile,
        exposure: Double,
        temperature: Double,
        tint: Double,
        strength: Double
    ) -> CubePayload {
        let ev = (min(max(exposure, -3), 3) * 20).rounded() / 20
        let temp = (min(max(temperature, 4000), 10000) / 50).rounded() * 50
        let tintValue = (min(max(tint, -1), 1) * 20).rounded() / 20
        let strengthValue = (min(max(strength, 0), 1) * 50).rounded() / 50
        let key = "log.\(profile.rawValue).\(ev).\(Int(temp)).\(tintValue).\(strengthValue)"
        if let cached = cachedPayload(key) { return cached }
        let payload = LogCubeBuilder.makePayload(
            profile: profile,
            exposure: ev,
            temperature: temp,
            tint: tintValue,
            strength: strengthValue
        )
        storePayload(payload, key: key)
        return payload
    }

    private func cachedPayload(_ key: String) -> CubePayload? {
        lock.lock()
        defer { lock.unlock() }
        return payloadCache[key]
    }

    private func storePayload(_ payload: CubePayload, key: String) {
        lock.lock()
        payloadCache[key] = payload
        payloadOrder.removeAll { $0 == key }
        payloadOrder.append(key)
        if payloadOrder.count > maxPayloadEntries {
            let removeCount = payloadOrder.count - maxPayloadEntries / 2
            for oldKey in payloadOrder.prefix(removeCount) {
                payloadCache.removeValue(forKey: oldKey)
            }
            payloadOrder.removeFirst(removeCount)
        }
        lock.unlock()
    }
}

/// 由数学公式实时生成 LOG → Rec.709 的 33 点 3D LUT。
nonisolated enum LogCubeBuilder {
    static let dimension = 33

    static func makePayload(
        profile: LogProfile,
        exposure: Double,
        temperature: Double,
        tint: Double,
        strength: Double
    ) -> CubePayload {
        CubePayload(
            data: makeCube(
                profile: profile,
                exposure: exposure,
                temperature: temperature,
                tint: tint,
                strength: strength
            ).coreImageData(),
            dimension: dimension
        )
    }

    static func makeCube(
        profile: LogProfile,
        exposure: Double,
        temperature: Double,
        tint: Double,
        strength: Double = 1
    ) -> LUTCube {
        let n = dimension
        let t = min(max(strength, 0), 1)
        let gain = pow(2.0, min(max(exposure, -3), 3))
        let warm = min(max((temperature - 6500) / 3500, -1), 1)
        let tintValue = min(max(tint, -1), 1)
        let rGain = (1 + 0.20 * warm) * (1 + 0.04 * tintValue)
        let gGain = max(1 - 0.12 * tintValue, 0.2)
        let bGain = 1 - 0.18 * warm

        var values = [Float](repeating: 0, count: n * n * n * 4)
        let denominator = Double(n - 1)
        var offset = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let sigR = Double(r) / denominator
                    let sigG = Double(g) / denominator
                    let sigB = Double(b) / denominator
                    let signal = SIMD3<Double>(sigR, sigG, sigB)
                    let linear = SIMD3<Double>(
                        LogCurve.decode(sigR, profile: profile) * gain * rGain,
                        LogCurve.decode(sigG, profile: profile) * gain * gGain,
                        LogCurve.decode(sigB, profile: profile) * gain * bGain
                    )
                    let converted = LogTransform.convert(linear: linear, profile: profile)
                    let output = signal * (1 - t) + converted * t
                    values[offset] = Float(min(max(output.x, 0), 1))
                    values[offset + 1] = Float(min(max(output.y, 0), 1))
                    values[offset + 2] = Float(min(max(output.z, 0), 1))
                    values[offset + 3] = 1
                    offset += 4
                }
            }
        }
        return LUTCube(name: profile.title, dimension: n, rgba: values)
    }
}

/// 把 CubePayload 应用到 CIImage（CIColorCubeWithColorSpace，按 sRGB 编码值插值）。
nonisolated enum CubeRenderer {
    static var sRGBColorSpace: CGColorSpace {
        CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    }

    static func apply(_ payload: CubePayload, to image: CIImage) -> CIImage {
        let parameters: [String: Any] = [
            kCIInputImageKey: image,
            "inputCubeData": payload.data,
            "inputCubeDimension": payload.dimension,
            "inputColorSpace": sRGBColorSpace
        ]
        guard let filter = CIFilter(name: "CIColorCubeWithColorSpace", parameters: parameters),
              let output = filter.outputImage else {
            return image
        }
        return output.cropped(to: image.extent)
    }
}