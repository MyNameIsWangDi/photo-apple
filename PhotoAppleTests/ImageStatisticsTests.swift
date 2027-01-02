import CoreGraphics
import Testing
@testable import PhotoApple

@MainActor
struct ImageStatisticsTests {
    private func makeGrayImage(value: UInt8, size: Int = 16) -> CGImage? {
        makeColorImage(red: value, green: value, blue: value, size: size)
    }

    private func makeColorImage(red: UInt8, green: UInt8, blue: UInt8, size: Int = 16) -> CGImage? {
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            pixels[index] = red
            pixels[index + 1] = green
            pixels[index + 2] = blue
            pixels[index + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        return pixels.withUnsafeMutableBytes { buffer -> CGImage? in
            guard let base = buffer.baseAddress,
                  let context = CGContext(
                    data: base,
                    width: size,
                    height: size,
                    bitsPerComponent: 8,
                    bytesPerRow: size * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return nil
            }
            return context.makeImage()
        }
    }

    @Test func analyzeMidGray() throws {
        let image = try #require(makeGrayImage(value: 128))
        let analysis = try #require(ImageStatistics.analyze(image))
        #expect(analysis.histogram.count == ImageStatistics.bucketCount)
        #expect(abs(analysis.averageLuma - 128.0 / 255.0) < 0.03)

        let peak = analysis.histogram.max() ?? 0
        #expect(abs(peak - 1.0) < 0.001)
        let peakBucket = analysis.histogram.firstIndex(of: peak) ?? -1
        #expect(peakBucket >= 28 && peakBucket <= 36)
    }

    @Test func analyzeSeparatesRGBHistograms() throws {
        let redImage = try #require(makeColorImage(red: 255, green: 0, blue: 0))
        let analysis = try #require(ImageStatistics.analyze(redImage))
        #expect(analysis.redHistogram.count == ImageStatistics.bucketCount)
        #expect(analysis.greenHistogram.count == ImageStatistics.bucketCount)
        #expect(analysis.blueHistogram.count == ImageStatistics.bucketCount)
        #expect(analysis.redHistogram.last == 1.0)
        #expect(analysis.greenHistogram.first == 1.0)
        #expect(analysis.blueHistogram.first == 1.0)
        // 红色纯色图的亮度直方图应落在低亮度区间而不是红色通道的高亮端。
        let lumaPeak = analysis.histogram.firstIndex(of: 1.0) ?? -1
        #expect(lumaPeak >= 0 && lumaPeak < ImageStatistics.bucketCount / 3)
    }

    @Test func analyzeBlackAndWhite() throws {
        let black = try #require(makeGrayImage(value: 0))
        let white = try #require(makeGrayImage(value: 255))
        let blackAnalysis = try #require(ImageStatistics.analyze(black))
        let whiteAnalysis = try #require(ImageStatistics.analyze(white))
        #expect(blackAnalysis.averageLuma < 0.02)
        #expect(whiteAnalysis.averageLuma > 0.97)
    }

    @Test func autoExposureDeltaBehavior() {
        #expect(abs(AutoEnhance.exposureDelta(forAverageLuma: AutoEnhance.targetLuma)) < 0.0001)
        #expect(AutoEnhance.exposureDelta(forAverageLuma: 0.2) > 0)
        #expect(AutoEnhance.exposureDelta(forAverageLuma: 0.85) < 0)
        #expect(AutoEnhance.exposureDelta(forAverageLuma: 0.0) <= 1.2)
        #expect(AutoEnhance.exposureDelta(forAverageLuma: 1.0) >= -1.2)
    }

    @Test func autoEnhanceRecipeForDarkAndBrightImages() {
        let dark = AutoEnhance.recipe(from: EditRecipe(), analysis: ImageAnalysis(averageLuma: 0.2, histogram: []))
        #expect(dark.exposure > 0)
        #expect(dark.contrast > 1.0)
        #expect(dark.vibrance > 0)
        #expect(dark.clarity > 0)
        #expect(dark.shadows > 0)
        #expect(dark.highlights == 0)
        #expect(!dark.isIdentity)

        let bright = AutoEnhance.recipe(from: EditRecipe(), analysis: ImageAnalysis(averageLuma: 0.8, histogram: []))
        #expect(bright.exposure < 0)
        #expect(bright.highlights < 0)
        #expect(bright.shadows == 0)
        #expect(!bright.isIdentity)
    }

    @Test func autoEnhanceRespectsClamping() {
        var extreme = EditRecipe()
        extreme.exposure = 1.9
        let boosted = AutoEnhance.recipe(from: extreme, analysis: ImageAnalysis(averageLuma: 0.05, histogram: []))
        #expect(boosted.exposure == 2.0)
    }
}