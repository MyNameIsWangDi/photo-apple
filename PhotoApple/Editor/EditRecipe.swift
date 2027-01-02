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
    case tint
    case highlights
    case shadows
    case clarity
    case glow
    case sharpness
    case noiseReduction
    case hue
    case vignette
    case grain
    case fade

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exposure: return "曝光"
        case .contrast: return "对比度"
        case .saturation: return "饱和度"
        case .vibrance: return "自然饱和"
        case .temperature: return "色温"
        case .tint: return "色调"
        case .highlights: return "高光"
        case .shadows: return "阴影"
        case .clarity: return "清晰度"
        case .glow: return "柔光"
        case .sharpness: return "锐化"
        case .noiseReduction: return "降噪"
        case .hue: return "色相"
        case .vignette: return "暗角"
        case .grain: return "颗粒"
        case .fade: return "褪色"
        }
    }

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
        case .clarity: return "wand.and.rays"
        case .glow: return "sun.max.circle.fill"
        case .sharpness: return "sparkles"
        case .noiseReduction: return "waveform"
        case .hue: return "paintbrush.pointed.fill"
        case .vignette: return "camera.filters"
        case .grain: return "aqi.medium"
        case .fade: return "square.on.square"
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
        case .clarity: return 0.0...1.0
        case .glow: return 0.0...1.0
        case .sharpness: return 0.0...1.0
        case .noiseReduction: return 0.0...1.0
        case .hue: return -180.0...180.0
        case .vignette: return 0.0...1.0
        case .grain: return 0.0...1.0
        case .fade: return 0.0...1.0
        }
    }

    func displayValue(_ value: Double) -> String {
        switch self {
        case .exposure:
            return String(format: "%+.2f EV", value)
        case .contrast, .saturation:
            return String(format: "%.2f", value)
        case .vibrance, .tint:
            return String(format: "%+.0f", value * 100)
        case .temperature:
            return "\(Int(value.rounded()))K"
        case .highlights, .shadows:
            return String(format: "%+.0f", value * 100)
        case .clarity, .glow, .sharpness, .noiseReduction, .vignette, .grain, .fade:
            return "\(Int((value * 100).rounded()))"
        case .hue:
            return String(format: "%+.0f°", value)
        }
    }
}

