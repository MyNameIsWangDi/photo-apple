import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import PhotoApple

@Suite("背景虚化与换底")
struct BackdropTests {
    private let colorSpace = CGColorSpaceCreateDeviceRGB()

    private func pixel(_ image: CIImage, x: Int, y: Int) -> [UInt8] {
        let context = CIContext(options: [.workingColorSpace: CGColorSpaceCreateDeviceRGB()])
        var buffer = [UInt8](repeating: 0, count: 4)
        context.render(
            image,
            toBitmap: &buffer,
            rowBytes: 4,
            bounds: CGRect(x: x, y: y, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: colorSpace
        )
        return buffer
    }

    private func solidImage(red: CGFloat, green: CGFloat, blue: CGFloat) -> CIImage {
        CIImage(color: CIColor(red: red, green: green, blue: blue, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 100, height: 100))
    }

    /// 左半边白色（主体）、右半边黑色（背景）的硬边蒙版。
    private func leftMask() -> CIImage {
        let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 50, height: 100))
        let black = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 100, height: 100))
        return white.composited(over: black)
    }

    @Test func defaultsStylesAndSanitize() {
        let defaults = BackdropSettings()
        #expect(defaults.isIdentity)
        #expect(defaults.style == .none)
        #expect(!defaults.isEnabled)

        #expect(BackdropStyle.blur.solidComponents == nil)
        #expect(BackdropStyle.none.solidComponents == nil)
        for style in BackdropStyle.allCases where style != .blur && style != .none {
            #expect(style.solidComponents != nil, "\(style.rawValue) 应提供纯色背景")
            #expect(!style.title.isEmpty)
        }
        #expect(BackdropStyle.allCases.contains(.studio))

        let fixed = BackdropSettings(style: .studio, blur: 9, feather: -3).sanitized()
        #expect(fixed.blur == 1)
        #expect(fixed.feather == 0)
        #expect(BackdropSettings(style: .none, blur: 0.1, feather: 0.2).sanitized() == BackdropSettings())
    }

    @Test func solidBackdropReplacesBackgroundOnly() {
        let input = solidImage(red: 0.85, green: 0.15, blue: 0.12)
        let output = BackdropRenderer.apply(
            BackdropSettings(style: .white, feather: 0),
            to: input,
            mask: leftMask()
        )
        let subject = pixel(output, x: 25, y: 50)
        let background = pixel(output, x: 75, y: 50)
        #expect(subject[0] > 190 && subject[1] < 70, "主体应保持原有肤色/色彩")
        #expect(background[0] > 225 && background[1] > 225 && background[2] > 215, "背景应替换为纯白")

        let studio = BackdropRenderer.apply(
            BackdropSettings(style: .studio, feather: 0),
            to: input,
            mask: leftMask()
        )
        let dark = pixel(studio, x: 75, y: 50)
        #expect(dark[0] < 35 && dark[1] < 35 && dark[2] < 40, "影棚背景应为深色")
    }

    @Test func blurBackdropKeepsSubjectAndSoftensBackground() {
        let input = solidImage(red: 0.12, green: 0.30, blue: 0.88)
        let output = BackdropRenderer.apply(
            BackdropSettings(style: .blur, blur: 1, feather: 0),
            to: input,
            mask: leftMask()
        )
        let subject = pixel(output, x: 25, y: 50)
        let background = pixel(output, x: 75, y: 50)
        #expect(subject[2] > 190 && subject[0] < 70, "主体应保留原始蓝色")
        #expect(Int(background[2]) < Int(subject[2]) - 6, "虚化背景应比主体略暗以突出主体")
    }

    @Test func maskIsScaledToTargetExtent() {
        // 蒙版只有 20×20，图像为 100×100，验证自动缩放后仍能正确保留左侧主体。
        let smallMask = leftMask().transformed(by: CGAffineTransform(scaleX: 0.2, y: 0.2))
        let input = solidImage(red: 0.85, green: 0.15, blue: 0.12)
        let output = BackdropRenderer.apply(
            BackdropSettings(style: .white, feather: 0),
            to: input,
            mask: smallMask
        )
        let subject = pixel(output, x: 25, y: 50)
        let background = pixel(output, x: 75, y: 50)
        #expect(subject[0] > 190)
        #expect(background[0] > 225)
    }

    @Test func recipeIntegratesBackdropAndSkipsWithoutMask() throws {
        var recipe = EditRecipe()
        #expect(!recipe.hasBackdrop)
        #expect(recipe.isIdentity)

        recipe.backdrop = BackdropSettings(style: .studio, blur: 0.7, feather: 0.5)
        #expect(recipe.hasBackdrop)
        #expect(!recipe.isIdentity)

        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded.backdrop == recipe.backdrop)

        let minimal = try JSONDecoder().decode(EditRecipe.self, from: Data("{}".utf8))
        #expect(minimal.backdrop == BackdropSettings())

        #expect(LUTCubeExporter.colorOnly(recipe: recipe).backdrop.isIdentity)
        #expect(!LUTCubeExporter.colorOnly(recipe: recipe).hasBackdrop)

        let input = solidImage(red: 0.85, green: 0.15, blue: 0.12)
        let applied = recipe.apply(to: input, faces: [], backdropMask: leftMask())
        let skipped = recipe.apply(to: input, faces: [])
        let live = recipe.applyingLiveFrame(to: input, face: nil)
        #expect(pixel(applied, x: 75, y: 50)[0] < 35, "提供蒙版时应替换背景")
        #expect(pixel(skipped, x: 75, y: 50)[0] > 190, "无蒙版时跳过背景效果")
        #expect(pixel(live, x: 75, y: 50)[0] > 190, "实况动态帧不应用背景换底")
    }
}
