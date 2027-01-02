import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// 视频调色工具（主调色，位于 LOG 还原之后、创意 LUT 之前）。
nonisolated enum VideoGradeTool: String, CaseIterable, Identifiable, Sendable {
    case exposure
    case contrast
    case saturation
    case vibrance
    case temperature
    case tint
    case highlights
    case shadows

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exposure: return "曝光"
        case .contrast: return "对比度"
        case .saturation: return "饱和度"
        case .vibrance: return "自然饱和度"
        case .temperature: return "色温"
        case .tint: return "色调"
        case .highlights: return "高光"
        case .shadows: return "阴影"
        }
    }

    var shortTitle: String { title }

    var symbol: String {
        switch self {
        case .exposure: return "sun.max.fill"
        case .contrast: return "circle.lefthalf.filled"
        case .saturation: return "drop.fill"
        case .vibrance: return "paintpalette.fill"
        case .temperature: return "thermometer.medium"
        case .tint: return "eyedropper"
        case .highlights: return "sun.haze.fill"
        case .shadows: return "moon.fill"
        }
    }

    var range: ClosedRange<Double> {
        switch self {
        case .exposure: return -2.0...2.0
        case .contrast: return 0.5...1.5
        case .saturation: return 0.0...2.0
        case .vibrance: return -1.0...1.0
        case .temperature: return 4000.0...9000.0
        case .tint: return -1.0...1.0
        case .highlights: return -1.0...1.0
        case .shadows: return -1.0...1.0
        }
    }

    var neutralValue: Double {
        switch self {
        case .exposure: return 0
        case .contrast, .saturation: return 1
        case .vibrance, .tint: return 0
        case .temperature: return 6500
        case .highlights, .shadows: return 0
        }
    }

    func value(in recipe: VideoEditRecipe) -> Double {
        switch self {
        case .exposure: return recipe.exposure
        case .contrast: return recipe.contrast
        case .saturation: return recipe.saturation
        case .vibrance: return recipe.vibrance
        case .temperature: return recipe.temperature
        case .tint: return recipe.tint
        case .highlights: return recipe.highlights
        case .shadows: return recipe.shadows
        }
    }

    func set(_ value: Double, in recipe: inout VideoEditRecipe) {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        switch self {
        case .exposure: recipe.exposure = clamped
        case .contrast: recipe.contrast = clamped
        case .saturation: recipe.saturation = clamped
        case .vibrance: recipe.vibrance = clamped
        case .temperature: recipe.temperature = clamped
        case .tint: recipe.tint = clamped
        case .highlights: recipe.highlights = clamped
        case .shadows: recipe.shadows = clamped
        }
    }

    func displayValue(_ value: Double) -> String {
        switch self {
        case .exposure: return String(format: "%+.2f EV", value)
        case .contrast, .saturation: return String(format: "%.2f", value)
        case .vibrance, .tint, .highlights, .shadows: return String(format: "%+.0f", value * 100)
        case .temperature: return "\(Int(value.rounded()))K"
        }
    }
}

