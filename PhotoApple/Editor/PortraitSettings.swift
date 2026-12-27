@preconcurrency import CoreImage
@preconcurrency import CoreImage.CIFilterBuiltins
@preconcurrency import Vision
import CoreGraphics
import Foundation

/// 口红色号。
nonisolated enum LipColor: String, CaseIterable, Identifiable, Codable, Sendable {
    case rose
    case coral
    case red
    case berry
    case nude

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rose: return "豆沙"
        case .coral: return "珊瑚"
        case .red: return "正红"
        case .berry: return "莓果"
        case .nude: return "裸色"
        }
    }

    var ciColor: CIColor {
        switch self {
        case .rose: return CIColor(red: 0.74, green: 0.27, blue: 0.32, alpha: 1)
        case .coral: return CIColor(red: 0.92, green: 0.40, blue: 0.32, alpha: 1)
        case .red: return CIColor(red: 0.80, green: 0.12, blue: 0.16, alpha: 1)
        case .berry: return CIColor(red: 0.56, green: 0.13, blue: 0.36, alpha: 1)
        case .nude: return CIColor(red: 0.78, green: 0.48, blue: 0.42, alpha: 1)
        }
    }
}

/// 人像基础精修参数：磨皮、美白、祛痘、肤色、五官微调、美妆与面部立体光影。
nonisolated struct PortraitSettings: Codable, Equatable, Sendable {
    /// 磨皮 0...1
    var smooth: Double = 0
    /// 美白 0...1
    var whiten: Double = 0
    /// 祛痘 0...1
    var blemish: Double = 0
    /// 肤色：-1 冷调 / +1 暖调
    var skinTone: Double = 0
    /// 瘦脸 0...1
    var faceSlim: Double = 0
    /// 大眼 0...1
    var eyeSize: Double = 0
    /// 鼻翼 0...1
    var noseSlim: Double = 0
    /// 下颌线 0...1
    var jawline: Double = 0
    /// 口红强度 0...1
    var lipTint: Double = 0
    /// 口红色号
    var lipColor: LipColor = .rose
    /// 腮红 0...1
    var blush: Double = 0
    /// 面部立体光影 0...1
    var contour: Double = 0

    var isIdentity: Bool {
        smooth == 0
            && whiten == 0
            && blemish == 0
            && skinTone == 0
            && faceSlim == 0
            && eyeSize == 0
            && noseSlim == 0
            && jawline == 0
            && lipTint == 0
            && blush == 0
            && contour == 0
    }

    /// 一键美颜：自然、保留肌理的轻度组合。
    static let oneTapBeauty = PortraitSettings(
        smooth: 0.38,
        whiten: 0.26,
        blemish: 0.30,
        skinTone: 0.10,
        faceSlim: 0.14,
        eyeSize: 0.16,
        noseSlim: 0.08,
        jawline: 0.12,
        blush: 0.08,
        contour: 0.20
    )

    /// 精致妆容：更明显的轮廓与气色，适合单人写真。
    static let refinedBeauty = PortraitSettings(
        smooth: 0.46,
        whiten: 0.34,
        blemish: 0.42,
        skinTone: 0.08,
        faceSlim: 0.24,
        eyeSize: 0.26,
        noseSlim: 0.14,
        jawline: 0.22,
        lipTint: 0.24,
        lipColor: .rose,
        blush: 0.16,
        contour: 0.30
    )

    /// 清透氧气感：提亮肤色、保留肌理，适合日常与逆光。
    static let clearBeauty = PortraitSettings(
        smooth: 0.28,
        whiten: 0.40,
        blemish: 0.26,
        skinTone: -0.04,
        faceSlim: 0.10,
        eyeSize: 0.14,
        noseSlim: 0.06,
        jawline: 0.08,
        lipTint: 0.0,
        blush: 0.04,
        contour: 0.14
    )

    func clamped() -> PortraitSettings {
        PortraitSettings(
            smooth: min(max(smooth, 0), 1),
            whiten: min(max(whiten, 0), 1),
            blemish: min(max(blemish, 0), 1),
            skinTone: min(max(skinTone, -1), 1),
            faceSlim: min(max(faceSlim, 0), 1),
            eyeSize: min(max(eyeSize, 0), 1),
            noseSlim: min(max(noseSlim, 0), 1),
            jawline: min(max(jawline, 0), 1),
            lipTint: min(max(lipTint, 0), 1),
            lipColor: lipColor,
            blush: min(max(blush, 0), 1),
            contour: min(max(contour, 0), 1)
        )
    }
}

