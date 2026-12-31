import Foundation
import CoreImage

/// 分色（HSL）可调通道。
nonisolated enum HSLChannel: String, CaseIterable, Identifiable, Sendable {
    case hue
    case saturation
    case luminance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hue: return "色相"
        case .saturation: return "饱和"
        case .luminance: return "明度"
        }
    }

    var range: ClosedRange<Double> {
        switch self {
        case .hue: return -45...45
        case .saturation, .luminance: return -100...100
        }
    }

    func displayValue(_ value: Double) -> String {
        switch self {
        case .hue:
            return String(format: "%+.0f°", value)
        case .saturation, .luminance:
            return String(format: "%+.0f", value)
        }
    }
}

/// 八条色相带：红 / 橙 / 黄 / 绿 / 青 / 蓝 / 紫 / 洋红。
nonisolated enum HSLBand: String, CaseIterable, Identifiable, Codable, Sendable {
    case red
    case orange
    case yellow
    case green
    case aqua
    case blue
    case purple
    case magenta

    var id: String { rawValue }

    var index: Int {
        switch self {
        case .red: return 0
        case .orange: return 1
        case .yellow: return 2
        case .green: return 3
        case .aqua: return 4
        case .blue: return 5
        case .purple: return 6
        case .magenta: return 7
        }
    }

    /// 色相带中心（度，0 为红，顺时针经过黄 / 绿 / 青 / 蓝 / 洋红）。
    var centerDegrees: Double {
        switch self {
        case .red: return 0
        case .orange: return 30
        case .yellow: return 60
        case .green: return 120
        case .aqua: return 180
        case .blue: return 240
        case .purple: return 270
        case .magenta: return 330
        }
    }

    var title: String {
        switch self {
        case .red: return "红"
        case .orange: return "橙"
        case .yellow: return "黄"
        case .green: return "绿"
        case .aqua: return "青"
        case .blue: return "蓝"
        case .purple: return "紫"
        case .magenta: return "洋红"
        }
    }

    var accessibilityTitle: String {
        switch self {
        case .red: return "红色"
        case .orange: return "橙色"
        case .yellow: return "黄色"
        case .green: return "绿色"
        case .aqua: return "青色"
        case .blue: return "蓝色"
        case .purple: return "紫色"
        case .magenta: return "洋红"
        }
    }
}

/// 单条色相带的调整量。
nonisolated struct HSLAdjustment: Codable, Equatable, Sendable {
    /// 色相偏移（度），-45...45。
    var hue: Double = 0
    /// 饱和度增减（百分比），-100...100。
    var saturation: Double = 0
    /// 明度增减（百分比），-100...100。
    var luminance: Double = 0

    var isIdentity: Bool {
        abs(hue) <= 0.001 && abs(saturation) <= 0.001 && abs(luminance) <= 0.001
    }

    func value(for channel: HSLChannel) -> Double {
        switch channel {
        case .hue: return hue
        case .saturation: return saturation
        case .luminance: return luminance
        }
    }

    mutating func set(_ value: Double, for channel: HSLChannel) {
        let clamped = min(max(value, channel.range.lowerBound), channel.range.upperBound)
        switch channel {
        case .hue: hue = clamped
        case .saturation: saturation = clamped
        case .luminance: luminance = clamped
        }
    }

    func sanitized() -> HSLAdjustment {
        HSLAdjustment(
            hue: min(max(hue, -45), 45),
            saturation: min(max(saturation, -100), 100),
            luminance: min(max(luminance, -100), 100)
        )
    }
}

