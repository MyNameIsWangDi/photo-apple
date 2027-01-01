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
        let renderContext = CIContext(options: nil)
        let handler: VNImageRequestHandler
        if let workingCG = renderContext.createCGImage(working, from: workingExtent) {
            handler = VNImageRequestHandler(cgImage: workingCG, orientation: .up, options: [:])
        } else {
            handler = VNImageRequestHandler(ciImage: working, orientation: .up, options: [:])
        }

        var bestMask: CIImage?
        var bestStrength = 0
        var bestSource = "none"
        // 人像分割稳定可靠，先作为基线；前景实例蒙版对宠物 / 静物更通用，信号更强时覆盖。
        if let buffer = personMaskBuffer(handler: handler),
           let converted = grayscaleImage(from: buffer),
           let mask = scaledMask(converted.image, to: extent) {
            bestMask = mask
            bestStrength = converted.strength
            bestSource = "person"
        }
        if let buffer = foregroundMaskBuffer(handler: handler),
           let converted = grayscaleImage(from: buffer),
           let mask = scaledMask(converted.image, to: extent),
           converted.strength > bestStrength {
            bestMask = mask
            bestStrength = converted.strength
            bestSource = "foreground"
        }
        // Vision 置信度极低（例如模拟器或逆光 / 遮挡导致分割失败）时：
        // 检测到人脸则退回首屏级椭圆形人像蒙版，避免把整张图都当成背景虚化；无人脸则明确返回空。
        if bestStrength <= 24 {
            if let fallback = faceFallbackMask(for: working, targetExtent: extent) {
                bestMask = fallback
                bestStrength = 255
                bestSource = "faceFallback"
            } else {
                bestMask = nil
                bestStrength = 0
                bestSource = "none"
            }
        }
        #if DEBUG
        print("[Backdrop] subjectMask source=\(bestSource) strength=\(bestStrength)")
        #endif
        return bestMask
    }

    /// 低置信度兜底：基于人脸检测画一个覆盖头部到上身的柔边椭圆蒙版（白=主体，黑=背景）。
    private static func faceFallbackMask(for working: CIImage, targetExtent: CGRect) -> CIImage? {
        let workingExtent = working.extent
        guard workingExtent.width > 15, workingExtent.height > 15 else { return nil }
        let context = CIContext(options: nil)
        let detector = CIDetector(
            ofType: CIDetectorTypeFace,
            context: context,
            options: [CIDetectorAccuracy: CIDetectorAccuracyLow]
        )
        guard let faces = detector?.features(in: working),
              let face = faces.max(by: { ($0.bounds.width * $0.bounds.height) < ($1.bounds.width * $1.bounds.height) }) else {
            return nil
        }
        let bounds = face.bounds
        guard bounds.width > 1, bounds.height > 1 else { return nil }
        let nx = (bounds.midX - workingExtent.minX) / workingExtent.width
        let ny = (bounds.midY - workingExtent.minY) / workingExtent.height
        let nw = bounds.width / workingExtent.width
        let nh = bounds.height / workingExtent.height

        let width = Int(targetExtent.width.rounded())
        let height = Int(targetExtent.height.rounded())
        guard width > 15, height > 15 else { return nil }

        // 以脸部为中心向下扩展，覆盖头发、肩膀与上半身。
        let centerX = (nx + targetExtent.minX / targetExtent.width) * CGFloat(width)
        let centerY = (ny + targetExtent.minY / targetExtent.height) * CGFloat(height) - nh * CGFloat(height) * 0.9
        let rx = max(CGFloat(width) * 0.34, nw * CGFloat(width) * 1.5)
        let ry = max(CGFloat(height) * 0.40, nh * CGFloat(height) * 2.4)
        let clampedX = min(max(centerX, 0), CGFloat(width))
        let clampedY = min(max(centerY, 0), CGFloat(height))

        guard let colorSpace = CGColorSpaceCreateDeviceGray(),
              let bitmap = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
              ) else {
            return nil
        }
        bitmap.setFillColor(gray: 0, alpha: 1)
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let colors = [
            CGColor(gray: 1, alpha: 1),
            CGColor(gray: 1, alpha: 1),
            CGColor(gray: 0, alpha: 1)
        ] as CFArray
        guard let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 0.66, 1]) else {
            return nil
        }
        bitmap.saveGState()
        bitmap.translateBy(x: clampedX, y: clampedY)
        bitmap.scaleBy(x: rx, y: ry)
        bitmap.drawRadialGradient(
            gradient,
            startCenter: .zero,
            startRadius: 0,
            endCenter: .zero,
            endRadius: 1,
            options: [.drawsAfterEndLocation]
        )
        bitmap.restoreGState()
        guard let cgMask = bitmap.makeImage() else { return nil }
        var image = CIImage(cgImage: cgMask)
        if targetExtent.minX != 0 || targetExtent.minY != 0 {
            image = image.transformed(by: CGAffineTransform(translationX: targetExtent.minX, y: targetExtent.minY))
        }
        return image.cropped(to: targetExtent)
    }

    /// 把 Vision 输出的像素缓冲显式转成单通道灰度蒙版。
    /// 同时尝试直接按像素格式读取、以及经 Core Image 渲染后按通道抽取，
    /// 取信号最强的结果并归一化到 0...255，避免蒙版过暗或通道错位导致整张图被虚化。
    private static func grayscaleImage(from buffer: CVPixelBuffer) -> (image: CIImage, strength: Int)? {
        var bestPixels: [UInt8]?
        var bestWidth = 0
        var bestHeight = 0
        var bestStrength = 0
        var bestKind = "none"

        if let raw = rawMaskPixels(from: buffer) {
            bestPixels = raw.pixels
            bestWidth = raw.width
            bestHeight = raw.height
            bestStrength = raw.peak
            bestKind = "raw"
        }
        if let rendered = renderedMaskPixels(from: buffer) {
            if rendered.strength > bestStrength {
                bestPixels = rendered.pixels
                bestWidth = rendered.width
                bestHeight = rendered.height
                bestStrength = rendered.strength
                bestKind = "render"
            }
        }
        guard let pixels = bestPixels, bestWidth > 1, bestHeight > 1, bestStrength > 12 else { return nil }

        var normalized = pixels
        if bestStrength < 255 {
            let scale = 255.0 / Double(bestStrength)
            for index in normalized.indices {
                normalized[index] = UInt8(min(255, (Double(normalized[index]) * scale).rounded()))
            }
        }
        #if DEBUG
        print("[Backdrop] mask kind=\(bestKind) \(bestWidth)x\(bestHeight) strength=\(bestStrength)")
        #endif

        let data = Data(normalized)
        guard let provider = CGDataProvider(data: data as CFData),
              let grayImage = CGImage(
                width: bestWidth,
                height: bestHeight,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: bestWidth,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: 0),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else {
            return nil
        }
        return (CIImage(cgImage: grayImage), bestStrength)
    }

    /// 直接按 CVPixelBuffer 的像素格式读取灰度值（OneComponent8 / 32Float / 16Half）。
    private static func rawMaskPixels(from buffer: CVPixelBuffer) -> (pixels: [UInt8], width: Int, height: Int, peak: Int)? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let format = CVPixelBufferGetPixelFormatType(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        guard width > 1, height > 1, bytesPerRow > 0, let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }

        var pixels = [UInt8](repeating: 0, count: width * height)
        var peak = 0
        switch format {
        case kCVPixelFormatType_OneComponent8:
            for y in 0..<height {
                let row = base.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
                for x in 0..<width {
                    let value = Int(row[x])
                    pixels[y * width + x] = UInt8(value)
                    peak = max(peak, value)
                }
            }
        case kCVPixelFormatType_OneComponent32Float:
            for y in 0..<height {
                let row = base.advanced(by: y * bytesPerRow).assumingMemoryBound(to: Float32.self)
                for x in 0..<width {
                    let clamped = min(max(row[x], 0), 1)
                    let value = Int((clamped * 255).rounded())
                    pixels[y * width + x] = UInt8(value)
                    peak = max(peak, value)
                }
            }
        case kCVPixelFormatType_OneComponent16Half:
            for y in 0..<height {
                let row = base.advanced(by: y * bytesPerRow).assumingMemoryBound(to: Float16.self)
                for x in 0..<width {
                    let clamped = min(max(Float(row[x]), 0), 1)
                    let value = Int((clamped * 255).rounded())
                    pixels[y * width + x] = UInt8(value)
                    peak = max(peak, value)
                }
            }
        default:
            return nil
        }
        return (pixels, width, height, peak)
    }

    /// 经 Core Image 渲染成 RGBA 位图后，自动挑选亮度或透明通道重建蒙版。
    private static func renderedMaskPixels(from buffer: CVPixelBuffer) -> (pixels: [UInt8], width: Int, height: Int, strength: Int)? {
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
        var peak = 0
        for pixel in 0..<(width * height) {
            let index = pixel * 4
            let value = useAlpha ? rgba[index + 3] : max(rgba[index], rgba[index + 1], rgba[index + 2])
            pixels[pixel] = value
            peak = max(peak, Int(value))
        }
        #if DEBUG
        print("[Backdrop] render rgbRange=\(rgbRange) alphaRange=\(alphaRange) useAlpha=\(useAlpha) peak=\(peak)")
        #endif
        return (pixels, width, height, peak)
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
