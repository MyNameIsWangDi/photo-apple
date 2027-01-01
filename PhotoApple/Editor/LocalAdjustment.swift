import CoreImage
import Foundation

/// 局部调整蒙版形态：径向（圆形，可反转压暗背景）与线性（渐变，可调方向与过渡）。
nonisolated enum LocalMaskKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case radial
    case linear

    var id: String { rawValue }

    var title: String {
        switch self {
        case .radial: return "径向"
        case .linear: return "线性"
        }
    }
}

/// 局部调整分区：遮罩几何、光影、色彩。
nonisolated enum LocalSection: String, CaseIterable, Identifiable, Sendable {
    case mask
    case tone
    case color

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mask: return "遮罩"
        case .tone: return "光影"
        case .color: return "色彩"
        }
    }
}

/// 单个局部调整：一块蒙版 + 独立的曝光 / 对比 / 饱和 / 白平衡 / 色相。
/// 中心点与范围全部使用归一化坐标（0...1，原点在左上），渲染时换算到 Core Image 坐标系。
nonisolated struct LocalAdjustment: Codable, Equatable, Sendable {
    var kind: LocalMaskKind = .radial
    var centerX: Double = 0.5
    var centerY: Double = 0.5
    /// 径向半径，占画面短边比例。
    var radius: Double = 0.38
    /// 径向羽化 0...1，0 为硬边，1 为从圆心到外缘完全柔化。
    var feather: Double = 0.6
    /// 线性渐变方向（度）：0 为从左到右，90 为从上到下。
    var angle: Double = 0
    /// 线性过渡宽度，占画面长边比例。
    var transition: Double = 0.35
    /// 反转蒙版：径向时作用于圆外，线性时交换两侧。
    var invertMask: Bool = false

    var exposure: Double = 0      // EV, -2...2
    var contrast: Double = 0      // 增量, -0.5...0.5，滤镜对比度 = 1 + contrast
    var saturation: Double = 1    // 0...2
    var vibrance: Double = 0      // -1...1
    var temperature: Double = 6500 // 4000...9000
    var tint: Double = 0          // -1...1
    var hue: Double = 0           // 度, -180...180

    init() {}

    private enum CodingKeys: String, CodingKey {
        case kind, centerX, centerY, radius, feather, angle, transition, invertMask
        case exposure, contrast, saturation, vibrance, temperature, tint, hue
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decodeIfPresent(LocalMaskKind.self, forKey: .kind) ?? .radial
        centerX = try container.decodeIfPresent(Double.self, forKey: .centerX) ?? 0.5
        centerY = try container.decodeIfPresent(Double.self, forKey: .centerY) ?? 0.5
        radius = try container.decodeIfPresent(Double.self, forKey: .radius) ?? 0.38
        feather = try container.decodeIfPresent(Double.self, forKey: .feather) ?? 0.6
        angle = try container.decodeIfPresent(Double.self, forKey: .angle) ?? 0
        transition = try container.decodeIfPresent(Double.self, forKey: .transition) ?? 0.35
        invertMask = try container.decodeIfPresent(Bool.self, forKey: .invertMask) ?? false
        exposure = try container.decodeIfPresent(Double.self, forKey: .exposure) ?? 0
        contrast = try container.decodeIfPresent(Double.self, forKey: .contrast) ?? 0
        saturation = try container.decodeIfPresent(Double.self, forKey: .saturation) ?? 1
        vibrance = try container.decodeIfPresent(Double.self, forKey: .vibrance) ?? 0
        temperature = try container.decodeIfPresent(Double.self, forKey: .temperature) ?? 6500
        tint = try container.decodeIfPresent(Double.self, forKey: .tint) ?? 0
        hue = try container.decodeIfPresent(Double.self, forKey: .hue) ?? 0
    }

    /// 是否设置了实际调色参数（只挪动蒙版不产生效果）。
    var isIdentity: Bool {
        abs(exposure) < 0.0005
            && abs(contrast) < 0.0005
            && abs(saturation - 1) < 0.0005
            && abs(vibrance) < 0.0005
            && abs(temperature - 6500) < 0.5
            && abs(tint) < 0.0005
            && abs(hue) < 0.05
    }

    var hasAdjustments: Bool { !isIdentity }

    func sanitized() -> LocalAdjustment {
        var copy = self
        copy.centerX = min(max(centerX, 0), 1)
        copy.centerY = min(max(centerY, 0), 1)
        copy.radius = min(max(radius, 0.05), 0.9)
        copy.feather = min(max(feather, 0), 1)
        copy.angle = min(max(angle, -180), 180)
        copy.transition = min(max(transition, 0.03), 0.9)
        copy.exposure = min(max(exposure, -2), 2)
        copy.contrast = min(max(contrast, -0.5), 0.5)
        copy.saturation = min(max(saturation, 0), 2)
        copy.vibrance = min(max(vibrance, -1), 1)
        copy.temperature = min(max(temperature, 4000), 9000)
        copy.tint = min(max(tint, -1), 1)
        copy.hue = min(max(hue, -180), 180)
        return copy
    }
}