/// 八通道分色设置。
nonisolated struct HSLSettings: Codable, Equatable, Sendable {
    /// 按 `HSLBand.index` 顺序保存的 8 条调整量。
    var adjustments: [HSLAdjustment]

    init() {
        adjustments = Array(repeating: HSLAdjustment(), count: HSLBand.allCases.count)
    }

    private enum CodingKeys: String, CodingKey {
        case adjustments
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decoded = try container.decodeIfPresent([HSLAdjustment].self, forKey: .adjustments) ?? []
        adjustments = Array(repeating: HSLAdjustment(), count: HSLBand.allCases.count)
        for index in 0..<min(decoded.count, adjustments.count) {
            adjustments[index] = decoded[index].sanitized()
        }
    }

    func adjustment(for band: HSLBand) -> HSLAdjustment {
        let index = band.index
        guard adjustments.indices.contains(index) else { return HSLAdjustment() }
        return adjustments[index]
    }

    mutating func setAdjustment(_ adjustment: HSLAdjustment, for band: HSLBand) {
        ensureShape()
        adjustments[band.index] = adjustment.sanitized()
    }

    mutating func setValue(_ value: Double, channel: HSLChannel, band: HSLBand) {
        ensureShape()
        var adjustment = adjustments[band.index]
        adjustment.set(value, for: channel)
        adjustments[band.index] = adjustment
    }

    mutating func reset(_ band: HSLBand) {
        ensureShape()
        adjustments[band.index] = HSLAdjustment()
    }

    mutating func resetAll() {
        adjustments = Array(repeating: HSLAdjustment(), count: HSLBand.allCases.count)
    }

    var isIdentity: Bool {
        adjustments.allSatisfy(\.isIdentity)
    }

    var adjustedBandCount: Int {
        adjustments.filter { !$0.isIdentity }.count
    }

    /// 以 0.5° / 1% 量化生成缓存键，拖动滑杆时避免大量重复 GC。
    var cacheKey: String {
        adjustments.enumerated().map { index, adjustment in
            let hue = (adjustment.hue * 2).rounded() / 2
            let saturation = adjustment.saturation.rounded()
            let luminance = adjustment.luminance.rounded()
            return "\(index):\(hue):\(saturation):\(luminance)"
        }.joined(separator: "|")
    }

    func sanitized() -> HSLSettings {
        var copy = self
        copy.ensureShape()
        copy.adjustments = copy.adjustments.map { $0.sanitized() }
        return copy
    }

    private mutating func ensureShape() {
        let count = HSLBand.allCases.count
        if adjustments.count < count {
            adjustments.append(contentsOf: Array(repeating: HSLAdjustment(), count: count - adjustments.count))
        } else if adjustments.count > count {
            adjustments = Array(adjustments.prefix(count))
        }
    }
}

