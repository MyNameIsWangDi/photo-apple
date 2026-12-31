import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import PhotoApple

@MainActor
struct ToneCurveTests {
    @Test func identityCurveIsLinear() {
        let settings = ToneCurveSettings.identity
        #expect(settings.isIdentity)
        for sample in stride(from: 0.0, through: 1.0, by: 0.125) {
            let output = settings.applying(to: SIMD3<Double>(repeating: sample))
            #expect(abs(output.x - sample) < 0.0005)
            #expect(abs(output.y - sample) < 0.0005)
            #expect(abs(output.z - sample) < 0.0005)
        }
    }

    @Test func curvePresetsAreSmoothAndBounded() {
        #expect(ToneCurvePreset.allCases.count == 5)
        #expect(ToneCurvePreset.allCases.allSatisfy { !$0.title.isEmpty })
        let sCurve = CurveEvaluator(points: ToneCurvePreset.sCurve.channel.points)
        #expect(abs(sCurve.value(at: 0) - 0) < 0.0005)
        #expect(abs(sCurve.value(at: 0.25) - 0.20) < 0.002)
        #expect(abs(sCurve.value(at: 0.5) - 0.5) < 0.002)
        #expect(abs(sCurve.value(at: 0.75) - 0.80) < 0.002)
        #expect(abs(sCurve.value(at: 1) - 1) < 0.0005)
        #expect(sCurve.value(at: 0.125) < 0.125)

        for preset in ToneCurvePreset.allCases {
            let evaluator = CurveEvaluator(points: preset.channel.points)
            var previous = -1.0
            for sample in 0...100 {
                let x = Double(sample) / 100
                let value = evaluator.value(at: x)
                #expect(value >= 0 && value <= 1)
                #expect(value >= previous - 0.0001, "曲线出现回折：\(preset.title) @ \(x)")
                previous = value
            }
        }
    }

    @Test func curvePointsStayOrderedAndClamped() {
        var settings = CurveChannelSettings.identity
        settings.setPoint(index: 2, x: 0.98, y: 1.6)
        #expect(settings.points[2].x <= 0.75 - 0.045 + 0.0001)
        #expect(settings.points[2].y == 1)
        settings.setPoint(index: 0, x: 0.4, y: -2)
        #expect(settings.points[0].x == 0)
        #expect(settings.points[0].y == 0)
        settings.setPoint(index: 4, x: 0.2, y: 5)
        #expect(settings.points[4].x == 1)
        #expect(settings.points[4].y == 1)
        #expect(settings.points.map(\.x) == settings.points.map(\.x).sorted())
        #expect(settings.value(at: 0) >= 0 && settings.value(at: 1) <= 1)
    }

    @Test func toneCurveSettingsChannelEditing() {
        var curve = ToneCurveSettings()
        #expect(curve.isIdentity)
        let firstEdit = curve.setPoint(channel: .red, index: 1, x: 0.25, y: 0.42)
        #expect(firstEdit)
        #expect(abs(curve.red.points[1].y - 0.42) < 0.0001)
        #expect(!curve.red.isIdentity)
        #expect(curve.master.isIdentity)
        #expect(!curve.isIdentity)
        let repeatedEdit = curve.setPoint(channel: .red, index: 1, x: 0.25, y: 0.42)
        #expect(!repeatedEdit)

        curve.applyPreset(.sCurve)
        #expect(abs(curve.master.points[1].y - 0.20) < 0.0001)
        #expect(!curve.red.isIdentity, "预设不应覆盖分通道曲线")

        curve.reset(.red)
        #expect(curve.red.isIdentity)
        #expect(!curve.isIdentity)

        curve.resetAll()
        #expect(curve.isIdentity)
    }