/// 局部调整渲染：先对全图施加局部影调/色彩，再用径向或线性渐变蒙版混合回原图。
nonisolated enum LocalAdjustmentRenderer {
    static func apply(_ settings: LocalAdjustment, to image: CIImage) -> CIImage {
        guard settings.hasAdjustments else { return image }
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return image }
        let config = settings.sanitized()
        let adjusted = adjustedImage(config, from: image)
        guard let mask = maskImage(config, extent: extent) else { return adjusted }
        let blend = CIFilter.blendWithMask()
        blend.inputImage = adjusted
        blend.backgroundImage = image
        blend.maskImage = mask
        return blend.outputImage?.cropped(to: extent) ?? adjusted.cropped(to: extent)
    }

    /// 仅计算施加局部参数后的全图，用于蒙版预览与测试。
    static func adjustedImage(_ config: LocalAdjustment, from input: CIImage) -> CIImage {
        var image = input
        if abs(config.exposure) > 0.0005 {
            let filter = CIFilter.exposureAdjust()
            filter.inputImage = image
            filter.ev = Float(config.exposure)
            if let output = filter.outputImage { image = output }
        }
        if abs(config.contrast) > 0.0005 || abs(config.saturation - 1) > 0.0005 {
            let filter = CIFilter.colorControls()
            filter.inputImage = image
            filter.contrast = Float(1 + config.contrast)
            filter.saturation = Float(config.saturation)
            if let output = filter.outputImage { image = output }
        }
        if abs(config.vibrance) > 0.0005 {
            let filter = CIFilter.vibrance()
            filter.inputImage = image
            filter.amount = Float(config.vibrance)
            if let output = filter.outputImage { image = output }
        }
        if abs(config.hue) > 0.05 {
            let filter = CIFilter.hueAdjust()
            filter.inputImage = image
            filter.angle = Float(config.hue * .pi / 180)
            if let output = filter.outputImage {
                image = output.cropped(to: input.extent)
            }
        }
        if abs(config.temperature - 6500) >= 1 || abs(config.tint) > 0.0005 {
            let filter = CIFilter.temperatureAndTint()
            filter.inputImage = image
            filter.neutral = CIVector(x: 6500, y: 0)
            filter.targetNeutral = CIVector(x: CGFloat(config.temperature), y: CGFloat(config.tint * 55))
            if let output = filter.outputImage { image = output }
        }
        return image.cropped(to: input.extent)
    }

    static func maskImage(_ config: LocalAdjustment, extent: CGRect) -> CIImage? {
        let white = CIColor(red: 1, green: 1, blue: 1, alpha: 1)
        let black = CIColor(red: 0, green: 0, blue: 0, alpha: 1)
        let inner = config.invertMask ? black : white
        let outer = config.invertMask ? white : black
        let center = CGPoint(
            x: extent.minX + CGFloat(config.centerX) * extent.width,
            y: extent.minY + CGFloat(1 - config.centerY) * extent.height
        )
        switch config.kind {
        case .radial:
            let radius = max(1, CGFloat(config.radius) * min(extent.width, extent.height))
            let feather = CGFloat(config.feather)
            let radius0 = max(0, radius * (1 - feather))
            let gradient = CIFilter.radialGradient()
            gradient.center = center
            gradient.radius0 = Float(radius0)
            gradient.radius1 = Float(max(radius0 + 0.5, radius))
            gradient.color0 = inner
            gradient.color1 = outer
            return gradient.outputImage?.cropped(to: extent)
        case .linear:
            let radians = CGFloat(config.angle) * .pi / 180
            // UI 角度 0 为从左到右，90 为从上到下；Core Image 的 y 轴向上。
            let direction = CGVector(dx: cos(radians), dy: -sin(radians))
            let half = max(1, CGFloat(config.transition) * max(extent.width, extent.height) * 0.6)
            let start = CGPoint(x: center.x - direction.dx * half, y: center.y - direction.dy * half)
            let end = CGPoint(x: center.x + direction.dx * half, y: center.y + direction.dy * half)
            let gradient = CIFilter.linearGradient()
            gradient.point0 = config.invertMask ? end : start
            gradient.point1 = config.invertMask ? start : end
            gradient.color0 = black
            gradient.color1 = white
            return gradient.outputImage?.cropped(to: extent)
        }
    }
}

/// 一键局部预设：覆盖人像提亮、背景压暗、逆光暖阳、底部冷调等高频场景。
nonisolated enum LocalPreset: String, CaseIterable, Identifiable, Sendable {
    case brightenSubject
    case darkenBackground
    case warmSun
    case coolShadow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .brightenSubject: return "提亮主体"
        case .darkenBackground: return "压暗背景"
        case .warmSun: return "暖阳"
        case .coolShadow: return "冷调"
        }
    }

    func adjustment() -> LocalAdjustment {
        var item = LocalAdjustment()
        switch self {
        case .brightenSubject:
            item.kind = .radial
            item.centerX = 0.5
            item.centerY = 0.45
            item.radius = 0.4
            item.feather = 0.65
            item.exposure = 0.55
            item.contrast = 0.06
            item.saturation = 1.06
            item.vibrance = 0.18
        case .darkenBackground:
            item.kind = .radial
            item.centerX = 0.5
            item.centerY = 0.45
            item.radius = 0.42
            item.feather = 0.5
            item.invertMask = true
            item.exposure = -0.75
            item.contrast = -0.04
            item.saturation = 0.88
            item.temperature = 6300
        case .warmSun:
            item.kind = .radial
            item.centerX = 0.68
            item.centerY = 0.28
            item.radius = 0.55
            item.feather = 0.85
            item.exposure = 0.28
            item.saturation = 1.1
            item.vibrance = 0.2
            item.temperature = 7600
            item.tint = 0.08
        case .coolShadow:
            item.kind = .linear
            item.centerX = 0.5
            item.centerY = 0.55
            item.angle = 90
            item.transition = 0.35
            item.exposure = -0.35
            item.saturation = 0.92
            item.vibrance = 0.1
            item.temperature = 5200
            item.tint = -0.05
        }
        return item
    }
}