/// 一键美颜的三种预设强度。
nonisolated enum PortraitPresetKind: String, CaseIterable, Identifiable, Sendable {
    case natural
    case refined
    case clear

    var id: String { rawValue }

    var title: String {
        switch self {
        case .natural: return "自然"
        case .refined: return "精致"
        case .clear: return "清透"
        }
    }

    var subtitle: String {
        switch self {
        case .natural: return "保留肌理"
        case .refined: return "立体妆容"
        case .clear: return "提亮气色"
        }
    }

    var symbol: String {
        switch self {
        case .natural: return "leaf.fill"
        case .refined: return "sparkles"
        case .clear: return "sun.max.fill"
        }
    }

    var settings: PortraitSettings {
        switch self {
        case .natural: return .oneTapBeauty
        case .refined: return .refinedBeauty
        case .clear: return .clearBeauty
        }
    }
}

/// 归一化（0...1，原点左下）的人脸几何信息，由 Vision 在预览图上检测一次，可用于预览与全尺寸导出。
nonisolated struct FaceGeometry: Equatable, Sendable {
    let boundingBox: CGRect
    let leftEye: CGPoint?
    let rightEye: CGPoint?
    let nose: CGPoint?
    let chin: CGPoint?
    /// 外唇轮廓点（归一化 0...1，原点左下），用于口红上色。
    let outerLips: [CGPoint]

    init(
        boundingBox: CGRect,
        leftEye: CGPoint?,
        rightEye: CGPoint?,
        nose: CGPoint?,
        chin: CGPoint?,
        outerLips: [CGPoint] = []
    ) {
        self.boundingBox = boundingBox
        self.leftEye = leftEye
        self.rightEye = rightEye
        self.nose = nose
        self.chin = chin
        self.outerLips = outerLips
    }
}

/// 人脸关键点检测。
nonisolated enum FaceDetector {
    /// 最多处理的人脸数量，兼顾合照与预览性能。
    static let maxFaceCount = 4

    static func detect(in cgImage: CGImage) -> FaceGeometry? {
        detectAll(in: cgImage).first
    }

    /// 检测画面中所有人脸（按面积从大到小），供合照美颜逐一处理。
    static func detectAll(in cgImage: CGImage) -> [FaceGeometry] {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        guard let results = request.results, !results.isEmpty else { return [] }
        let sorted = results.sorted { lhs, rhs in
            lhs.boundingBox.width * lhs.boundingBox.height > rhs.boundingBox.width * rhs.boundingBox.height
        }
        return sorted.prefix(maxFaceCount).compactMap { geometry(from: $0) }
    }

    private static func geometry(from face: VNFaceObservation) -> FaceGeometry? {
        let box = face.boundingBox
        guard box.width > 0.02, box.height > 0.02 else { return nil }

        func map(_ point: CGPoint) -> CGPoint {
            let nx = box.minX + point.x * box.width
            let ny = box.minY + point.y * box.height
            return CGPoint(x: min(max(nx, 0), 1), y: min(max(ny, 0), 1))
        }

        func center(of region: VNFaceLandmarkRegion2D?) -> CGPoint? {
            guard let region, region.pointCount > 0 else { return nil }
            let points = region.normalizedPoints
            guard !points.isEmpty else { return nil }
            var sumX: CGFloat = 0
            var sumY: CGFloat = 0
            for point in points {
                sumX += CGFloat(point.x)
                sumY += CGFloat(point.y)
            }
            let n = CGFloat(points.count)
            return map(CGPoint(x: sumX / n, y: sumY / n))
        }

        let landmarks = face.landmarks
        let leftEye = center(of: landmarks?.leftEye) ?? center(of: landmarks?.leftPupil)
        let rightEye = center(of: landmarks?.rightEye) ?? center(of: landmarks?.rightPupil)
        let nose = center(of: landmarks?.nose)
            ?? CGPoint(x: box.midX, y: box.minY + box.height * 0.46)
        let chin = CGPoint(x: box.midX, y: box.minY)
        let lips = (landmarks?.outerLips?.normalizedPoints ?? []).map { map(CGPoint(x: CGFloat($0.x), y: CGFloat($0.y))) }
        return FaceGeometry(
            boundingBox: box,
            leftEye: leftEye,
            rightEye: rightEye,
            nose: nose,
            chin: chin,
            outerLips: lips
        )
    }
}

