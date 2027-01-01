import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import PhotoApple

@Suite("局部调整")
struct LocalAdjustmentTests {
    private func pixel(_ image: CIImage, x: Int, y: Int) -> [UInt8] {
        let context = CIContext(options: [.workingColorSpace: CGColorSpaceCreateDeviceRGB()])
        var buffer = [UInt8](repeating: 0, count: 4)
        context.render(
            image,
            toBitmap: &buffer,
            rowBytes: 4,
            bounds: CGRect(x: x, y: y, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        return buffer
    }

    private func grayImage() -> CIImage {
        CIImage(color: CIColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 100, height: 100))
    }

    @Test func defaultIsIdentityAndPresetsAreActive() {
        let item = LocalAdjustment()
        #expect(item.isIdentity)
        #expect(!item.hasAdjustments)
        for preset in LocalPreset.allCases {
            let adjusted = preset.adjustment()
            #expect(!adjusted.isIdentity, "预设 \(preset.rawValue) 应产生实际调色")
        }
        #expect(LocalPreset.brightenSubject.adjustment().kind == .radial)
        #expect(LocalPreset.darkenBackground.adjustment().invertMask)
        #expect(LocalPreset.coolShadow.adjustment().kind == .linear)
    }

    @Test func sanitizedClampsAllParameters() {
        var item = LocalAdjustment()
        item.centerX = 9
        item.centerY = -4
        item.radius = 5
        item.feather = -2
        item.angle = 900
        item.transition = 0
        item.exposure = 99
        item.contrast = -9
        item.saturation = 8
        item.vibrance = -8
        item.temperature = 100
        item.tint = 8
        item.hue = -900
        let fixed = item.sanitized()
        #expect(fixed.centerX == 1)
        #expect(fixed.centerY == 0)
        #expect(fixed.radius == 0.9)
        #expect(fixed.feather == 0)
        #expect(fixed.angle == 180)
        #expect(fixed.transition == 0.03)
        #expect(fixed.exposure == 2)
        #expect(fixed.contrast == -0.5)
        #expect(fixed.saturation == 2)
        #expect(fixed.vibrance == -1)
        #expect(fixed.temperature == 4000)
        #expect(fixed.tint == 1)
        #expect(fixed.hue == -180)
    }

    @Test func radialMaskBrightensCenterOnly() {
        let input = grayImage()
        var item = LocalAdjustment()
        item.kind = .radial
        item.centerX = 0.5
        item.centerY = 0.5
        item.radius = 0.3
        item.feather = 0.1
        item.exposure = 1.0
        let output = LocalAdjustmentRenderer.apply(item, to: input)
        #expect(output.extent == input.extent)
        let center = pixel(output, x: 50, y: 50)[0]
        let corner = pixel(output, x: 4, y: 4)[0]
        let original = pixel(input, x: 4, y: 4)[0]
        #expect(center > corner + 25, "径向蒙版内应明显提亮")
        #expect(abs(Int(corner) - Int(original)) <= 2, "蒙版外应保持原亮度")
    }

    @Test func invertedRadialMaskDarkensOutside() {
        let input = grayImage()
        var item = LocalAdjustment()
        item.kind = .radial
        item.centerX = 0.5
        item.centerY = 0.5
        item.radius = 0.35
        item.feather = 0.2
        item.invertMask = true
        item.exposure = -1.0
        let output = LocalAdjustmentRenderer.apply(item, to: input)
        let center = pixel(output, x: 50, y: 50)[0]
        let corner = pixel(output, x: 4, y: 4)[0]
        let original = pixel(input, x: 50, y: 50)[0]
        #expect(abs(Int(center) - Int(original)) <= 2, "反转后圆内应保持不变")
        #expect(corner + 20 < center, "反转后圆外应被压暗")
    }

    @Test func linearMaskAdjustsFrontSideOnly() {
        let input = grayImage()
        var item = LocalAdjustment()
        item.kind = .linear
        item.centerX = 0.5
        item.centerY = 0.5
        item.angle = 0
        item.transition = 0.2
        item.exposure = 0.8
        let output = LocalAdjustmentRenderer.apply(item, to: input)
        let left = pixel(output, x: 3, y: 50)[0]
        let right = pixel(output, x: 97, y: 50)[0]
        let original = pixel(input, x: 3, y: 50)[0]
        #expect(abs(Int(left) - Int(original)) <= 2, "渐变起始侧应保持原样")
        #expect(right > left + 20, "渐变作用侧应明显提亮")
    }

    @Test func recipeIntegratesLocalAdjustmentAndStripsForCubeAndLive() {
        var recipe = EditRecipe()
        #expect(!recipe.hasLocalAdjustment)
        #expect(recipe.isIdentity)
        recipe.local = LocalPreset.darkenBackground.adjustment()
        #expect(recipe.hasLocalAdjustment)
        #expect(!recipe.isIdentity)

        let output = recipe.apply(to: grayImage())
        #expect(output.extent == CGRect(x: 0, y: 0, width: 100, height: 100))

        let cube = LUTCubeExporter.colorOnly(recipe: recipe)
        #expect(!cube.hasLocalAdjustment)
        let live = recipe.applyingLiveFrame(to: grayImage(), face: nil)
        #expect(live.extent.width > 0)
    }

    @Test func codableRoundTripAndLegacyJSONCompatibility() throws {
        var item = LocalPreset.warmSun.adjustment()
        item.centerX = 0.22
        item.angle = -35
        let data = try JSONEncoder().encode(item)
        let decoded = try JSONDecoder().decode(LocalAdjustment.self, from: data)
        #expect(decoded == item)

        // 旧版配方没有 local 字段，应回退到默认未启用状态。
        let legacy = Data("{\"exposure\":0.2,\"contrast\":1,\"saturation\":1}".utf8)
        let recipe = try JSONDecoder().decode(EditRecipe.self, from: legacy)
        #expect(abs(recipe.exposure - 0.2) < 0.0001)
        #expect(!recipe.hasLocalAdjustment)
        #expect(recipe.local == LocalAdjustment())
    }
}