/// 裁剪比例预设（以画面中心为基准裁剪）。
nonisolated enum CropAspect: String, CaseIterable, Identifiable, Codable, Sendable {
    case original
    case square
    case portrait4x5
    case portrait3x4
    case portrait2x3
    case landscape4x3
    case landscape3x2
    case wide16x9
    case tall9x16

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "原始"
        case .square: return "1:1"
        case .portrait4x5: return "4:5"
        case .portrait3x4: return "3:4"
        case .portrait2x3: return "2:3"
        case .landscape4x3: return "4:3"
        case .landscape3x2: return "3:2"
        case .wide16x9: return "16:9"
        case .tall9x16: return "9:16"
        }
    }

    /// 宽 / 高；nil 表示保持当前比例。
    var ratio: CGFloat? {
        switch self {
        case .original: return nil
        case .square: return 1
        case .portrait4x5: return 4.0 / 5.0
        case .portrait3x4: return 3.0 / 4.0
        case .portrait2x3: return 2.0 / 3.0
        case .landscape4x3: return 4.0 / 3.0
        case .landscape3x2: return 3.0 / 2.0
        case .wide16x9: return 16.0 / 9.0
        case .tall9x16: return 9.0 / 16.0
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
    case magazine
    case ticket
    case festival

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "无"
        case .white: return "白边"
        case .black: return "黑边"
        case .polaroid: return "拍立得"
        case .film: return "胶片"
        case .magazine: return "杂志"
        case .ticket: return "票根"
        case .festival: return "节日"
        }
    }

    var subtitle: String {
        switch self {
        case .none: return "不添加画框"
        case .white: return "画廊白边 · 居中签名"
        case .black: return "经典黑边 · 白字签名"
        case .polaroid: return "米白宽底 · 双行题字"
        case .film: return "窄边胶片 · 等宽编号"
        case .magazine: return "杂志刊头 · 编辑式版面"
        case .ticket: return "电影票根 · 齿孔虚线"
        case .festival: return "节日红金 · 星光点缀"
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
    /// 副标题/地点 / 拍摄备注（可选）。
    var subtitle: String = ""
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
    var tint: Double = 0            // -1...1，负偏绿 / 正偏洋红
    var highlights: Double = 0      // -1...1
    var shadows: Double = 0         // -1...1
    var clarity: Double = 0         // 0...1
    var glow: Double = 0            // 0...1，柔光/高光溢出
    var sharpness: Double = 0       // 0...1
    var noiseReduction: Double = 0  // 0...1，亮度/色度降噪
    var hue: Double = 0             // 度，-180...180，色相旋转
    var vignette: Double = 0        // 0...1
    var grain: Double = 0           // 0...1
    var fade: Double = 0            // 0...1，胶片褪色/抬黑
    var curve = ToneCurveSettings() // V15：RGB 主曲线 + 红/绿/蓝分通道曲线
    var hsl = HSLSettings()         // V16：八通道分色（红/橙/黄/绿/青/蓝/紫/洋红）
    var local = LocalAdjustment()   // V18：局部调整（径向/线性渐变蒙版）
    var backdrop = BackdropSettings() // V19：背景虚化 / 纯色换底
    var cropAspect: CropAspect = .original
    var rotateQuarterTurns: Int = 0 // 0...3，顺时针 90° 的倍数
    var flipHorizontal: Bool = false
    var straighten: Double = 0      // 度，-15...15，自动裁切校正
    var perspective = PerspectiveSettings() // V17：垂直 / 水平透视校正
    var watermark = WatermarkSettings()
    var portrait = PortraitSettings()
    var overlays: [TextOverlay] = []
    // MARK: - V10 专业色彩：LUT 与视频/相机 LOG 还原

    /// 创意 LUT 标识（内置 `builtin.xxx` 或导入的 UUID 字符串），nil 表示不叠加创意 LUT。
    var lutID: String? = nil
    /// 创意 LUT 混合强度 0...1。
    var lutIntensity: Double = 1
    /// 输入 Log 曲线，nil 表示非 Log 素材。
    var logProfile: LogProfile? = nil
    /// LOG 还原前曝光补偿（EV），-3...3。
    var logExposure: Double = 0
    /// LOG 还原白平衡色温，4000...10000K。
    var logTemperature: Double = 6500
    /// LOG 还原色调，-1...1。
    var logTint: Double = 0
    /// LOG 还原强度 0...1。
    var logStrength: Double = 1

    init() {}

    private enum CodingKeys: String, CodingKey {
        case exposure, contrast, saturation, vibrance, temperature, tint
        case highlights, shadows, clarity, glow, sharpness, noiseReduction, hue, vignette, grain, fade
        case curve, hsl, local, backdrop
        case cropAspect, rotateQuarterTurns, flipHorizontal, straighten, perspective
        case watermark, portrait, overlays
        case lutID, lutIntensity, logProfile, logExposure, logTemperature, logTint, logStrength
    }

    /// 兼容 V9 及更早的剪贴板 / 配方 JSON：缺失的新字段按默认值解码。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        exposure = try container.decodeIfPresent(Double.self, forKey: .exposure) ?? 0
        contrast = try container.decodeIfPresent(Double.self, forKey: .contrast) ?? 1
        saturation = try container.decodeIfPresent(Double.self, forKey: .saturation) ?? 1
        vibrance = try container.decodeIfPresent(Double.self, forKey: .vibrance) ?? 0
        temperature = try container.decodeIfPresent(Double.self, forKey: .temperature) ?? 6500
        tint = try container.decodeIfPresent(Double.self, forKey: .tint) ?? 0
        highlights = try container.decodeIfPresent(Double.self, forKey: .highlights) ?? 0
        shadows = try container.decodeIfPresent(Double.self, forKey: .shadows) ?? 0
        clarity = try container.decodeIfPresent(Double.self, forKey: .clarity) ?? 0
        glow = try container.decodeIfPresent(Double.self, forKey: .glow) ?? 0
        sharpness = try container.decodeIfPresent(Double.self, forKey: .sharpness) ?? 0
        noiseReduction = try container.decodeIfPresent(Double.self, forKey: .noiseReduction) ?? 0
        hue = try container.decodeIfPresent(Double.self, forKey: .hue) ?? 0
        vignette = try container.decodeIfPresent(Double.self, forKey: .vignette) ?? 0
        grain = try container.decodeIfPresent(Double.self, forKey: .grain) ?? 0
        fade = try container.decodeIfPresent(Double.self, forKey: .fade) ?? 0
        curve = try container.decodeIfPresent(ToneCurveSettings.self, forKey: .curve) ?? ToneCurveSettings()
        hsl = try container.decodeIfPresent(HSLSettings.self, forKey: .hsl) ?? HSLSettings()
        local = try container.decodeIfPresent(LocalAdjustment.self, forKey: .local) ?? LocalAdjustment()
        backdrop = try container.decodeIfPresent(BackdropSettings.self, forKey: .backdrop) ?? BackdropSettings()
        cropAspect = try container.decodeIfPresent(CropAspect.self, forKey: .cropAspect) ?? .original
        rotateQuarterTurns = try container.decodeIfPresent(Int.self, forKey: .rotateQuarterTurns) ?? 0
        flipHorizontal = try container.decodeIfPresent(Bool.self, forKey: .flipHorizontal) ?? false
        straighten = try container.decodeIfPresent(Double.self, forKey: .straighten) ?? 0
        perspective = try container.decodeIfPresent(PerspectiveSettings.self, forKey: .perspective) ?? PerspectiveSettings()
        watermark = try container.decodeIfPresent(WatermarkSettings.self, forKey: .watermark) ?? WatermarkSettings()
        portrait = try container.decodeIfPresent(PortraitSettings.self, forKey: .portrait) ?? PortraitSettings()
        overlays = try container.decodeIfPresent([TextOverlay].self, forKey: .overlays) ?? []
        lutID = try container.decodeIfPresent(String.self, forKey: .lutID)
        lutIntensity = try container.decodeIfPresent(Double.self, forKey: .lutIntensity) ?? 1
        logProfile = try container.decodeIfPresent(LogProfile.self, forKey: .logProfile)
        logExposure = try container.decodeIfPresent(Double.self, forKey: .logExposure) ?? 0
        logTemperature = try container.decodeIfPresent(Double.self, forKey: .logTemperature) ?? 6500
        logTint = try container.decodeIfPresent(Double.self, forKey: .logTint) ?? 0
        logStrength = try container.decodeIfPresent(Double.self, forKey: .logStrength) ?? 1
    }

    /// 是否应用了创意 LUT。
    var hasLUT: Bool { lutID != nil && lutIntensity > 0.001 }

    /// 是否启用了 LOG 还原。
    var hasLogConversion: Bool { logProfile != nil && logStrength > 0.001 }

    /// 是否调整了曲线（主曲线或分通道曲线）。
    var hasCurve: Bool { !curve.isIdentity }

    /// 是否调整了分色（HSL）。
    var hasHSL: Bool { !hsl.isIdentity }

    /// 是否设置了局部调整（径向/线性渐变蒙版）。
    var hasLocalAdjustment: Bool { !local.isIdentity }

    /// 是否启用了背景虚化 / 换底。
    var hasBackdrop: Bool { backdrop.isEnabled }

    /// 是否使用了 LUT / LOG / 分色等专业色彩管线。
    var hasProColorLook: Bool { hasLUT || hasLogConversion || hasHSL }

    /// 是否进行了裁剪、旋转、镜像、拉直或透视校正。
    var hasCropOrRotation: Bool {
        cropAspect != .original
            || rotateQuarterTurns % 4 != 0
            || flipHorizontal
            || abs(straighten) > 0.01
            || perspective.isEnabled
    }

    /// 是否调整了透视校正。
    var hasPerspective: Bool { perspective.isEnabled }

    /// 是否添加了文字或贴纸。
    var hasOverlays: Bool { !overlays.isEmpty }

    /// 是否添加了水印边框。
    var hasWatermark: Bool { watermark.isEnabled }

    /// 实况逐帧渲染不会写入的效果：裁剪构图、背景、局部、颗粒、水印与文字叠层（保持动态画面稳定与画幅一致）。
    var hasLiveFrameUnsupportedFeatures: Bool {
        hasCropOrRotation || hasLocalAdjustment || hasBackdrop || grain > 0.001 || hasWatermark || hasOverlays
    }

    /// 是否进行了人像精修。
    var hasPortrait: Bool { !portrait.isIdentity }

    var isIdentity: Bool {
        exposure == 0
            && contrast == 1
            && saturation == 1
            && vibrance == 0
            && temperature == 6500
            && tint == 0
            && highlights == 0
            && shadows == 0
            && clarity == 0
            && glow == 0
            && sharpness == 0
            && noiseReduction == 0
            && hue == 0
            && vignette == 0
            && grain == 0
            && fade == 0
            && !hasCurve
            && !hasHSL
            && !hasLocalAdjustment
            && !hasBackdrop
            && !hasCropOrRotation
            && !hasWatermark
            && !hasPortrait
            && overlays.isEmpty
            && !hasLUT
            && !hasLogConversion
    }

    func value(for tool: EditTool) -> Double {
        switch tool {
        case .exposure: return exposure
        case .contrast: return contrast
        case .saturation: return saturation
        case .vibrance: return vibrance
        case .temperature: return temperature
        case .tint: return tint
        case .highlights: return highlights
        case .shadows: return shadows
        case .clarity: return clarity
        case .glow: return glow
        case .sharpness: return sharpness
        case .noiseReduction: return noiseReduction
        case .hue: return hue
        case .vignette: return vignette
        case .grain: return grain
        case .fade: return fade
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
        case .tint: tint = clamped
        case .highlights: highlights = clamped
        case .shadows: shadows = clamped
        case .clarity: clarity = clamped
        case .glow: glow = clamped
        case .sharpness: sharpness = clamped
        case .noiseReduction: noiseReduction = clamped
        case .hue: hue = clamped
        case .vignette: vignette = clamped
        case .grain: grain = clamped
        case .fade: fade = clamped
        }
    }

    func neutralValue(for tool: EditTool) -> Double {
        switch tool {
        case .exposure: return 0
        case .contrast: return 1
        case .saturation: return 1
        case .vibrance: return 0
        case .temperature: return 6500
        case .tint: return 0
        case .highlights: return 0
        case .shadows: return 0
        case .clarity: return 0
        case .glow: return 0
        case .sharpness: return 0
        case .noiseReduction: return 0
        case .hue: return 0
        case .vignette: return 0
        case .grain: return 0
        case .fade: return 0
        }
    }

    /// 以当前配方为底（保留裁剪、水印、人像），把风格预设的调色参数按强度混合进来。
    func applyingStyle(from style: EditRecipe, intensity: Double) -> EditRecipe {
        let t = min(max(intensity, 0), 1)
        var result = self
        result.exposure = style.exposure * t
        result.contrast = 1 + (style.contrast - 1) * t
        result.saturation = 1 + (style.saturation - 1) * t
        result.vibrance = style.vibrance * t
        result.temperature = 6500 + (style.temperature - 6500) * t
        result.tint = style.tint * t
        result.highlights = style.highlights * t
        result.shadows = style.shadows * t
        result.clarity = style.clarity * t
        result.glow = style.glow * t
        result.sharpness = style.sharpness * t
        result.noiseReduction = style.noiseReduction * t
        result.hue = style.hue * t
        result.vignette = style.vignette * t
        result.grain = style.grain * t
        result.fade = style.fade * t
        return result
    }

    /// 实况照片逐帧处理：保留调色、滤镜与人像，不更改构图且关闭随机颗粒，避免动态画面闪烁。
    func applyingLiveFrame(to input: CIImage, face: FaceGeometry?) -> CIImage {
        var live = self
        live.cropAspect = .original
        live.rotateQuarterTurns = 0
        live.flipHorizontal = false
        live.straighten = 0
        live.perspective = PerspectiveSettings()
        live.local = LocalAdjustment()
        live.backdrop = BackdropSettings()
        live.grain = 0
        live.watermark = WatermarkSettings()
        live.overlays = []
        return live.apply(to: input, face: face)
    }

    /// 按固定顺序应用所有滤镜，保持输出尺寸与原图一致。
    func apply(to input: CIImage) -> CIImage {
        apply(to: input, face: nil)
    }

    /// 带人脸几何信息的完整渲染：人像精修 -> 影调/色彩 -> 翻转/旋转/裁剪。
    func apply(to input: CIImage, face: FaceGeometry?) -> CIImage {
        apply(to: input, faces: face.map { [$0] } ?? [])
    }

    /// 支持多人脸（合照）的完整渲染。`backdropMask` 为背景虚化 / 换底使用的主体蒙版；未提供时跳过背景效果。
    func apply(to input: CIImage, faces: [FaceGeometry], backdropMask: CIImage? = nil) -> CIImage {
        var image = input
        if !portrait.isIdentity {
            image = PortraitProcessor.apply(portrait, to: image, faces: faces)
        }

        // V10：LOG 素材先还原到 Rec.709（Log 解码 → 曝光/白平衡 → 色域矩阵 → 高光压缩 → OETF）。
        if let profile = logProfile, logStrength > 0.001 {
            let payload = LUTStore.shared.logPayload(
                profile: profile,
                exposure: logExposure,
                temperature: logTemperature,
                tint: logTint,
                strength: logStrength
            )
            image = CubeRenderer.apply(payload, to: image)
        }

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

        if hue != 0 {
            let filter = CIFilter.hueAdjust()
            filter.inputImage = image
            filter.angle = Float(hue * .pi / 180)
            if let output = filter.outputImage {
                image = output.cropped(to: input.extent)
            }
        }

        if temperature != 6500 || tint != 0 {
            let filter = CIFilter.temperatureAndTint()
            filter.inputImage = image
            filter.neutral = CIVector(x: 6500, y: 0)
            filter.targetNeutral = CIVector(x: CGFloat(temperature), y: CGFloat(tint * 55))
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

        // 柔光：高光区域高斯扩散后以 Screen 模式叠加，营造空气感。
        if glow > 0 {
            let extent = input.extent
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = image
            blur.radius = Float(max(2, min(extent.width, extent.height) * 0.018))
            if let bloom = blur.outputImage?.cropped(to: extent) {
                let screen = CIFilter.screenBlendMode()
                screen.inputImage = bloom
                screen.backgroundImage = image
                if let lit = screen.outputImage?.cropped(to: extent) {
                    let strength = CGFloat(min(max(glow * 0.55, 0), 1))
                    let flatMask = CIImage(color: CIColor(red: strength, green: strength, blue: strength, alpha: 1))
                        .cropped(to: extent)
                    let blend = CIFilter.blendWithMask()
                    blend.inputImage = lit
                    blend.backgroundImage = image
                    blend.maskImage = flatMask
                    if let output = blend.outputImage {
                        image = output.cropped(to: extent)
                    }
                }
            }
        }

        // 降噪：CORES 图像降噪，先于锐化执行，避免把噪点一起锐化放大。
        if noiseReduction > 0 {
            let filter = CIFilter.noiseReduction()
            filter.inputImage = image
            filter.noiseLevel = Float(0.02 + noiseReduction * 0.08)
            filter.sharpness = Float(0.35 + noiseReduction * 0.25)
            if let output = filter.outputImage {
                image = output.cropped(to: input.extent)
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

        // 褪色：抬起暗部并轻压高光，模拟胶片/拍立得的低对比质感。
        if fade > 0 {
            let curve = CIFilter.toneCurve()
            curve.inputImage = image
            let amount = CGFloat(fade)
            curve.point0 = CGPoint(x: 0, y: 0.065 * amount)
            curve.point1 = CGPoint(x: 0.25, y: 0.25 + 0.025 * amount)
            curve.point2 = CGPoint(x: 0.5, y: 0.5)
            curve.point3 = CGPoint(x: 0.75, y: 0.75 - 0.015 * amount)
            curve.point4 = CGPoint(x: 1, y: 1 - 0.035 * amount)
            if let output = curve.outputImage {
                image = output
            }
        }

        // V15：曲线位于基础影调与褪色之后、创意 LUT 之前，支持导出 .cube。
        if hasCurve, let payload = LUTStore.shared.curvePayload(settings: curve) {
            image = CubeRenderer.apply(payload, to: image)
        }

        // V16：分色（HSL）位于曲线之后、创意 LUT 之前，与曲线一样支持导出 .cube。
        if hasHSL, let payload = LUTStore.shared.hslPayload(settings: hsl) {
            image = CubeRenderer.apply(payload, to: image)
        }

        // V10：创意 LUT 位于主调色之后、胶片颗粒等物理质感之前。
        if let lutID, lutIntensity > 0.001,
           let payload = LUTStore.shared.lutPayload(id: lutID, intensity: lutIntensity) {
            image = CubeRenderer.apply(payload, to: image)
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

        // V18：局部调整在翻转/旋转/裁剪之前按原图坐标施加蒙版，保证与画布预览一致。
        if hasLocalAdjustment {
            image = LocalAdjustmentRenderer.apply(local, to: image)
        }

        // V19：背景虚化 / 换底在构图变换前按主体蒙版合成，保证背景颜色纯净、主体边缘柔和。
        if hasBackdrop {
            image = BackdropRenderer.apply(backdrop, to: image, mask: backdropMask)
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

        // 拉直：CIFilter.straighten 会旋转并自动放大填满画幅，避免出现黑角
        if abs(straighten) > 0.01 {
            let filter = CIFilter.straighten()
            filter.inputImage = image
            filter.angle = Float(straighten * .pi / 180)
            if let output = filter.outputImage?.cropped(to: input.extent) {
                image = output
            }
        }

        // V17：透视校正位于拉直之后、比例裁剪之前，输出保持原画幅尺寸。
        if perspective.isEnabled {
            image = PerspectiveGeometry.corrected(image, settings: perspective)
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