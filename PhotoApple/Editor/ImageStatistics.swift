import CoreGraphics
import Foundation

/// 一张图片的影调统计：平均亮度、64 级亮度直方图与 RGB 三通道直方图（各自归一化到 0…1）。
nonisolated struct ImageAnalysis: Equatable, Sendable {
    let averageLuma: Double
    let histogram: [Double]
    let redHistogram: [Double]
    let greenHistogram: [Double]
    let blueHistogram: [Double]

    init(
        averageLuma: Double,
        histogram: [Double],
        redHistogram: [Double] = [],
        greenHistogram: [Double] = [],
        blueHistogram: [Double] = []
    ) {
        self.averageLuma = averageLuma
        self.histogram = histogram
        self.redHistogram = redHistogram
        self.greenHistogram = greenHistogram
        self.blueHistogram = blueHistogram
    }
}

nonisolated enum ImageStatistics {
    static let bucketCount = 64

    /// 将图片下采样到 64×64 的 RGBA8 缓冲区后统计亮度与 RGB 三通道分布。
    static func analyze(_ cgImage: CGImage) -> ImageAnalysis? {
        let side = 64
        let bytesPerRow = side * 4
        var pixels = [UInt8](repeating: 0, count: side * side * 4)

        let created: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress,
                  let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                    data: base,
                    width: side,
                    height: side,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            context.interpolationQuality = .low
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard created else { return nil }

        var counts = [Int](repeating: 0, count: bucketCount)
        var redCounts = [Int](repeating: 0, count: bucketCount)
        var greenCounts = [Int](repeating: 0, count: bucketCount)
        var blueCounts = [Int](repeating: 0, count: bucketCount)
        var lumaSum = 0.0
        let total = side * side

        func bucketIndex(_ value: Double) -> Int {
            min(bucketCount - 1, max(0, Int(value * Double(bucketCount))))
        }

        for index in stride(from: 0, to: pixels.count, by: 4) {
            let red = Double(pixels[index]) / 255.0
            let green = Double(pixels[index + 1]) / 255.0
            let blue = Double(pixels[index + 2]) / 255.0
            let luma = 0.2126 * red + 0.7152 * green + 0.0722 * blue
            lumaSum += luma
            counts[bucketIndex(luma)] += 1
            redCounts[bucketIndex(red)] += 1
            greenCounts[bucketIndex(green)] += 1
            blueCounts[bucketIndex(blue)] += 1
        }

        func normalized(_ values: [Int]) -> [Double] {
            let peak = Double(values.max() ?? 1)
            return values.map { peak > 0 ? Double($0) / peak : 0 }
        }

        return ImageAnalysis(
            averageLuma: lumaSum / Double(total),
            histogram: normalized(counts),
            redHistogram: normalized(redCounts),
            greenHistogram: normalized(greenCounts),
            blueHistogram: normalized(blueCounts)
        )
    }
}

/// 自动增强：根据原图平均亮度给出曝光补偿与基础影调，可在现有配方上叠加。
nonisolated enum AutoEnhance {
    static let targetLuma = 0.46

    static func exposureDelta(forAverageLuma luma: Double) -> Double {
        let clamped = min(max(luma, 0.03), 1.0)
        let delta = log2(targetLuma / clamped)
        return min(max(delta, -1.2), 1.2)
    }

    static func recipe(from current: EditRecipe, analysis: ImageAnalysis) -> EditRecipe {
        var adjusted = current
        let luma = analysis.averageLuma

        adjusted.exposure = min(max(current.exposure + exposureDelta(forAverageLuma: luma), -2.0), 2.0)
        adjusted.contrast = max(current.contrast, 1.06)
        adjusted.vibrance = max(current.vibrance, 0.18)
        adjusted.clarity = max(current.clarity, 0.18)

        if luma < 0.42 {
            adjusted.shadows = max(current.shadows, 0.28)
        }
        if luma > 0.55 {
            adjusted.highlights = min(current.highlights, -0.22)
        }
        return adjusted
    }
}