    @Test func cubeMapsRgbFastestAndAppliesChannelsThenMaster() {
        let dimension = 33
        var identity = ToneCurveSettings()
        var identityCube = ToneCurveCubeBuilder.makeCube(settings: identity, dimension: dimension)
        #expect(identityCube.dimension == dimension)
        #expect(identityCube.rgba.count == dimension * dimension * dimension * 4)

        func sample(_ cube: LUTCube, r: Int, g: Int, b: Int) -> SIMD3<Double> {
            let offset = ((b * dimension + g) * dimension + r) * 4
            return SIMD3<Double>(
                Double(cube.rgba[offset]),
                Double(cube.rgba[offset + 1]),
                Double(cube.rgba[offset + 2])
            )
        }

        // R 变化最快：r=8 / 32 = 0.25，g=16 / 32 = 0.5，b=24 / 32 = 0.75。
        let identitySample = sample(identityCube, r: 8, g: 16, b: 24)
        #expect(abs(identitySample.x - 0.25) < 0.002)
        #expect(abs(identitySample.y - 0.5) < 0.002)
        #expect(abs(identitySample.z - 0.75) < 0.002)

        identity.applyPreset(.brighten)
        identityCube = ToneCurveCubeBuilder.makeCube(settings: identity, dimension: dimension)
        let lifted = sample(identityCube, r: 8, g: 16, b: 24)
        #expect(abs(lifted.x - 0.32) < 0.002)
        #expect(abs(lifted.y - 0.58) < 0.002)
        #expect(abs(lifted.z - 0.82) < 0.002)

        var channelOnly = ToneCurveSettings()
        channelOnly.red = CurveChannelSettings(points: [
            CurvePoint(x: 0, y: 0),
            CurvePoint(x: 0.25, y: 0.35),
            CurvePoint(x: 0.5, y: 0.5),
            CurvePoint(x: 0.75, y: 0.75),
            CurvePoint(x: 1, y: 1)
        ])
        let channelCube = ToneCurveCubeBuilder.makeCube(settings: channelOnly, dimension: dimension)
        let channelSample = sample(channelCube, r: 8, g: 8, b: 8)
        #expect(channelSample.x > 0.34 && channelSample.x < 0.36)
        #expect(abs(channelSample.y - 0.25) < 0.002)
        #expect(abs(channelSample.z - 0.25) < 0.002)
    }

    @Test func recipeAppliesCurveAndExportsColorOnlyCube() throws {
        var recipe = EditRecipe()
        #expect(!recipe.hasCurve)
        recipe.curve.applyPreset(.matte)
        #expect(recipe.hasCurve)
        #expect(!recipe.isIdentity)

        let input = CIImage(color: CIColor(red: 0.4, green: 0.4, blue: 0.4, alpha: 1))
            .cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
        let output = recipe.apply(to: input)
        #expect(output.extent == input.extent)

        let colorOnly = LUTCubeExporter.colorOnly(recipe: recipe)
        #expect(colorOnly.curve == recipe.curve)
        #expect(colorOnly.hasCurve)

        let identityPayload = LUTStore.shared.curvePayload(settings: ToneCurveSettings())
        #expect(identityPayload == nil)
        let payload = try #require(LUTStore.shared.curvePayload(settings: recipe.curve))
        #expect(payload.dimension == ToneCurveCubeBuilder.dimension)
        #expect(payload.data.count == payload.dimension * payload.dimension * payload.dimension * MemoryLayout<Float>.size * 4)
    }

    @Test func recipeCodableRoundTripAndLegacyDecoding() throws {
        var recipe = EditRecipe()
        recipe.contrast = 1.1
        recipe.curve.applyPreset(.sCurve)
        recipe.curve.setPoint(channel: .blue, index: 2, x: 0.5, y: 0.56)

        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded == recipe)
        #expect(decoded.hasCurve)

        // 模拟 V14 及更早版本没有 curve 字段的配方 JSON。
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "curve")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let legacy = try JSONDecoder().decode(EditRecipe.self, from: legacyData)
        #expect(legacy.curve.isIdentity)
        #expect(!legacy.hasCurve)
        #expect(abs(legacy.contrast - 1.1) < 0.0001)
    }
}
