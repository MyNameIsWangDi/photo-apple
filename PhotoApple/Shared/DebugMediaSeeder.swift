#if DEBUG
@preconcurrency import Photos
import UIKit

/// DEBUG 截图 / UI 测试辅助：在相册中写入一张真实人脸样张与三张渐变色卡，
/// 让「人像精修、滤镜、水印边框、拼图、预览」等流程无需手动导入素材即可在模拟器上真实走查。
@MainActor
enum DebugMediaSeeder {
    static let portraitDefaultsKey = "photoapple.debug.portraitAssetID"
    private static let seededDefaultsKey = "photoapple.debug.mediaSeeded"

    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["PHOTOAPPLE_SCREENSHOT_MODE"] == "1"
    }

    /// 返回是否实际写入了素材，调用方可在返回 true 时重新刷新图库。
    @discardableResult
    static func seedIfNeeded() async -> Bool {
        guard isEnabled else { return false }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return false }

        // 以持久化标记为准：只要头像样张仍在且上次已完整写入，就不再重复写入。
        if UserDefaults.standard.bool(forKey: seededDefaultsKey), portraitAsset() != nil {
            return false
        }

        guard let portraitData = portraitSampleData() else { return false }
        let gradientPayloads = gradientSamples().map { ImagePayload(image: $0) }
        let createdID = CreatedAssetBox()

        do {
            try await PHPhotoLibrary.shared().performChanges {
                let now = Date()
                for (index, payload) in gradientPayloads.enumerated() {
                    guard let image = payload.image else { continue }
                    let request = PHAssetChangeRequest.creationRequestForAsset(from: image)
                    request.creationDate = now.addingTimeInterval(Double(index - 10) * 60)
                }
                let portraitRequest = PHAssetCreationRequest.forAsset()
                portraitRequest.addResource(with: .photo, data: portraitData, options: nil)
                portraitRequest.creationDate = now
                createdID.localIdentifier = portraitRequest.placeholderForCreatedAsset?.localIdentifier
            }
            if let identifier = createdID.localIdentifier {
                UserDefaults.standard.set(identifier, forKey: portraitDefaultsKey)
            }
            await waitForAssets(minimum: 4)
            if createdID.localIdentifier != nil {
                UserDefaults.standard.set(true, forKey: seededDefaultsKey)
            }
            return true
        } catch {
            // 调试素材写入失败不影响正常使用
            return false
        }
    }

    /// 截图优先使用带人脸的样张，方便验证人像精修与滤镜/水印效果。
    static func portraitAsset() -> PHAsset? {
        guard let identifier = UserDefaults.standard.string(forKey: portraitDefaultsKey),
              !identifier.isEmpty else { return nil }
        return PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject
    }

    private static func waitForAssets(minimum: Int) async {
        for _ in 0..<10 {
            if PHAsset.fetchAssets(with: .image, options: nil).count >= minimum { return }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    private static func portraitSampleData() -> Data? {
        guard let url = Bundle.main.url(forResource: "SamplePortrait", withExtension: "jpg") else { return nil }
        return try? Data(contentsOf: url)
    }

    private static func gradientSamples() -> [UIImage] {
        let palette: [(UIColor, UIColor)] = [
            (UIColor(red: 0.98, green: 0.62, blue: 0.45, alpha: 1), UIColor(red: 0.55, green: 0.30, blue: 0.72, alpha: 1)),
            (UIColor(red: 0.24, green: 0.62, blue: 0.88, alpha: 1), UIColor(red: 0.08, green: 0.22, blue: 0.45, alpha: 1)),
            (UIColor(red: 0.96, green: 0.84, blue: 0.42, alpha: 1), UIColor(red: 0.72, green: 0.32, blue: 0.22, alpha: 1))
        ]
        let size = CGSize(width: 1200, height: 1600)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return palette.enumerated().map { index, colors in
            UIGraphicsImageRenderer(size: size, format: format).image { context in
                let cg = context.cgContext
                if let gradient = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [colors.0.cgColor, colors.1.cgColor] as CFArray,
                    locations: [0, 1]
                ) {
                    cg.drawLinearGradient(
                        gradient,
                        start: .zero,
                        end: CGPoint(x: size.width, y: size.height),
                        options: []
                    )
                }
                cg.setFillColor(UIColor.white.withAlphaComponent(0.14).cgColor)
                let circleSide = size.width * 0.50
                cg.fillEllipse(
                    in: CGRect(
                        x: size.width * 0.58,
                        y: size.height * (0.12 + CGFloat(index) * 0.07),
                        width: circleSide,
                        height: circleSide
                    )
                )
                let label = "PHOTOAPPLE · \(String(format: "%02d", index + 1))"
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 64, weight: .heavy),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.78),
                    .kern: 8
                ]
                label.draw(at: CGPoint(x: 96, y: size.height - 220), withAttributes: attributes)
            }
        }
    }
}
#endif