/// 非破坏性视频调色与裁剪配方。色彩管线复用 `EditRecipe` 的 Core Image 渲染链，保证照片与视频效果一致。
nonisolated struct VideoEditRecipe: Equatable, Sendable {
    var logProfile: LogProfile? = nil
    var logExposure: Double = 0
    var logTemperature: Double = 6500
    var logTint: Double = 0
    var logStrength: Double = 1

    var lutID: String? = nil
    var lutIntensity: Double = 1

    var exposure: Double = 0
    var contrast: Double = 1
    var saturation: Double = 1
    var vibrance: Double = 0
    var temperature: Double = 6500
    var tint: Double = 0
    var highlights: Double = 0
    var shadows: Double = 0

    /// 裁剪起点（秒，源时间轴）。
    var trimStart: Double = 0
    /// 裁剪终点（秒，源时间轴）；nil 表示使用整段视频时长。
    var trimEnd: Double? = nil
    var isMuted: Bool = false
    /// 变速倍率：0.5× 慢动作、1× 原速、1.5× / 2× 快进；预览与导出保持一致。
    var speed: Double = 1

    /// 界面提供的常用变速档位。
    static let speedOptions: [Double] = [0.5, 1, 1.5, 2]
    static let speedRange: ClosedRange<Double> = 0.25...4

    var hasSpeedChange: Bool { abs(speed - 1) > 0.001 }

    /// 倍率文本，例如 “0.5×”“1×”“1.5×”“2×”。
    var speedLabel: String {
        String(format: "%g×", speed)
    }

    var hasLogConversion: Bool { logProfile != nil && logStrength > 0.001 }
    var hasLUT: Bool { lutID != nil && lutIntensity > 0.001 }
    var hasGrade: Bool {
        abs(exposure) > 0.0001
            || abs(contrast - 1) > 0.0001
            || abs(saturation - 1) > 0.0001
            || abs(vibrance) > 0.0001
            || abs(temperature - 6500) > 0.01
            || abs(tint) > 0.0001
            || abs(highlights) > 0.0001
            || abs(shadows) > 0.0001
    }
    var hasColorEdits: Bool { hasLogConversion || hasLUT || hasGrade }

    /// 映射为照片编辑配方，仅启用色彩相关字段。
    func colorRecipe() -> EditRecipe {
        var recipe = EditRecipe()
        recipe.logProfile = logProfile
        recipe.logExposure = logExposure
        recipe.logTemperature = logTemperature
        recipe.logTint = logTint
        recipe.logStrength = logStrength
        recipe.lutID = lutID
        recipe.lutIntensity = lutIntensity
        recipe.exposure = exposure
        recipe.contrast = contrast
        recipe.saturation = saturation
        recipe.vibrance = vibrance
        recipe.temperature = temperature
        recipe.tint = tint
        recipe.highlights = highlights
        recipe.shadows = shadows
        return recipe
    }

    func apply(to image: CIImage) -> CIImage {
        let recipe = colorRecipe()
        guard !recipe.isIdentity else { return image }
        return recipe.apply(to: image, faces: [])
    }

    func clamped(duration: Double) -> VideoEditRecipe {
        var copy = self
        let total = max(duration, 0.3)
        copy.exposure = min(max(exposure, -2), 2)
        copy.contrast = min(max(contrast, 0.5), 1.5)
        copy.saturation = min(max(saturation, 0), 2)
        copy.vibrance = min(max(vibrance, -1), 1)
        copy.temperature = min(max(temperature, 4000), 9000)
        copy.tint = min(max(tint, -1), 1)
        copy.highlights = min(max(highlights, -1), 1)
        copy.shadows = min(max(shadows, -1), 1)
        copy.logExposure = min(max(logExposure, -3), 3)
        copy.logTemperature = min(max(logTemperature, 4000), 10000)
        copy.logTint = min(max(logTint, -1), 1)
        copy.logStrength = min(max(logStrength, 0), 1)
        copy.lutIntensity = min(max(lutIntensity, 0), 1)
        copy.speed = min(max(speed, Self.speedRange.lowerBound), Self.speedRange.upperBound)

        let minimumSpan = min(0.3, total)
        copy.trimStart = min(max(trimStart, 0), max(total - minimumSpan, 0))
        if let trimEnd {
            copy.trimEnd = min(max(trimEnd, copy.trimStart + minimumSpan), total)
        } else {
            copy.trimEnd = total
        }
        return copy
    }

    /// 返回合法的源时间范围（起点, 终点）。
    func resolvedTrimRange(duration: Double) -> (start: Double, end: Double) {
        let clampedRecipe = clamped(duration: duration)
        let start = clampedRecipe.trimStart
        let end = clampedRecipe.trimEnd ?? max(duration, start + 0.3)
        return (start, min(max(end, start + 0.1), max(duration, start + 0.1)))
    }

    /// 成片时长（秒）：源时间轴裁剪跨度按变速倍率折算。
    var trimmedDuration: Double {
        guard let trimEnd else { return 0 }
        return max(trimEnd - trimStart, 0) / max(speed, 0.01)
    }
}
extension LOGTool {
    func value(in recipe: VideoEditRecipe) -> Double {
        switch self {
        case .exposure: return recipe.logExposure
        case .temperature: return recipe.logTemperature
        case .tint: return recipe.logTint
        case .strength: return recipe.logStrength
        }
    }

    func set(_ value: Double, in recipe: inout VideoEditRecipe) {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        switch self {
        case .exposure: recipe.logExposure = clamped
        case .temperature: recipe.logTemperature = clamped
        case .tint: recipe.logTint = clamped
        case .strength: recipe.logStrength = clamped
        }
    }
}
