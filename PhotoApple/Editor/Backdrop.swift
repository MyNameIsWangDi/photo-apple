import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Foundation
import ImageIO
import Vision

/// V19：背景虚化 / 纯色换底样式。
nonisolated enum BackdropStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case blur
    case studio
    case white
    case cream
    case blue
    case rose

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "无"
        case .blur: return "虚化"
        case .studio: return "影棚"
        case .white: return "纯白"
        case .cream: return "奶油"
        case .blue: return "雾蓝"
        case .rose: return "暮粉"
        }
    }

    var subtitle: String {
        switch self {
        case .none: return "关闭背景效果"
        case .blur: return "保留主体，背景光学虚化"
        case .studio: return "深色影棚背景"
        case .white: return "干净纯白背景"
        case .cream: return "暖调奶油背景"
        case .blue: return "清透雾蓝背景"
        case .rose: return "柔和暮粉背景"
        }
    }

    /// 纯色换底颜色；虚化 / 关闭返回 nil。
    var solidComponents: (red: CGFloat, green: CGFloat, blue: CGFloat)? {
        switch self {
        case .none, .blur: return nil
        case .studio: return (0.070, 0.072, 0.080)
        case .white: return (0.965, 0.965, 0.955)
        case .cream: return (0.940, 0.890, 0.800)
        case .blue: return (0.745, 0.835, 0.905)
        case .rose: return (0.945, 0.800, 0.825)
        }
    }
}

/// 背景效果参数：随 EditRecipe 一起编码、撤销、拷贝与导出。
nonisolated struct BackdropSettings: Codable, Equatable, Sendable {
    var style: BackdropStyle = .none
    /// 背景虚化强度 0...1。
    var blur: Double = 0.72
    /// 主体边缘羽化 0...1。
    var feather: Double = 0.55

    init(style: BackdropStyle = .none, blur: Double = 0.72, feather: Double = 0.55) {
        self.style = style
        self.blur = blur
        self.feather = feather
    }

    private enum CodingKeys: String, CodingKey {
        case style, blur, feather
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        style = try container.decodeIfPresent(BackdropStyle.self, forKey: .style) ?? .none
        blur = try container.decodeIfPresent(Double.self, forKey: .blur) ?? 0.72
        feather = try container.decodeIfPresent(Double.self, forKey: .feather) ?? 0.55
    }

    var isEnabled: Bool { style != .none }
    var isIdentity: Bool { !isEnabled }

    func sanitized() -> BackdropSettings {
        var copy = self
        copy.blur = min(max(blur, 0), 1)
        copy.feather = min(max(feather, 0), 1)
        if style == .none {
            copy.blur = BackdropSettings().blur
            copy.feather = BackdropSettings().feather
        }
        return copy
    }
}

