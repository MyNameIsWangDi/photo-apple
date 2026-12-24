import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UIKit

/// 可调参数列表，同时负责每个参数的取值范围、默认值与显示格式。
nonisolated enum EditTool: String, CaseIterable, Identifiable, Sendable {
    case exposure
    case contrast
    case saturation
    case vibrance
    case temperature
    case highlights
    case shadows
    case clarity
    case sharpness
    case vignette
    case grain

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exposure: return "曝光"
        case .contrast: return "对比度"
        case .saturation: return "饱和度"
        case .vibrance: return "自然饱和"
        case .temperature: return "色温"
        case .highlights: return "高光"
        case .shadows: return "阴影"
        case .clarity: return "清晰度"
        case .sharpness: return "锐化"
        case .vignette: return "暗角"
        case .grain: return "颗粒"
        }
    }

    var symbol: String {
        switch self {
        case .exposure: return "sun.max.fill"
        case .contrast: return "circle.lefthalf.filled"
        case .saturation: return "drop.fill"
        case .vibrance: return "paintpalette.fill"
        case .temperature: return "thermometer.medium"
        case .highlights: return "sun.haze.fill"
        case .shadows: return "moon.fill"
        case .clarity: return "wand.and.rays"
        case .sharpness: return "sparkles"
        case .vignette: return "camera.filters"
        case .grain: return "aqi.medium"
        }
    }

    var range: ClosedRange<Double> {
        switch self {
        case .exposure: return -2.0...2.0
        case .contrast: return 0.5...1.5
        case .saturation: return 0.0...2.0
        case .vibrance: return -1.0...1.0
        case .temperature: return 4000.0...9000.0
        case .highlights: return -1.0...1.0
        case .shadows: return -1.0...1.0
        case .clarity: return 0.0...1.0
        case .sharpness: return 0.0...1.0
        case .vignette: return 0.0...1.0
        case .grain: return 0.0...1.0
        }
    }

    func displayValue(_ value: Double) -> String {
        switch self {
        case .exposure:
            return String(format: "%+.2f EV", value)
        case .contrast, .saturation:
            return String(format: "%.2f", value)
        case .vibrance:
            return String(format: "%+.0f", value * 100)
        case .temperature:
            return "\(Int(value.rounded()))K"
        case .highlights, .shadows:
            return String(format: "%+.0f", value * 100)
        case .clarity, .sharpness, .vignette, .grain:
            return "\(Int((value * 100).rounded()))"
        }
    }
}

/// 裁剪比例预设（以画面中心为基准裁剪）。
nonisolated enum CropAspect: String, CaseIterable, Identifiable, Codable, Sendable {
    case original
    case square
    case portrait4x5
    case portrait3x4
    case landscape4x3
    case wide16x9

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "原始"
        case .square: return "1:1"
        case .portrait4x5: return "4:5"
        case .portrait3x4: return "3:4"
        case .landscape4x3: return "4:3"
        case .wide16x9: return "16:9"
        }
    }

    /// 宽 / 高；nil 表示保持当前比例。
    var ratio: CGFloat? {
        switch self {
        case .original: return nil
        case .square: return 1
        case .portrait4x5: return 4.0 / 5.0
        case .portrait3x4: return 3.0 / 4.0
        case .landscape4x3: return 4.0 / 3.0
        case .wide16x9: return 16.0 / 9.0
        }
    }
}

/// 水印边框样式。
nonisolated enum WatermarkFrameStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case white
    case black
    case polaroid
    case film

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "无"
        case .white: return "白边"
        case .black: return "黑边"
        case .polaroid: return "拍立得"
        case .film: return "胶片"
        }
    }

    var subtitle: String {
        switch self {
        case .none: return "不添加画框"
        case .white: return "画廊白边 · 居中签名"
        case .black: return "经典黑边 · 白字签名"
        case .polaroid: return "米白宽底 · 双行题字"
        case .film: return "窄边胶片 · 等宽编号"
        }
    }
}

