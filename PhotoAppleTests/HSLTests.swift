import CoreImage
import Foundation
import Testing
@testable import PhotoApple

@Suite("HSL 分色")
struct HSLTests {
    private func sample(_ cube: LUTCube, r: Int, g: Int, b: Int) -> SIMD3<Double> {
        let n = cube.dimension
        let offset = ((b * n + g) * n + r) * 4
        return SIMD3<Double>(
            Double(cube.rgba[offset]),
            Double(cube.rgba[offset + 1]),
            Double(cube.rgba[offset + 2])
        )
    }

    @Test func identityCubeMatchesInputExactly() {
        let settings = HSLSettings()
        #expect(settings.isIdentity)
        let cube = HSLCubeBuilder.makeCube(settings: settings, dimension: 17)
        #expect(cube.dimension == 17)
        #expect(cube.rgba.count == 17 * 17 * 17 * 4)
        let red = sample(cube, r: 16, g: 0, b: 0)
        #expect(abs(red.x - 1) < 0.001)
        #expect(abs(red.y) < 0.001)
        #expect(abs(red.z) < 0.001)
        let mid = sample(cube, r: 8, g: 8, b: 8)
        #expect(abs(mid.x - Double(8) / 16) < 0.001)
        #expect(abs(mid.y - Double(8) / 16) < 0.001)
        #expect(abs(mid.z - Double(8) / 16) < 0.001)
    }

    @Test func dominantBandsBlendSmoothlyAcrossHueCircle() {
        let atRed = HSLMath.dominantBands(forHue: 0)
        #expect(atRed.first == HSLBand.red.index)
        #expect(abs(atRed.firstWeight - 1) < 0.001)

        let betweenRedOrange = HSLMath.dominantBands(forHue: 15)
        #expect(abs(betweenRedOrange.firstWeight - 0.5) < 0.001)
        #expect(abs(betweenRedOrange.secondWeight - 0.5) < 0.001)

        let wrapped = HSLMath.dominantBands(forHue: 359)
        #expect(wrapped.first == HSLBand.red.index)
        #expect(wrapped.firstWeight > 0.9)
    }

    @Test func saturationReducesOnlyTheSelectedBand() {
        var settings = HSLSettings()
        settings.setValue(-100, channel: .saturation, band: .red)

        let red = HSLMath.apply(settings, r: 1, g: 0, b: 0)
        #expect(abs(red.r - 0.5) < 0.002)
        #expect(abs(red.g - 0.5) < 0.002)
        #expect(abs(red.b - 0.5) < 0.002)

        let green = HSLMath.apply(settings, r: 0, g: 1, b: 0)
        #expect(abs(green.r) < 0.002)
        #expect(abs(green.g - 1) < 0.002)
        #expect(abs(green.b) < 0.002)

        // 立方体采样同样只影响红色带。
        let cube = HSLCubeBuilder.makeCube(settings: settings, dimension: 17)
        let cubeRed = sample(cube, r: 16, g: 0, b: 0)
        #expect(abs(cubeRed.x - 0.5) < 0.01)
        let cubeGreen = sample(cube, r: 0, g: 16, b: 0)
        #expect(abs(cubeGreen.y - 1) < 0.01)
    }

    @Test func hueShiftRotatesRedTowardOrange() {
        var settings = HSLSettings()
        settings.setValue(30, channel: .hue, band: .red)
        let output = HSLMath.apply(settings, r: 1, g: 0, b: 0)
        #expect(abs(output.r - 1) < 0.002)
        #expect(abs(output.g - 0.5) < 0.002)
        #expect(abs(output.b) < 0.002)
    }

    @Test func luminanceLiftsGreenWithoutTouchingOtherBands() {
        var settings = HSLSettings()
        settings.setValue(50, channel: .luminance, band: .green)
        let green = HSLMath.apply(settings, r: 0, g: 1, b: 0)
        let hsl = HSLMath.rgbToHSL(r: green.r, g: green.g, b: green.b)
        #expect(abs(hsl.l - 0.6625) < 0.005)
        #expect(hsl.h > 90 && hsl.h < 150)

        let blue = HSLMath.apply(settings, r: 0, g: 0, b: 1)
        #expect(abs(blue.b - 1) < 0.002)
        #expect(abs(blue.r) < 0.002)
    }

    @Test func settingsClampSanitizeAndKeepCodableShape() throws {
        var settings = HSLSettings()
        settings.setValue(999, channel: .hue, band: .orange)
        settings.setValue(-999, channel: .saturation, band: .orange)
        settings.setValue(12, channel: .luminance, band: .aqua)
        #expect(settings.adjustment(for: .orange).hue == 45)
        #expect(settings.adjustment(for: .orange).saturation == -100)
        #expect(settings.adjustment(for: .aqua).luminance == 12)
        #expect(!settings.isIdentity)
        #expect(settings.adjustedBandCount == 2)

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(HSLSettings.self, from: data)
        #expect(decoded == settings)

        // 缺字段 / 短数组也能恢复成 8 条。
        let legacy = try JSONDecoder().decode(HSLSettings.self, from: Data("{}".utf8))
        #expect(legacy.adjustments.count == HSLBand.allCases.count)
        #expect(legacy.isIdentity)
        let short = try JSONDecoder().decode(
            HSLSettings.self,
            from: Data("{\"adjustments\":[{\"hue\":10,\"saturation\":0,\"luminance\":0}]}".utf8)
        )
        #expect(short.adjustments.count == 8)
        #expect(short.adjustment(for: .red).hue == 10)

        settings.reset(.orange)
        #expect(settings.adjustment(for: .orange).isIdentity)
        settings.resetAll()
        #expect(settings.isIdentity)
    }

    @Test func recipeAppliesHSLAndExportsColorOnlyCube() throws {
        var recipe = EditRecipe()
        #expect(!recipe.hasHSL)
        recipe.hsl.setValue(-60, channel: .saturation, band: .green)
        #expect(recipe.hasHSL)
        #expect(!recipe.isIdentity)
        #expect(recipe.hasProColorLook)

        let input = CIImage(color: CIColor(red: 0.2, green: 0.8, blue: 0.2, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
        let output = recipe.apply(to: input)
        #expect(output.extent == input.extent)

        let colorOnly = LUTCubeExporter.colorOnly(recipe: recipe)
        #expect(colorOnly.hsl == recipe.hsl)
        #expect(colorOnly.hasHSL)

        let identityPayload = LUTStore.shared.hslPayload(settings: HSLSettings())
        #expect(identityPayload == nil)
        let payload = try #require(LUTStore.shared.hslPayload(settings: recipe.hsl))
        #expect(payload.dimension == HSLCubeBuilder.dimension)
        #expect(payload.data.count == payload.dimension * payload.dimension * payload.dimension * MemoryLayout<Float>.size * 4)
    }

    @Test func recipeCodableRoundTripAndLegacyDecodingWithoutHSL() throws {
        var recipe = EditRecipe()
        recipe.exposure = 0.25
        recipe.hsl.setValue(18, channel: .hue, band: .blue)
        recipe.hsl.setValue(20, channel: .saturation, band: .aqua)

        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded == recipe)
        #expect(decoded.hasHSL)

        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "hsl")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let legacy = try JSONDecoder().decode(EditRecipe.self, from: legacyData)
        #expect(legacy.hsl.isIdentity)
        #expect(!legacy.hasHSL)
        #expect(abs(legacy.exposure - 0.25) < 0.0001)
    }
}