/// 人像精修渲染：基于 Core Image 的局部皮肤蒙版、柔化、提亮与面部液化。
nonisolated enum PortraitProcessor {
    private static let cubeDimension = 32

    /// 32³ 颜色立方体：把肤色像素映射为灰度权重，避免把头发、眉毛和背景一起磨皮/美白。
    private static let skinCubeData: Data = {
        let dim = cubeDimension
        var values = [Float]()
        values.reserveCapacity(dim * dim * dim * 4)
        for bIndex in 0..<dim {
            let b = Float(bIndex) / Float(dim - 1)
            for gIndex in 0..<dim {
                let g = Float(gIndex) / Float(dim - 1)
                for rIndex in 0..<dim {
                    let r = Float(rIndex) / Float(dim - 1)
                    let weight = skinWeight(r: r, g: g, b: b)
                    values.append(weight)
                    values.append(weight)
                    values.append(weight)
                    values.append(1)
                }
            }
        }
        return values.withUnsafeBytes { Data($0) }
    }()

    static func apply(_ portrait: PortraitSettings, to input: CIImage, face: FaceGeometry?) -> CIImage {
        apply(portrait, to: input, faces: face.map { [$0] } ?? [])
    }

    /// 支持多张人脸（合照）的人像精修：逐脸应用几何、肤质与美妆，避免互相覆盖。
    static func apply(_ portrait: PortraitSettings, to input: CIImage, faces: [FaceGeometry]) -> CIImage {
        guard !portrait.isIdentity, !faces.isEmpty else { return input }
        let extent = input.extent
        guard extent.width > 1, extent.height > 1 else { return input }

        var image = input
        for face in faces {
            image = applySingle(portrait, to: image, face: face, extent: extent)
        }
        return image.cropped(to: extent)
    }

    private static func applySingle(
        _ portrait: PortraitSettings,
        to input: CIImage,
        face: FaceGeometry,
        extent: CGRect
    ) -> CIImage {
        var image = applyGeometry(portrait, to: input, face: face, extent: extent)
        guard let faceMask = makeFaceMask(face: face, extent: extent) else {
            return image.cropped(to: extent)
        }
        let skinMask = makeSkinMask(image: image, faceMask: faceMask, extent: extent) ?? faceMask
        let faceRect = pixelRect(face.boundingBox, extent: extent)
        let faceWidth = max(1, faceRect.width)

        image = applySmoothing(portrait, to: image, mask: skinMask, faceWidth: faceWidth, extent: extent)
        image = applyWhitening(portrait, to: image, mask: skinMask, extent: extent)
        image = applySkinTone(portrait, to: image, mask: skinMask, extent: extent)
        image = applyBlush(portrait, to: image, faceMask: faceMask, faceRect: faceRect, extent: extent)
        image = applyLipTint(portrait, to: image, face: face, extent: extent)
        image = applyContour(portrait, to: image, faceMask: faceMask, faceRect: faceRect, extent: extent)
        return image.cropped(to: extent)
    }

    // MARK: - Geometry

    private static func applyGeometry(
        _ portrait: PortraitSettings,
        to input: CIImage,
        face: FaceGeometry,
        extent: CGRect
    ) -> CIImage {
        var image = input
        let faceRect = pixelRect(face.boundingBox, extent: extent)
        let faceWidth = max(1, faceRect.width)

        if portrait.eyeSize > 0.001 {
            for eye in [face.leftEye, face.rightEye].compactMap({ $0 }) {
                let centerPoint = pixelPoint(eye, extent: extent)
                image = bump(
                    image,
                    center: centerPoint,
                    radius: max(8, faceWidth * 0.115),
                    scale: CGFloat(portrait.eyeSize) * 0.32,
                    extent: extent
                )
            }
        }

        if portrait.faceSlim > 0.001 {
            let amount = CGFloat(portrait.faceSlim)
            let leftCheek = CGPoint(
                x: faceRect.minX + faceRect.width * 0.10,
                y: faceRect.minY + faceRect.height * 0.42
            )
            let rightCheek = CGPoint(
                x: faceRect.maxX - faceRect.width * 0.10,
                y: faceRect.minY + faceRect.height * 0.42
            )
            let radius = faceWidth * 0.36
            image = pinch(image, center: leftCheek, radius: radius, scale: amount * 0.20, extent: extent)
            image = pinch(image, center: rightCheek, radius: radius, scale: amount * 0.20, extent: extent)

            let leftJaw = CGPoint(
                x: faceRect.minX + faceRect.width * 0.20,
                y: faceRect.minY + faceRect.height * 0.18
            )
            let rightJaw = CGPoint(
                x: faceRect.maxX - faceRect.width * 0.20,
                y: faceRect.minY + faceRect.height * 0.18
            )
            let jawRadius = faceWidth * 0.24
            image = pinch(image, center: leftJaw, radius: jawRadius, scale: amount * 0.14, extent: extent)
            image = pinch(image, center: rightJaw, radius: jawRadius, scale: amount * 0.14, extent: extent)
        }

        if portrait.noseSlim > 0.001, let nose = face.nose {
            let centerPoint = pixelPoint(nose, extent: extent)
            image = pinch(
                image,
                center: centerPoint,
                radius: max(6, faceWidth * 0.12),
                scale: CGFloat(portrait.noseSlim) * 0.18,
                extent: extent
            )
        }

        if portrait.jawline > 0.001 {
            let amount = CGFloat(portrait.jawline)
            let leftJaw = CGPoint(
                x: faceRect.minX + faceRect.width * 0.25,
                y: faceRect.minY + faceRect.height * 0.12
            )
            let rightJaw = CGPoint(
                x: faceRect.maxX - faceRect.width * 0.25,
                y: faceRect.minY + faceRect.height * 0.12
            )
            let radius = faceWidth * 0.20
            image = pinch(image, center: leftJaw, radius: radius, scale: amount * 0.16, extent: extent)
            image = pinch(image, center: rightJaw, radius: radius, scale: amount * 0.16, extent: extent)
        }
        return image
    }

    private static func bump(_ image: CIImage, center: CGPoint, radius: CGFloat, scale: CGFloat, extent: CGRect) -> CIImage {
        let filter = CIFilter.bumpDistortion()
        filter.inputImage = image
        filter.center = center
        filter.radius = Float(max(1, radius))
        filter.scale = Float(scale)
        return filter.outputImage?.cropped(to: extent) ?? image
    }

    private static func pinch(_ image: CIImage, center: CGPoint, radius: CGFloat, scale: CGFloat, extent: CGRect) -> CIImage {
        let filter = CIFilter.pinchDistortion()
        filter.inputImage = image
        filter.center = center
        filter.radius = Float(max(1, radius))
        filter.scale = Float(scale)
        return filter.outputImage?.cropped(to: extent) ?? image
    }

    // MARK: - Skin operations

    private static func applySmoothing(
        _ portrait: PortraitSettings,
        to input: CIImage,
        mask: CIImage,
        faceWidth: CGFloat,
        extent: CGRect
    ) -> CIImage {
        var image = input

        if portrait.smooth > 0.001 {
            let radius = max(1.5, faceWidth * (0.006 + CGFloat(portrait.smooth) * 0.022))
            let blurred = gaussianBlur(image, radius: radius, extent: extent)
            let weighted = scaledMask(mask, intensity: portrait.smooth * 0.86, extent: extent)
            image = blend(blurred, over: image, mask: weighted, extent: extent)
        }

        if portrait.blemish > 0.001 {
            let cleaned = median(image, extent: extent)
            let radius = max(1, faceWidth * (0.006 + CGFloat(portrait.blemish) * 0.010))
            let softened = gaussianBlur(cleaned, radius: radius, extent: extent)
            let weighted = scaledMask(mask, intensity: portrait.blemish * 0.74, extent: extent)
            image = blend(softened, over: image, mask: weighted, extent: extent)
        }
        return image
    }

    private static func applyWhitening(
        _ portrait: PortraitSettings,
        to input: CIImage,
        mask: CIImage,
        extent: CGRect
    ) -> CIImage {
        guard portrait.whiten > 0.001 else { return input }
        let controls = CIFilter.colorControls()
        controls.inputImage = input
        controls.brightness = Float(portrait.whiten * 0.085)
        controls.saturation = Float(1.0 - portrait.whiten * 0.06)
        controls.contrast = Float(1.0 + portrait.whiten * 0.02)
        guard let brightened = controls.outputImage?.cropped(to: extent) else { return input }
        let weighted = scaledMask(mask, intensity: portrait.whiten * 0.9, extent: extent)
        return blend(brightened, over: input, mask: weighted, extent: extent)
    }

    private static func applySkinTone(
        _ portrait: PortraitSettings,
        to input: CIImage,
        mask: CIImage,
        extent: CGRect
    ) -> CIImage {
        guard abs(portrait.skinTone) > 0.001 else { return input }
        let filter = CIFilter.temperatureAndTint()
        filter.inputImage = input
        filter.neutral = CIVector(x: 6500, y: 0)
        filter.targetNeutral = CIVector(x: CGFloat(6500 + portrait.skinTone * 1100), y: 0)
        guard let toned = filter.outputImage?.cropped(to: extent) else { return input }
        let weighted = scaledMask(mask, intensity: min(1, abs(portrait.skinTone) * 0.85), extent: extent)
        return blend(toned, over: input, mask: weighted, extent: extent)
    }

    // MARK: - Makeup

    private static func applyBlush(
        _ portrait: PortraitSettings,
        to input: CIImage,
        faceMask: CIImage,
        faceRect: CGRect,
        extent: CGRect
    ) -> CIImage {
        guard portrait.blush > 0.001 else { return input }
        let strength = CGFloat(min(max(portrait.blush, 0), 1))
        var image = input
        for centerX in [faceRect.minX + faceRect.width * 0.28, faceRect.maxX - faceRect.width * 0.28] {
            let gradient = CIFilter.radialGradient()
            gradient.center = CGPoint(x: centerX, y: faceRect.minY + faceRect.height * 0.40)
            gradient.radius0 = 0
            gradient.radius1 = Float(max(2, faceRect.width * 0.26))
            gradient.color0 = CIColor(red: 1.0, green: 0.34, blue: 0.42, alpha: 0.32 * strength)
            gradient.color1 = CIColor(red: 1.0, green: 0.34, blue: 0.42, alpha: 0)
            guard let blushLayer = gradient.outputImage?.cropped(to: extent) else { continue }
            let composite = CIFilter.sourceOverCompositing()
            composite.inputImage = blushLayer
            composite.backgroundImage = image
            guard let composited = composite.outputImage?.cropped(to: extent) else { continue }
            let weightedFace = scaledMask(faceMask, intensity: min(1, Double(strength) * 1.4), extent: extent)
            image = blend(composited, over: image, mask: weightedFace, extent: extent)
        }
        return image
    }

    private static func applyLipTint(
        _ portrait: PortraitSettings,
        to input: CIImage,
        face: FaceGeometry,
        extent: CGRect
    ) -> CIImage {
        guard portrait.lipTint > 0.001, let lipsMask = makeLipsMask(face: face, extent: extent) else {
            return input
        }
        let overlay = CIImage(color: portrait.lipColor.ciColor).cropped(to: extent)
        let weighted = scaledMask(lipsMask, intensity: min(1, portrait.lipTint * 0.58), extent: extent)
        return blend(overlay, over: input, mask: weighted, extent: extent)
    }

    private static func makeLipsMask(face: FaceGeometry, extent: CGRect) -> CIImage? {
        let points = face.outerLips
        guard points.count >= 3 else { return nil }
        let width = Int(extent.width.rounded())
        let height = Int(extent.height.rounded())
        guard width > 0, height > 0 else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }

        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        context.translateBy(x: -extent.minX, y: -extent.minY)
        context.setFillColor(gray: 1, alpha: 1)
        let path = CGMutablePath()
        for (index, point) in points.enumerated() {
            let pixel = pixelPoint(point, extent: extent)
            if index == 0 {
                path.move(to: pixel)
            } else {
                path.addLine(to: pixel)
            }
        }
        path.closeSubpath()
        context.addPath(path)
        context.fillPath()

        guard let maskImage = context.makeImage() else { return nil }
        let rawMask = CIImage(cgImage: maskImage)
        let faceWidth = max(1, pixelRect(face.boundingBox, extent: extent).width)
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = rawMask
        blur.radius = Float(max(1, faceWidth * 0.006))
        return blur.outputImage?.cropped(to: extent) ?? rawMask.cropped(to: extent)
    }

    private static func applyContour(
        _ portrait: PortraitSettings,
        to input: CIImage,
        faceMask: CIImage,
        faceRect: CGRect,
        extent: CGRect
    ) -> CIImage {
        guard portrait.contour > 0.001 else { return input }
        let strength = CGFloat(portrait.contour)
        var image = input

        // 面部局部清晰度，让五官轮廓更立体。
        let unsharp = CIFilter.unsharpMask()
        unsharp.inputImage = image
        unsharp.radius = Float(max(2, faceRect.width * 0.045))
        unsharp.intensity = Float(0.55 * strength)
        if let detailed = unsharp.outputImage?.cropped(to: extent) {
            let detailMask = scaledMask(faceMask, intensity: 0.55, extent: extent)
            image = blend(detailed, over: image, mask: detailMask, extent: extent)
        }

        // 面部上方高光（额头、鼻梁方向）。
        let highlight = CIFilter.radialGradient()
        highlight.center = CGPoint(
            x: faceRect.midX - faceRect.width * 0.05,
            y: faceRect.midY + faceRect.height * 0.12
        )
        highlight.radius0 = 0
        highlight.radius1 = Float(max(1, faceRect.width * 0.62))
        highlight.color0 = CIColor(red: 1, green: 0.96, blue: 0.90, alpha: 0.20 * strength)
        highlight.color1 = CIColor(red: 1, green: 0.96, blue: 0.90, alpha: 0)
        if let glow = highlight.outputImage?.cropped(to: extent) {
            let composite = CIFilter.sourceOverCompositing()
            composite.inputImage = glow
            composite.backgroundImage = image
            if let lit = composite.outputImage?.cropped(to: extent) {
                image = blend(lit, over: image, mask: faceMask, extent: extent)
            }
        }

        // 脸颊两侧柔和压暗，增加轮廓感。
        let shadow = CIFilter.radialGradient()
        shadow.center = CGPoint(x: faceRect.midX, y: faceRect.midY)
        shadow.radius0 = Float(max(1, faceRect.width * 0.34))
        shadow.radius1 = Float(max(2, faceRect.width * 0.72))
        shadow.color0 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
        shadow.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0.16 * strength)
        if let shade = shadow.outputImage?.cropped(to: extent) {
            let composite = CIFilter.sourceOverCompositing()
            composite.inputImage = shade
            composite.backgroundImage = image
            if let shaded = composite.outputImage?.cropped(to: extent) {
                image = blend(shaded, over: image, mask: faceMask, extent: extent)
            }
        }
        return image
    }

    // MARK: - Masks & helpers

    private static func makeFaceMask(face: FaceGeometry, extent: CGRect) -> CIImage? {
        let box = pixelRect(face.boundingBox, extent: extent)
        let center = CGPoint(x: box.midX, y: box.midY + box.height * 0.04)
        let radiusX = max(1, box.width * 0.60)
        let radiusY = max(1, box.height * 0.64)

        let gradient = CIFilter.radialGradient()
        gradient.center = CGPoint(x: 0, y: 0)
        gradient.radius0 = 0.68
        gradient.radius1 = 1.0
        gradient.color0 = CIColor(red: 1, green: 1, blue: 1, alpha: 1)
        gradient.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let gradientImage = gradient.outputImage else { return nil }
        let transform = CGAffineTransform(translationX: center.x, y: center.y)
            .scaledBy(x: radiusX, y: radiusY)
        return gradientImage.transformed(by: transform).cropped(to: extent)
    }

    private static func makeSkinMask(image: CIImage, faceMask: CIImage, extent: CGRect) -> CIImage? {
        let cube = CIFilter.colorCube()
        cube.inputImage = image
        cube.cubeDimension = Float(cubeDimension)
        cube.cubeData = skinCubeData
        guard let skinColors = cube.outputImage?.cropped(to: extent) else { return faceMask }
        let multiply = CIFilter.multiplyBlendMode()
        multiply.inputImage = skinColors
        multiply.backgroundImage = faceMask
        return multiply.outputImage?.cropped(to: extent) ?? faceMask
    }

    private static func scaledMask(_ mask: CIImage, intensity: Double, extent: CGRect) -> CIImage {
        let value = CGFloat(min(max(intensity, 0), 1))
        let filter = CIFilter.colorMatrix()
        filter.inputImage = mask
        filter.rVector = CIVector(x: value, y: 0, z: 0, w: 0)
        filter.gVector = CIVector(x: 0, y: value, z: 0, w: 0)
        filter.bVector = CIVector(x: 0, y: 0, z: value, w: 0)
        filter.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        filter.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        return filter.outputImage?.cropped(to: extent) ?? mask
    }

    private static func blend(_ foreground: CIImage, over background: CIImage, mask: CIImage, extent: CGRect) -> CIImage {
        let filter = CIFilter.blendWithMask()
        filter.inputImage = foreground
        filter.backgroundImage = background
        filter.maskImage = mask
        return filter.outputImage?.cropped(to: extent) ?? background
    }

    private static func gaussianBlur(_ image: CIImage, radius: CGFloat, extent: CGRect) -> CIImage {
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = image
        filter.radius = Float(max(0.5, radius))
        return filter.outputImage?.cropped(to: extent) ?? image
    }

    private static func median(_ image: CIImage, extent: CGRect) -> CIImage {
        guard let filter = CIFilter(name: "CIMedianFilter") else { return image }
        filter.setValue(image, forKey: kCIInputImageKey)
        return filter.outputImage?.cropped(to: extent) ?? image
    }

    private static func pixelRect(_ normalized: CGRect, extent: CGRect) -> CGRect {
        CGRect(
            x: extent.minX + normalized.minX * extent.width,
            y: extent.minY + normalized.minY * extent.height,
            width: max(1, normalized.width * extent.width),
            height: max(1, normalized.height * extent.height)
        )
    }

    private static func pixelPoint(_ normalized: CGPoint, extent: CGRect) -> CGPoint {
        CGPoint(
            x: extent.minX + normalized.x * extent.width,
            y: extent.minY + normalized.y * extent.height
        )
    }

    private static func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        guard edge1 > edge0 else { return x >= edge1 ? 1 : 0 }
        let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private static func skinWeight(r: Float, g: Float, b: Float) -> Float {
        let luma = 0.299 * r + 0.587 * g + 0.114 * b
        // YCbCr（居中到 -0.5...0.5）皮肤色域。
        let cb = -0.168736 * r - 0.331264 * g + 0.5 * b
        let cr = 0.5 * r - 0.418688 * g - 0.081312 * b
        let cbWeight = smoothstep(-0.24, -0.18, cb) * (1 - smoothstep(-0.02, 0.05, cb))
        let crWeight = smoothstep(0.005, 0.035, cr) * (1 - smoothstep(0.145, 0.20, cr))
        let lumaWeight = smoothstep(0.10, 0.22, luma) * (1 - smoothstep(0.90, 0.98, luma))
        let chromaWeight = smoothstep(0.02, 0.08, r - b)
        return min(max(cbWeight * crWeight * lumaWeight * chromaWeight, 0), 1)
    }
}