/// 水印在画框底部的对齐方式。
nonisolated enum WatermarkAlignment: String, CaseIterable, Identifiable, Codable, Sendable {
    case left
    case center
    case right

    var id: String { rawValue }

    var title: String {
        switch self {
        case .left: return "居左"
        case .center: return "居中"
        case .right: return "居右"
        }
    }
}

/// 照片水印与画框参数，附加在编辑流程最后一步（滤镜与裁剪之后）。
nonisolated struct WatermarkSettings: Codable, Equatable, Sendable {
    var style: WatermarkFrameStyle = .none
    var text: String = "PhotoApple"
    var showDate: Bool = true
    var alignment: WatermarkAlignment = .center
    /// 边框粗细：相对照片短边的比例（0.03...0.12）。
    var borderWidth: Double = 0.06
    /// 水印字号：相对照片短边的比例（0.018...0.06）。
    var fontSize: Double = 0.032

    var isEnabled: Bool { style != .none }
}

/// 非破坏性编辑配方：只保存参数，原图始终保留。
nonisolated struct EditRecipe: Codable, Equatable, Sendable {
    var exposure: Double = 0        // EV, -2...2
    var contrast: Double = 1        // 0.5...1.5
    var saturation: Double = 1      // 0...2
    var vibrance: Double = 0        // -1...1
    var temperature: Double = 6500  // K, 4000...9000
    var highlights: Double = 0      // -1...1
    var shadows: Double = 0         // -1...1
    var clarity: Double = 0         // 0...1
    var sharpness: Double = 0       // 0...1
    var vignette: Double = 0        // 0...1
    var grain: Double = 0           // 0...1
    var cropAspect: CropAspect = .original
    var rotateQuarterTurns: Int = 0 // 0...3，顺时针 90° 的倍数
    var flipHorizontal: Bool = false
    var watermark = WatermarkSettings()

    /// 是否进行了裁剪、旋转或镜像。
    var hasCropOrRotation: Bool {
        cropAspect != .original || rotateQuarterTurns % 4 != 0 || flipHorizontal
    }

    /// 是否添加了水印边框。
    var hasWatermark: Bool { watermark.isEnabled }

    var isIdentity: Bool {
        exposure == 0
            && contrast == 1
            && saturation == 1
            && vibrance == 0
            && temperature == 6500
            && highlights == 0
            && shadows == 0
            && clarity == 0
            && sharpness == 0
            && vignette == 0
            && grain == 0
            && !hasCropOrRotation
            && !hasWatermark
    }

    func value(for tool: EditTool) -> Double {
        switch tool {
        case .exposure: return exposure
        case .contrast: return contrast
        case .saturation: return saturation
        case .vibrance: return vibrance
        case .temperature: return temperature
        case .highlights: return highlights
        case .shadows: return shadows
        case .clarity: return clarity
        case .sharpness: return sharpness
        case .vignette: return vignette
        case .grain: return grain
        }
    }

    mutating func set(_ value: Double, for tool: EditTool) {
        let clamped = min(max(value, tool.range.lowerBound), tool.range.upperBound)
        switch tool {
        case .exposure: exposure = clamped
        case .contrast: contrast = clamped
        case .saturation: saturation = clamped
        case .vibrance: vibrance = clamped
        case .temperature: temperature = clamped
        case .highlights: highlights = clamped
        case .shadows: shadows = clamped
        case .clarity: clarity = clamped
        case .sharpness: sharpness = clamped
        case .vignette: vignette = clamped
        case .grain: grain = clamped
        }
    }

    func neutralValue(for tool: EditTool) -> Double {
        switch tool {
        case .exposure: return 0
        case .contrast: return 1
        case .saturation: return 1
        case .vibrance: return 0
        case .temperature: return 6500
        case .highlights: return 0
        case .shadows: return 0
        case .clarity: return 0
        case .sharpness: return 0
        case .vignette: return 0
        case .grain: return 0
        }
    }

    /// 按固定顺序应用所有滤镜，保持输出尺寸与原图一致。
    func apply(to input: CIImage) -> CIImage {
        var image = input

        if highlights != 0 || shadows != 0 {
            let filter = CIFilter.highlightShadowAdjust()
            filter.inputImage = image
            // highlightAmount: 1.0 为不调整，越小越高光压暗、越大越高光提亮
            filter.highlightAmount = Float(1.0 + highlights)
            filter.shadowAmount = Float(shadows)
            if let output = filter.outputImage {
                image = output
            }
        }

        if exposure != 0 {
            let filter = CIFilter.exposureAdjust()
            filter.inputImage = image
            filter.ev = Float(exposure)
            if let output = filter.outputImage {
                image = output
            }
        }

        if contrast != 1 || saturation != 1 {
            let filter = CIFilter.colorControls()
            filter.inputImage = image
            filter.contrast = Float(contrast)
            filter.saturation = Float(saturation)
            if let output = filter.outputImage {
                image = output
            }
        }

        if vibrance != 0 {
            let filter = CIFilter.vibrance()
            filter.inputImage = image
            filter.amount = Float(vibrance)
            if let output = filter.outputImage {
                image = output
            }
        }

        if temperature != 6500 {
            let filter = CIFilter.temperatureAndTint()
            filter.inputImage = image
            filter.neutral = CIVector(x: 6500, y: 0)
            filter.targetNeutral = CIVector(x: CGFloat(temperature), y: 0)
            if let output = filter.outputImage {
                image = output
            }
        }

        // 清晰度：大半径、低强度反锐化，增强中间调局部对比
        if clarity > 0 {
            let filter = CIFilter.unsharpMask()
            filter.inputImage = image
            filter.radius = 14
            filter.intensity = Float(clarity * 0.85)
            if let output = filter.outputImage {
                image = output
            }
        }

        if sharpness > 0 {
            let filter = CIFilter.sharpenLuminance()
            filter.inputImage = image
            filter.sharpness = Float(sharpness)
            if let output = filter.outputImage {
                image = output
            }
        }

        if vignette > 0 {
            let filter = CIFilter.vignette()
            filter.inputImage = image
            filter.intensity = Float(vignette)
            filter.radius = 1.5
            if let output = filter.outputImage {
                image = output
            }
        }

        // 颗粒：以中性灰为中心的单色噪声叠加，强度由噪声对比度控制
        if grain > 0 {
            let extent = input.extent
            if let noise = CIFilter.randomGenerator().outputImage?.cropped(to: extent) {
                let mono = CIFilter.colorControls()
                mono.inputImage = noise
                mono.saturation = 0
                mono.contrast = Float(0.25 + grain * 1.1)
                mono.brightness = 0
                if let grainLayer = mono.outputImage {
                    let overlay = CIFilter.overlayBlendMode()
                    overlay.inputImage = grainLayer
                    overlay.backgroundImage = image
                    if let output = overlay.outputImage {
                        image = output
                    }
                }
            }
        }

        image = image.cropped(to: input.extent)

        // 水平镜像
        if flipHorizontal {
            image = image.oriented(.upMirrored)
        }

        // 顺时针旋转 90° 的倍数
        switch ((rotateQuarterTurns % 4) + 4) % 4 {
        case 1:
            image = image.oriented(.right)
        case 2:
            image = image.oriented(.down)
        case 3:
            image = image.oriented(.left)
        default:
            break
        }

        // 按比例中心裁剪
        if let ratio = cropAspect.ratio {
            let extent = image.extent
            guard extent.width > 0, extent.height > 0 else { return image }
            var cropWidth = extent.width
            var cropHeight = extent.height
            if extent.width / extent.height > ratio {
                cropWidth = extent.height * ratio
            } else {
                cropHeight = extent.width / ratio
            }
            cropWidth = max(1, floor(cropWidth))
            cropHeight = max(1, floor(cropHeight))
            let originX = (extent.minX + (extent.width - cropWidth) / 2).rounded(.down)
            let originY = (extent.minY + (extent.height - cropHeight) / 2).rounded(.down)
            let cropRect = CGRect(x: originX, y: originY, width: cropWidth, height: cropHeight)
            image = image.cropped(to: cropRect)
        }

        return image
    }
}