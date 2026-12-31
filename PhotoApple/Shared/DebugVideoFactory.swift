#if DEBUG
@preconcurrency import AVFoundation
import CoreGraphics
import CoreText
import CoreVideo
import Foundation

/// 仅 DEBUG / 截图与 UI 测试使用：在设备端生成一段 3 秒竖屏「LOG 风格」动态渐变视频，
/// 写入系统相册后即可完整走查预览、视频 LOG 还原、LUT、裁剪与导出。
nonisolated enum DebugVideoFactory {
    static func writeSampleVideo() -> URL? {
        let width = 540
        let height = 960
        let fps: Int32 = 30
        let duration = 3.0
        let frameCount = Int(Double(fps) * duration)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("photoapple-sample-log.mp4")
        try? FileManager.default.removeItem(at: output)

        guard let writer = try? AVAssetWriter(outputURL: output, fileType: .mp4) else { return nil }
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false
        let bufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: bufferAttributes
        )
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else {
            writer.cancelWriting()
            return nil
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        for frame in 0..<frameCount {
            // 模拟器高负载时编码器可能短暂未就绪；最多等 10 秒，避免样张视频被截短成几帧。
            var waited = 0
            while !input.isReadyForMoreMediaData && waited < 2000 {
                Thread.sleep(forTimeInterval: 0.005)
                waited += 1
            }
            guard input.isReadyForMoreMediaData else { break }

            var pixelBuffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer) == kCVReturnSuccess,
                  let buffer = pixelBuffer else { continue }

            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer),
               let context = CGContext(
                   data: base,
                   width: width,
                   height: height,
                   bitsPerComponent: 8,
                   bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                   space: colorSpace,
                   bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
               ) {
                drawFrame(
                    context,
                    width: CGFloat(width),
                    height: CGFloat(height),
                    time: Double(frame) / Double(fps),
                    total: duration
                )
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])

            let presentationTime = CMTime(value: CMTimeValue(frame), timescale: fps)
            if !adaptor.append(buffer, withPresentationTime: presentationTime) {
                break
            }
        }

        input.markAsFinished()
        let semaphore = DispatchSemaphore(value: 0)
        writer.finishWriting { semaphore.signal() }
        semaphore.wait()
        guard writer.status == .completed else { return nil }
        return output
    }

    private static func drawFrame(_ ctx: CGContext, width w: CGFloat, height h: CGFloat, time: Double, total: Double) {
        let progress = CGFloat(min(max(time / total, 0), 1))
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        // 低反差天空渐变（模拟 Log 灰平素材）
        let skyColors = [
            CGColor(red: 0.20, green: 0.24, blue: 0.27, alpha: 1),
            CGColor(red: 0.45, green: 0.38, blue: 0.33, alpha: 1)
        ] as CFArray
        if let sky = CGGradient(colorsSpace: colorSpace, colors: skyColors, locations: [0, 1]) {
            ctx.drawLinearGradient(
                sky,
                start: CGPoint(x: 0, y: h),
                end: CGPoint(x: 0, y: h * 0.34),
                options: []
            )
        }

        // 缓慢横移的柔和光斑，让画面有可感知的运动
        let sunX = w * (0.24 + 0.52 * progress)
        let sunY = h * 0.66
        let glowColors = [
            CGColor(red: 0.93, green: 0.82, blue: 0.65, alpha: 0.88),
            CGColor(red: 0.82, green: 0.66, blue: 0.48, alpha: 0.0)
        ] as CFArray
        if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0, 1]) {
            ctx.drawRadialGradient(
                glow,
                startCenter: CGPoint(x: sunX, y: sunY),
                startRadius: 4,
                endCenter: CGPoint(x: sunX, y: sunY),
                endRadius: 205,
                options: []
            )
        }

        // 远山剪影：两层低饱和剪影
        func fillHills(baseY: CGFloat, amplitude: CGFloat, color: CGColor, phase: CGFloat) {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: baseY))
            let steps = 32
            for index in 0...steps {
                let x = w * CGFloat(index) / CGFloat(steps)
                let angle = CGFloat(index) / CGFloat(steps) * .pi * 2 + phase
                let y = baseY + sin(angle) * amplitude + sin(angle * 2.3 + 0.8) * amplitude * 0.35
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addLine(to: CGPoint(x: w, y: 0))
            path.addLine(to: CGPoint(x: 0, y: 0))
            path.closeSubpath()
            ctx.addPath(path)
            ctx.setFillColor(color)
            ctx.fillPath()
        }
        fillHills(baseY: h * 0.43, amplitude: 58, color: CGColor(red: 0.19, green: 0.23, blue: 0.25, alpha: 1), phase: 0.6)
        fillHills(baseY: h * 0.33, amplitude: 40, color: CGColor(red: 0.12, green: 0.16, blue: 0.18, alpha: 1), phase: 2.1)

        // 水面反光带
        let water = CGRect(x: 0, y: 0, width: w, height: h * 0.30)
        ctx.setFillColor(CGColor(red: 0.10, green: 0.15, blue: 0.17, alpha: 1))
        ctx.fill(water)
        let streakWidth = max(w * 0.10, 24)
        let streak = CGRect(
            x: sunX - streakWidth / 2 + sin(progress * .pi * 2) * 14,
            y: h * 0.08,
            width: streakWidth,
            height: h * 0.20
        )
        ctx.setFillColor(CGColor(red: 0.86, green: 0.74, blue: 0.56, alpha: 0.24))
        ctx.fillEllipse(in: streak)

        // 低对比文字标识
        drawText(ctx, text: "PHOTOAPPLE", at: CGPoint(x: 44, y: 142), size: 44, alpha: 0.78)
        drawText(ctx, text: "LOG SAMPLE · 3.0s", at: CGPoint(x: 46, y: 112), size: 20, alpha: 0.55)
    }

    private static func drawText(_ ctx: CGContext, text: String, at point: CGPoint, size: CGFloat, alpha: CGFloat) {
        let font: CTFont = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: CGColor(red: 0.96, green: 0.94, blue: 0.90, alpha: alpha)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        ctx.textMatrix = .identity
        ctx.textPosition = point
        CTLineDraw(line, ctx)
    }
}
#endif
