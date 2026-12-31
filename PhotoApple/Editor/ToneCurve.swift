import Foundation
import simd

/// 曲线控制点：x 为输入亮度（0...1），y 为输出亮度（0...1）。
nonisolated struct CurvePoint: Codable, Equatable, Hashable, Sendable {
    var x: Double
    var y: Double

    static let identityPoints: [CurvePoint] = [
        CurvePoint(x: 0, y: 0),
        CurvePoint(x: 0.25, y: 0.25),
        CurvePoint(x: 0.5, y: 0.5),
        CurvePoint(x: 0.75, y: 0.75),
        CurvePoint(x: 1, y: 1)
    ]
}

nonisolated enum CurveChannel: String, CaseIterable, Identifiable, Sendable {
    case master
    case red
    case green
    case blue

    var id: String { rawValue }

    var title: String {
        switch self {
        case .master: return "RGB"
        case .red: return "红"
        case .green: return "绿"
        case .blue: return "蓝"
        }
    }

    var accessibilityTitle: String {
        switch self {
        case .master: return "RGB 主曲线"
        case .red: return "红色通道"
        case .green: return "绿色通道"
        case .blue: return "蓝色通道"
        }
    }
}

/// 单通道曲线：固定 5 个控制点，支持二维拖动（首尾点仅纵向移动）。
nonisolated struct CurveChannelSettings: Codable, Equatable, Sendable {
    static let pointCount = 5
    private static let minimumGap = 0.045

    var points: [CurvePoint]

    init(points: [CurvePoint] = CurvePoint.identityPoints) {
        self.points = points
        normalize()
    }

    static let identity = CurveChannelSettings()

    var isIdentity: Bool {
        guard points.count == CurvePoint.identityPoints.count else { return false }
        for (lhs, rhs) in zip(points, CurvePoint.identityPoints) {
            if abs(lhs.x - rhs.x) > 0.001 || abs(lhs.y - rhs.y) > 0.001 { return false }
        }
        return true
    }

    /// 规范化控制点：数量不足时回退到线性曲线，保证 x 单调递增并钳制到 0...1。
    mutating func normalize() {
        guard points.count >= 2 else {
            points = CurvePoint.identityPoints
            return
        }
        for index in points.indices {
            points[index].x = Self.clamp(points[index].x)
            points[index].y = Self.clamp(points[index].y)
        }
        points.sort { $0.x < $1.x }
        points[0].x = 0
        points[points.count - 1].x = 1
        guard points.count > 2 else {
            points[0].y = 0
            points[1].y = 1
            return
        }
        for index in 1..<(points.count - 1) {
            let lower = points[index - 1].x + Self.minimumGap
            let upper = points[index + 1].x - Self.minimumGap
            if upper >= lower {
                points[index].x = min(max(points[index].x, lower), upper)
            } else {
                points[index].x = (points[index - 1].x + points[index + 1].x) / 2
            }
        }
    }

    func sanitized() -> CurveChannelSettings {
        var copy = self
        copy.normalize()
        return copy
    }

    /// 拖动单个控制点：首尾点锁定在 x=0/1，中间点不允许越过相邻点，y 钳制在 0...1。
    mutating func setPoint(index: Int, x: Double, y: Double) {
        guard points.indices.contains(index) else { return }
        if points.count < 2 { points = CurvePoint.identityPoints }
        if index == 0 {
            points[index].x = 0
        } else if index == points.count - 1 {
            points[index].x = 1
        } else {
            let lower = points[index - 1].x + Self.minimumGap
            let upper = points[index + 1].x - Self.minimumGap
            if upper >= lower {
                points[index].x = min(max(Self.clamp(x), lower), upper)
            }
        }
        points[index].y = Self.clamp(y)
    }

    mutating func reset() {
        points = CurvePoint.identityPoints
    }

    func value(at input: Double) -> Double {
        CurveEvaluator(points: sanitized().points).value(at: input)
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}

/// 单调三次 Hermite（Fritsch–Carlson）插值：曲线平滑且不会在控制点之间过冲。
nonisolated struct CurveEvaluator: Sendable {
    private let points: [CurvePoint]
    private let tangents: [Double]

    init(points: [CurvePoint]) {
        let source = points.count >= 2 ? points : CurvePoint.identityPoints
        self.points = source
        self.tangents = Self.makeTangents(points: source)
    }

    func value(at input: Double) -> Double {
        let x = min(max(input, 0), 1)
        guard let first = points.first, let last = points.last else { return x }
        if x <= first.x { return min(max(first.y, 0), 1) }
        if x >= last.x { return min(max(last.y, 0), 1) }

        var segment = 0
        for index in 0..<(points.count - 1) where x >= points[index].x && x <= points[index + 1].x {
            segment = index
            break
        }
        let p0 = points[segment]
        let p1 = points[segment + 1]
        let h = max(p1.x - p0.x, 1e-6)
        let t = (x - p0.x) / h
        let t2 = t * t
        let t3 = t2 * t
        let h00 = 2 * t3 - 3 * t2 + 1
        let h10 = t3 - 2 * t2 + t
        let h01 = -2 * t3 + 3 * t2
        let h11 = t3 - t2
        let output = h00 * p0.y
            + h10 * h * tangents[segment]
            + h01 * p1.y
            + h11 * h * tangents[segment + 1]
        return min(max(output, 0), 1)
    }

    private static func makeTangents(points: [CurvePoint]) -> [Double] {
        let count = points.count
        guard count >= 2 else { return [1] }
        var secants = [Double](repeating: 0, count: count - 1)
        var intervals = [Double](repeating: 0, count: count - 1)
        for index in 0..<(count - 1) {
            let dx = max(points[index + 1].x - points[index].x, 1e-6)
            intervals[index] = dx
            secants[index] = (points[index + 1].y - points[index].y) / dx
        }
        var tangents = [Double](repeating: 0, count: count)
        tangents[0] = secants[0]
        tangents[count - 1] = secants[count - 2]
        guard count > 2 else { return tangents }
        for index in 1..<(count - 1) {
            let previous = secants[index - 1]
            let next = secants[index]
            if previous * next <= 0 {
                tangents[index] = 0
            } else {
                let hPrevious = intervals[index - 1]
                let hNext = intervals[index]
                let w1 = 2 * hNext + hPrevious
                let w2 = hNext + 2 * hPrevious
                tangents[index] = (w1 + w2) / (w1 / previous + w2 / next)
            }
        }
        return tangents
    }
}

/// 一键曲线预设：只替换 RGB 主曲线，保留红 / 绿 / 蓝分通道微调。
nonisolated enum ToneCurvePreset: String, CaseIterable, Identifiable, Sendable {
    case linear
    case sCurve
    case brighten
    case darken
    case matte

    var id: String { rawValue }

    var title: String {
        switch self {
        case .linear: return "线性"
        case .sCurve: return "S 曲线"
        case .brighten: return "提亮"
        case .darken: return "压暗"
        case .matte: return "柔雾"
        }
    }

    var channel: CurveChannelSettings {
        switch self {
        case .linear:
            return .identity
        case .sCurve:
            return CurveChannelSettings(points: [
                CurvePoint(x: 0, y: 0),
                CurvePoint(x: 0.25, y: 0.20),
                CurvePoint(x: 0.5, y: 0.5),
                CurvePoint(x: 0.75, y: 0.80),
                CurvePoint(x: 1, y: 1)
            ])
        case .brighten:
            return CurveChannelSettings(points: [
                CurvePoint(x: 0, y: 0),
                CurvePoint(x: 0.25, y: 0.32),
                CurvePoint(x: 0.5, y: 0.58),
                CurvePoint(x: 0.75, y: 0.82),
                CurvePoint(x: 1, y: 1)
            ])
        case .darken:
            return CurveChannelSettings(points: [
                CurvePoint(x: 0, y: 0),
                CurvePoint(x: 0.25, y: 0.19),
                CurvePoint(x: 0.5, y: 0.43),
                CurvePoint(x: 0.75, y: 0.70),
                CurvePoint(x: 1, y: 1)
            ])
        case .matte:
            return CurveChannelSettings(points: [
                CurvePoint(x: 0, y: 0.08),
                CurvePoint(x: 0.25, y: 0.28),
                CurvePoint(x: 0.5, y: 0.52),
                CurvePoint(x: 0.75, y: 0.77),
                CurvePoint(x: 1, y: 0.96)
            ])
        }
    }
}

nonisolated struct ToneCurveSettings: Codable, Equatable, Sendable {
    var master: CurveChannelSettings
    var red: CurveChannelSettings
    var green: CurveChannelSettings
    var blue: CurveChannelSettings

    init(
        master: CurveChannelSettings = .identity,
        red: CurveChannelSettings = .identity,
        green: CurveChannelSettings = .identity,
        blue: CurveChannelSettings = .identity
    ) {
        self.master = master
        self.red = red
        self.green = green
        self.blue = blue
    }

    static let identity = ToneCurveSettings()

    var isIdentity: Bool {
        master.isIdentity && red.isIdentity && green.isIdentity && blue.isIdentity
    }

    func channel(_ channel: CurveChannel) -> CurveChannelSettings {
        switch channel {
        case .master: return master
        case .red: return red
        case .green: return green
        case .blue: return blue
        }
    }

    mutating func setChannel(_ settings: CurveChannelSettings, for channel: CurveChannel) {
        switch channel {
        case .master: master = settings
        case .red: red = settings
        case .green: green = settings
        case .blue: blue = settings
        }
    }

    @discardableResult
    mutating func setPoint(channel: CurveChannel, index: Int, x: Double, y: Double) -> Bool {
        var settings = self.channel(channel)
        let previous = settings
        settings.setPoint(index: index, x: x, y: y)
        guard settings != previous else { return false }
        setChannel(settings, for: channel)
        return true
    }

    mutating func reset(_ channel: CurveChannel) {
        setChannel(.identity, for: channel)
    }

    mutating func applyPreset(_ preset: ToneCurvePreset) {
        master = preset.channel
    }

    mutating func resetAll() {
        self = .identity
    }

    func sanitized() -> ToneCurveSettings {
        ToneCurveSettings(
            master: master.sanitized(),
            red: red.sanitized(),
            green: green.sanitized(),
            blue: blue.sanitized()
        )
    }

    /// 输入 sRGB 编码值，先应用红 / 绿 / 蓝分通道曲线，再应用 RGB 主曲线。
    func applying(to color: SIMD3<Double>) -> SIMD3<Double> {
        let clean = sanitized()
        let master = CurveEvaluator(points: clean.master.points)
        let redCurve = CurveEvaluator(points: clean.red.points)
        let greenCurve = CurveEvaluator(points: clean.green.points)
        let blueCurve = CurveEvaluator(points: clean.blue.points)
        return SIMD3<Double>(
            master.value(at: redCurve.value(at: color.x)),
            master.value(at: greenCurve.value(at: color.y)),
            master.value(at: blueCurve.value(at: color.z))
        )
    }

    /// 量化缓存键：0.005 精度足以避免拖动时重复生成立方体。
    var cacheKey: String {
        let clean = sanitized()
        let channels = [clean.master, clean.red, clean.green, clean.blue]
        var parts: [String] = []
        for channel in channels {
            for point in channel.points {
                parts.append(String(Int((point.x * 200).rounded())))
                parts.append(String(Int((point.y * 200).rounded())))
            }
        }
        return parts.joined(separator: ".")
    }
}

/// 由曲线生成 33 点 3D LUT，复用现有 CIColorCube 渲染与缓存管线。
nonisolated enum ToneCurveCubeBuilder {
    static let dimension = 33

    static func makeCube(settings: ToneCurveSettings, dimension: Int = dimension) -> LUTCube {
        let n = max(dimension, 2)
        let clean = settings.sanitized()
        let master = CurveEvaluator(points: clean.master.points)
        let redCurve = CurveEvaluator(points: clean.red.points)
        let greenCurve = CurveEvaluator(points: clean.green.points)
        let blueCurve = CurveEvaluator(points: clean.blue.points)

        var values = [Float](repeating: 0, count: n * n * n * 4)
        let denominator = Double(n - 1)
        var offset = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let inputR = Double(r) / denominator
                    let inputG = Double(g) / denominator
                    let inputB = Double(b) / denominator
                    let outputR = master.value(at: redCurve.value(at: inputR))
                    let outputG = master.value(at: greenCurve.value(at: inputG))
                    let outputB = master.value(at: blueCurve.value(at: inputB))
                    values[offset] = Float(outputR)
                    values[offset + 1] = Float(outputG)
                    values[offset + 2] = Float(outputB)
                    values[offset + 3] = 1
                    offset += 4
                }
            }
        }
        return LUTCube(name: "Tone Curve", dimension: n, rgba: values)
    }

    static func makePayload(settings: ToneCurveSettings) -> CubePayload {
        CubePayload(
            data: makeCube(settings: settings).coreImageData(),
            dimension: dimension
        )
    }
}