/// 本地 Vision 主体识别 + Core Image 背景合成。
nonisolated enum BackdropRenderer {
    /// 提取前景主体蒙版：优先使用多实例前景蒙版（人物 / 宠物 / 静物均可），失败时回退人像分割。
    /// 返回的蒙版与输入图像同尺寸、同坐标系，白色为主体、黑色为背景。
    static func subjectMask(for input: CIImage) -> CIImage? {
        let extent = input.extent
        guard extent.width > 15, extent.height > 15 else { return nil }
        let maxSide: CGFloat = 768
        let scale = min(1, maxSide / max(extent.width, extent.height))
        // 归一化到原点后按长边 768 缩小再做识别，兼顾速度与边缘精度。
        let normalized = input.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        let working = normalized.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let workingExtent = working.extent
        guard workingExtent.width > 15, workingExtent.height > 15 else { return nil }
        let handler = VNImageRequestHandler(ciImage: working, orientation: .up, options: [:])

        if let buffer = foregroundMaskBuffer(handler: handler),
           let raw = grayscaleImage(from: buffer),
           let mask = scaledMask(raw, to: extent) {
            return mask
        }
        if let buffer = personMaskBuffer(handler: handler),
           let raw = grayscaleImage(from: buffer),
           let mask = scaledMask(raw, to: extent) {
            return mask
        }
        return nil
    }

    /// 把 Vision 输出的像素缓冲显式转成单通道灰度蒙版。
    /// Vision 蒙版可能是「单通道亮度」也可能是「透明通道携带蒙版」，直接交给 CIBlendWithMask 容易整张变黑；
    /// 这里先渲染成 RGBA 位图，自动挑选有变化的通道，再重建 8-bit 灰度图（白色=主体、黑色=背景）。
    private static func grayscaleImage(from buffer: CVPixelBuffer) -> CIImage? {
        let source = CIImage(cvPixelBuffer: buffer)
        let extent = source.extent
        let width = Int(extent.width.rounded())
        let height = Int(extent.height.rounded())
        guard width > 1, height > 1 else { return nil }
        let ciContext = CIContext(options: nil)
        guard let cgImage = ciContext.createCGImage(source, from: extent) else { return nil }

        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let bitmapContext = CGContext(
                data: &rgba,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        bitmapContext.interpolationQuality = .none
        bitmapContext.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var rgbMin: UInt8 = 255
        var rgbMax: UInt8 = 0
        var alphaMin: UInt8 = 255
        var alphaMax: UInt8 = 0
        for index in stride(from: 0, to: rgba.count, by: 4) {
            let luminance = max(rgba[index], rgba[index + 1], rgba[index + 2])
            rgbMin = min(rgbMin, luminance)
            rgbMax = max(rgbMax, luminance)
            let alpha = rgba[index + 3]
            alphaMin = min(alphaMin, alpha)
            alphaMax = max(alphaMax, alpha)
        }
        let rgbRange = Int(rgbMax) - Int(rgbMin)
        let alphaRange = Int(alphaMax) - Int(alphaMin)
        let useAlpha = alphaRange > rgbRange

        var pixels = [UInt8](repeating: 0, count: width * height)
        var peak: UInt8 = 0
        for pixel in 0..<(width * height) {
            let index = pixel * 4
            let value = useAlpha ? rgba[index + 3] : max(rgba[index], rgba[index + 1], rgba[index + 2])
            pixels[pixel] = value
            peak = max(peak, value)
        }
        #if DEBUG
        print("[Backdrop] mask \(width)x\(height) rgbRange=\(rgbRange) alphaRange=\(alphaRange) useAlpha=\(useAlpha) peak=\(peak)")
        #endif
        // 全黑蒙版（例如主体识别为空）直接视为无效，交给下一个识别器或提示未识别。
        guard peak > 12 else { return nil }

        let data = Data(pixels)
        guard let provider = CGDataProvider(data: data as CFData),
              let grayImage = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: 0),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else {
            return nil
        }
        return CIImage(cgImage: grayImage)
    }

    private static func foregroundMaskBuffer(handler: VNImageRequestHandler) -> CVPixelBuffer? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([request])
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else { return nil }
            return try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
        } catch {
            return nil
        }
    }

    private static func personMaskBuffer(handler: VNImageRequestHandler) -> CVPixelBuffer? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        do {
            try handler.perform([request])
            return request.results?.first?.pixelBuffer
        } catch {
            return nil
        }
    }

    private static func scaledMask(_ mask: CIImage, to extent: CGRect) -> CIImage? {
        let maskExtent = mask.extent
        guard maskExtent.width > 1, maskExtent.height > 1 else { return nil }
        let scaled = mask
            .transformed(by: CGAffineTransform(translationX: -maskExtent.minX, y: -maskExtent.minY))
            .transformed(by: CGAffineTransform(
                scaleX: extent.width / maskExtent.width,
                y: extent.height / maskExtent.height
            ))
        return scaled
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
            .cropped(to: extent)
    }

    /// 按设置把主体保留、背景虚化或替换为纯色；蒙版尺寸与图像不一致时会自动缩放对齐。
    static func apply(_ settings: BackdropSettings, to image: CIImage, mask: CIImage?) -> CIImage {
        let config = settings.sanitized()
        guard config.isEnabled, let rawMask = mask else { return image }
        let extent = image.extent
        guard extent.width > 1, extent.height > 1 else { return image }
        let shortEdge = min(extent.width, extent.height)

        let background: CIImage
        switch config.style {
        case .none:
            return image
        case .blur:
            let sigma = max(1, shortEdge * (0.008 + 0.045 * config.blur))
            let blurred = image.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: extent)
            background = blurred.applyingFilter(
                "CIColorControls",
                parameters: [kCIInputBrightnessKey: -0.05 * config.blur]
            )
        default:
            guard let components = config.style.solidComponents else { return image }
            let color = CIColor(red: components.red, green: components.green, blue: components.blue, alpha: 1)
            background = CIImage(color: color).cropped(to: extent)
        }

        var maskImage = rawMask
        let maskExtent = maskImage.extent
        guard maskExtent.width > 1, maskExtent.height > 1 else { return image }
        let needsResize = abs(maskExtent.width - extent.width) > 0.5
            || abs(maskExtent.height - extent.height) > 0.5
            || maskExtent.origin != extent.origin
        if needsResize {
            maskImage = maskImage
                .transformed(by: CGAffineTransform(translationX: -maskExtent.minX, y: -maskExtent.minY))
                .transformed(by: CGAffineTransform(
                    scaleX: extent.width / maskExtent.width,
                    y: extent.height / maskExtent.height
                ))
                .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
        }
        maskImage = maskImage.cropped(to: extent)

        let featherSigma = shortEdge * (0.0008 + 0.03 * config.feather)
        if featherSigma > 0.4 {
            maskImage = maskImage
                .clampedToExtent()
                .applyingGaussianBlur(sigma: featherSigma)
                .cropped(to: extent)
        }

        let blend = CIFilter.blendWithMask()
        blend.inputImage = image
        blend.backgroundImage = background
        blend.maskImage = maskImage
        return blend.outputImage?.cropped(to: extent) ?? image
    }
}