/// RGB ⇄ HSL 转换与分色映射。
nonisolated enum HSLMath {
    static func normalizeHue(_ value: Double) -> Double {
        let wrapped = value.truncatingRemainder(dividingBy: 360)
        return wrapped < 0 ? wrapped + 360 : wrapped
    }

    /// 返回 (h: 0...360, s: 0...1, l: 0...1)。
    static func rgbToHSL(r: Double, g: Double, b: Double) -> (h: Double, s: Double, l: Double) {
        let maxValue = max(r, max(g, b))
        let minValue = min(r, min(g, b))
        let delta = maxValue - minValue
        let lightness = (maxValue + minValue) / 2
        guard delta > 1e-9 else { return (0, 0, lightness) }

        let denominator = 1 - abs(2 * lightness - 1)
        let saturation = denominator > 1e-9 ? delta / denominator : 0
        var hue: Double
        if maxValue == r {
            hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
        } else if maxValue == g {
            hue = (b - r) / delta + 2
        } else {
            hue = (r - g) / delta + 4
        }
        hue *= 60
        return (normalizeHue(hue), min(max(saturation, 0), 1), lightness)
    }

    static func hslToRGB(h: Double, s: Double, l: Double) -> (r: Double, g: Double, b: Double) {
        let hue = normalizeHue(h)
        let saturation = min(max(s, 0), 1)
        let lightness = min(max(l, 0), 1)
        let chroma = (1 - abs(2 * lightness - 1)) * saturation
        let section = hue / 60
        let x = chroma * (1 - abs(section.truncatingRemainder(dividingBy: 2) - 1))
        let m = lightness - chroma / 2
        var rgb: (Double, Double, Double)
        switch section {
        case 0..<1: rgb = (chroma, x, 0)
        case 1..<2: rgb = (x, chroma, 0)
        case 2..<3: rgb = (0, chroma, x)
        case 3..<4: rgb = (0, x, chroma)
        case 4..<5: rgb = (x, 0, chroma)
        default: rgb = (chroma, 0, x)
        }
        return (
            min(max(rgb.0 + m, 0), 1),
            min(max(rgb.1 + m, 0), 1),
            min(max(rgb.2 + m, 0), 1)
        )
    }

    /// 返回距离当前色相最近的两条色相带及其线性混合权重（权重和为 1）。
    static func dominantBands(forHue hue: Double) -> (first: Int, firstWeight: Double, second: Int, secondWeight: Double) {
        let bands = HSLBand.allCases
        var distances: [(index: Int, distance: Double)] = []
        distances.reserveCapacity(bands.count)
        let normalized = normalizeHue(hue)
        for band in bands {
            let raw = abs(normalized - band.centerDegrees)
            let distance = min(raw, 360 - raw)
            distances.append((band.index, distance))
        }
        distances.sort { $0.distance < $1.distance }
        let first = distances[0]
        let second = distances[1]
        let total = first.distance + second.distance
        if total <= 1e-9 {
            return (first.index, 1, second.index, 0)
        }
        let secondWeight = first.distance / total
        return (first.index, 1 - secondWeight, second.index, secondWeight)
    }

    /// 把一条 RGB 像素按八通道分色设置映射到新的 RGB。
    static func apply(_ settings: HSLSettings, r: Double, g: Double, b: Double) -> (r: Double, g: Double, b: Double) {
        let hsl = rgbToHSL(r: r, g: g, b: b)
        // 近乎无彩色的像素没有色相意义，直接跳过避免灰阶被染色。
        guard hsl.s > 1e-4, hsl.l > 1e-5, hsl.l < 1 - 1e-5 else { return (r, g, b) }
        let bands = dominantBands(forHue: hsl.h)
        let first = settings.adjustments.indices.contains(bands.first) ? settings.adjustments[bands.first] : HSLAdjustment()
        let second = settings.adjustments.indices.contains(bands.second) ? settings.adjustments[bands.second] : HSLAdjustment()

        let hueShift = first.hue * bands.firstWeight + second.hue * bands.secondWeight
        let saturationDelta = (first.saturation * bands.firstWeight + second.saturation * bands.secondWeight) / 100
        let luminanceDelta = (first.luminance * bands.firstWeight + second.luminance * bands.secondWeight) / 100

        let newHue = normalizeHue(hsl.h + hueShift)
        let newSaturation = min(max(hsl.s * (1 + saturationDelta), 0), 1)
        let newLightness: Double
        if luminanceDelta >= 0 {
            newLightness = hsl.l + (1 - hsl.l) * luminanceDelta * 0.65
        } else {
            newLightness = hsl.l + hsl.l * luminanceDelta * 0.65
        }
        return hslToRGB(h: newHue, s: newSaturation, l: min(max(newLightness, 0), 1))
    }
}

/// 把八通道分色设置烘焙成 3D LUT，复用现有 CIColorCube 渲染与缓存管线。
nonisolated enum HSLCubeBuilder {
    static let dimension = 25

    static func makeCube(settings: HSLSettings, dimension: Int = dimension) -> LUTCube {
        let n = max(dimension, 2)
        let clean = settings.sanitized()
        var values = [Float](repeating: 0, count: n * n * n * 4)
        let denominator = Double(n - 1)
        var offset = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let output = HSLMath.apply(
                        clean,
                        r: Double(r) / denominator,
                        g: Double(g) / denominator,
                        b: Double(b) / denominator
                    )
                    values[offset] = Float(output.r)
                    values[offset + 1] = Float(output.g)
                    values[offset + 2] = Float(output.b)
                    values[offset + 3] = 1
                    offset += 4
                }
            }
        }
        return LUTCube(name: "HSL Color Mix", dimension: n, rgba: values)
    }

    static func makePayload(settings: HSLSettings) -> CubePayload {
        CubePayload(
            data: makeCube(settings: settings).coreImageData(),
            dimension: dimension
        )
    }
}
