import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import PhotoApple

@MainActor
struct LUTAndLogTests {
    // MARK: - LOG 曲线

    @Test func allLogProfilesAreOrderedAndDescribed() {
        #expect(LogProfile.allCases.count == 6)
        for profile in LogProfile.allCases {
            #expect(!profile.title.isEmpty)
            #expect(!profile.shortTitle.isEmpty)
            #expect(!profile.gamut.isEmpty)
            #expect(!profile.deviceHint.isEmpty)
            #expect(!profile.summary.isEmpty)
            let middle = profile.middleGrayCode
            #expect(middle > 0.25 && middle < 0.65, "18% 中灰编码值应在合理范围：\(profile.title) = \(middle)")
        }
    }

    @Test func logCurvesRoundTrip() {
        let samples: [Double] = [0.02, 0.05, 0.18, 0.4, 1.0, 4.0]
        for profile in LogProfile.allCases {
            for linear in samples {
                let encoded = LogCurve.encode(linear, profile: profile)
                let decoded = LogCurve.decode(encoded, profile: profile)
                #expect(abs(decoded - linear) < 0.002, "\(profile.title) 线性 \(linear) 编解码不一致：\(decoded)")
            }
        }
    }

    @Test func middleGrayMatchesPublishedValues() {
        #expect(abs(LogProfile.appleLog.middleGrayCode - 0.488272) < 0.002)
        #expect(abs(LogProfile.sLog3.middleGrayCode - 0.410557) < 0.002)
        #expect(abs(LogProfile.vLog.middleGrayCode - 0.423280) < 0.002)
        #expect(abs(LogProfile.cLog3.middleGrayCode - 0.343) < 0.003)
        #expect(abs(LogProfile.dLog.middleGrayCode - 0.399) < 0.003)
        #expect(abs(LogProfile.fLog2.middleGrayCode - 0.391) < 0.003)
    }

    @Test func logConversionRestoresRec709MidGray() {
        for profile in LogProfile.allCases {
            let middle = profile.middleGrayCode
            let converted = LogTransform.convert(signal: SIMD3<Double>(repeating: middle), profile: profile)
            let y = LogTransform.luma(converted)
            #expect(y > 0.36 && y < 0.60, "\(profile.title) 中灰还原显示亮度异常：\(y)")
            #expect(converted.x >= 0 && converted.x <= 1)
            #expect(converted.y >= 0 && converted.y <= 1)
            #expect(converted.z >= 0 && converted.z <= 1)
        }
    }

    @Test func softShoulderCompressesHighlights() {
        #expect(abs(LogTransform.softShoulder(0.5) - 0.5) < 0.0001)
        let compressed = LogTransform.softShoulder(4.0)
        #expect(compressed > 0.78 && compressed < 1.0)
        #expect(LogTransform.softShoulder(100) <= 1.0)
    }

    @Test func logCubeBuilderMatchesCurveAndIdentityAtZeroStrength() {
        let cube = LogCubeBuilder.makeCube(
            profile: .appleLog,
            exposure: 0,
            temperature: 6500,
            tint: 0,
            strength: 1
        )
        #expect(cube.dimension == LogCubeBuilder.dimension)
        let middle = LogProfile.appleLog.middleGrayCode
        let sampled = cube.sample(r: middle, g: middle, b: middle)
        let expected = LogTransform.convert(signal: SIMD3<Double>(repeating: middle), profile: .appleLog)
        #expect(abs(sampled.x - expected.x) < 0.02)
        #expect(abs(sampled.y - expected.y) < 0.02)
        #expect(abs(sampled.z - expected.z) < 0.02)

        let neutral = LogCubeBuilder.makeCube(
            profile: .appleLog,
            exposure: 0,
            temperature: 6500,
            tint: 0,
            strength: 0
        )
        #expect(neutral.isIdentityLike)
    }

    @Test func logPayloadIsCachedAndHasExpectedLayout() {
        let payload = LUTStore.shared.logPayload(
            profile: .sLog3,
            exposure: 0,
            temperature: 6500,
            tint: 0,
            strength: 1
        )
        #expect(payload.dimension == LogCubeBuilder.dimension)
        #expect(payload.data.count == 33 * 33 * 33 * 4 * MemoryLayout<Float>.size)
        let again = LUTStore.shared.logPayload(
            profile: .sLog3,
            exposure: 0,
            temperature: 6500,
            tint: 0,
            strength: 1
        )
        #expect(payload.data == again.data)
    }

    // MARK: - 内置 LUT 与 .cube 解析

    @Test func builtInLUTsAreCompleteAndDistinct() {
        #expect(BuiltInLUT.allCases.count == 12)
        let ids = Set(BuiltInLUT.allCases.map(\.id))
        #expect(ids.count == 12)
        for lut in BuiltInLUT.allCases {
            #expect(!lut.title.isEmpty)
            #expect(!lut.subtitle.isEmpty)
            #expect(!lut.symbol.isEmpty)
            let cube = lut.makeCube(dimension: 9)
            #expect(cube.dimension == 9)
            #expect(cube.rgba.count == 9 * 9 * 9 * 4)
            #expect(!cube.isIdentityLike, "\(lut.title) 不应是恒等变换")
        }
    }

    @Test func builtInLUThalfIntensityIsIdentityMix() {
        let cube = BuiltInLUT.kodakFilm.makeCube(dimension: 9)
        let zero = cube.mixedWithIdentity(amount: 0)
        #expect(zero.isIdentityLike)
        let full = cube.mixedWithIdentity(amount: 1)
        #expect(full.rgba == cube.rgba)
        let half = cube.mixedWithIdentity(amount: 0.5)
        let input = SIMD3<Double>(repeating: 0.5)
        let original = cube.sample(r: input.x, g: input.y, b: input.z)
        let mixed = half.sample(r: input.x, g: input.y, b: input.z)
        #expect(abs(mixed.x - (original.x + 0.5) / 2) < 0.01)
    }

    @Test func cubeParserReadsStandardCubeFile() throws {
        let text = """
        # Sample identity cube
        TITLE "Identity Test"
        LUT_3D_SIZE 2
        DOMAIN_MIN 0.0 0.0 0.0
        DOMAIN_MAX 1.0 1.0 1.0
        0.0 0.0 0.0
        1.0 0.0 0.0
        0.0 1.0 0.0
        1.0 1.0 0.0
        0.0 0.0 1.0
        1.0 0.0 1.0
        0.0 1.0 1.0
        1.0 1.0 1.0
        """
        let cube = try LUTCubeParser.parse(data: Data(text.utf8), fallbackName: "Fallback")
        #expect(cube.name == "Identity Test")
        #expect(cube.dimension == 2)
        #expect(cube.isIdentityLike)
        let sampled = cube.sample(r: 0.25, g: 0.5, b: 0.75)
        #expect(abs(sampled.x - 0.25) < 0.001)
        #expect(abs(sampled.y - 0.5) < 0.001)
        #expect(abs(sampled.z - 0.75) < 0.001)
    }

    @Test func cubeParserReportsInvalidFiles() {
        #expect(throws: LUTCubeError.missingSize) {
            try LUTCubeParser.parse(data: Data("TITLE \"No Size\"\n".utf8))
        }
        #expect(throws: LUTCubeError.self) {
            try LUTCubeParser.parse(data: Data("LUT_3D_SIZE 2\n0 0 0\n1 1 1\n".utf8))
        }
    }

    @Test func cubeResamplePreservesSamples() {
        let cube = BuiltInLUT.tealOrange.makeCube(dimension: 9)
        let resampled = cube.resampled(to: 17)
        #expect(resampled.dimension == 17)
        #expect(resampled.rgba.count == 17 * 17 * 17 * 4)
        let original = cube.sample(r: 0.42, g: 0.58, b: 0.31)
        let copied = resampled.sample(r: 0.42, g: 0.58, b: 0.31)
        #expect(abs(original.x - copied.x) < 0.04)
        #expect(abs(original.y - copied.y) < 0.04)
        #expect(abs(original.z - copied.z) < 0.04)
    }

    // MARK: - EditRecipe 集成

    @Test func editRecipeProColorFieldsAffectIdentityAndRoundTrip() throws {
        var recipe = EditRecipe()
        #expect(!recipe.hasProColorLook)
        recipe.lutID = BuiltInLUT.tealOrange.id
        recipe.lutIntensity = 0.8
        recipe.logProfile = .appleLog
        recipe.logExposure = 0.3
        recipe.logTemperature = 6800
        recipe.logTint = 0.1
        recipe.logStrength = 0.9
        #expect(recipe.hasLUT)
        #expect(recipe.hasLogConversion)
        #expect(!recipe.isIdentity)

        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded == recipe)

        recipe.lutID = nil
        recipe.logProfile = nil
        #expect(recipe.isIdentity)
    }

    @Test func legacyRecipeJSONDecodesWithProColorDefaults() throws {
        let data = try JSONEncoder().encode(EditRecipe())
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            Issue.record("配方 JSON 应为字典")
            return
        }
        for key in ["lutID", "lutIntensity", "logProfile", "logExposure", "logTemperature", "logTint", "logStrength"] {
            object.removeValue(forKey: key)
        }
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: legacyData)
        #expect(decoded.isIdentity)
        #expect(decoded.lutID == nil)
        #expect(decoded.logProfile == nil)
        #expect(decoded.lutIntensity == 1)
        #expect(decoded.logTemperature == 6500)
    }

    @Test func editRecipeProColorApplyPreservesExtent() {
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 48, height: 32))
        var recipe = EditRecipe()
        recipe.logProfile = .vLog
        recipe.lutID = BuiltInLUT.kodakFilm.id
        recipe.lutIntensity = 0.6
        recipe.logExposure = 0.2
        let output = recipe.apply(to: input)
        #expect(output.extent == input.extent)
        let exported = LUTCubeExporter.colorOnly(recipe: recipe)
        #expect(exported.lutID == recipe.lutID)
        #expect(exported.logProfile == .vLog)
    }

    @Test func lutStoreResolvesBuiltInPayloads() {
        let item = LUTStore.shared.cube(forID: BuiltInLUT.fujiClassic.id)
        #expect(item != nil)
        let payload = LUTStore.shared.lutPayload(id: BuiltInLUT.fujiClassic.id, intensity: 1)
        #expect(payload?.dimension == 33)
        let zeroPayload = LUTStore.shared.lutPayload(id: BuiltInLUT.fujiClassic.id, intensity: 0)
        #expect(zeroPayload?.dimension == 33)
        #expect(LUTStore.shared.cube(forID: "builtin.not-exist") == nil)
    }

    @Test func lutExporterStripsSpatialEffectsAndKeepsColor() throws {
        var recipe = EditRecipe()
        recipe.cropAspect = .square
        recipe.grain = 0.6
        recipe.straighten = 4
        recipe.lutID = BuiltInLUT.tealOrange.id
        recipe.watermark.text = "测试水印"
        let colorOnly = LUTCubeExporter.colorOnly(recipe: recipe)
        #expect(colorOnly.cropAspect == .original)
        #expect(colorOnly.grain == 0)
        #expect(colorOnly.straighten == 0)
        #expect(colorOnly.lutID == BuiltInLUT.tealOrange.id)
        #expect(colorOnly.watermark == WatermarkSettings())
        #expect(!colorOnly.hasWatermark)
        #expect(LUTCubeExporter.suggestedName(for: recipe) == "青橙电影")

        let url = try LUTCubeExporter.exportCube(recipe: recipe, name: "UnitTestTeal", dimension: 8)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(url.pathExtension == "cube")
        let parsed = try LUTCubeParser.parse(url: url)
        #expect(parsed.dimension == 8)
        #expect(!parsed.isIdentityLike)

        // 导出恒等配方时必须仍是恒等 LUT：验证通道排列与行方向没有翻转（R 最快，随后 G、B）。
        let identityURL = try LUTCubeExporter.exportCube(recipe: EditRecipe(), name: "UnitTestIdentity", dimension: 5)
        defer { try? FileManager.default.removeItem(at: identityURL) }
        let identityCube = try LUTCubeParser.parse(url: identityURL)
        #expect(identityCube.dimension == 5)
        #expect(identityCube.isIdentityLike)
        let probe = identityCube.sample(r: 0.25, g: 0.5, b: 0.75)
        #expect(abs(probe.x - 0.25) < 0.02)
        #expect(abs(probe.y - 0.5) < 0.02)
        #expect(abs(probe.z - 0.75) < 0.02)
    }

    // MARK: - 视频调色配方

    @Test func videoRecipeDefaultsAndClamping() {
        var recipe = VideoEditRecipe()
        #expect(!recipe.hasColorEdits)
        #expect(recipe.colorRecipe().isIdentity)

        recipe.logProfile = .cLog3
        recipe.lutID = BuiltInLUT.tealOrange.id
        recipe.exposure = 5
        recipe.contrast = 0.1
        recipe.saturation = 9
        recipe.temperature = 100
        recipe.highlights = -5
        recipe.shadows = 5
        recipe.logExposure = 9
        recipe.logTemperature = 100
        recipe.logTint = -9
        recipe.logStrength = 5
        recipe.lutIntensity = -3
        recipe.trimStart = 2.8
        recipe.trimEnd = 0.2
        #expect(recipe.hasColorEdits)
        let clamped = recipe.clamped(duration: 3.0)
        #expect(clamped.exposure == 2)
        #expect(clamped.contrast == 0.5)
        #expect(clamped.saturation == 2)
        #expect(clamped.temperature == 4000)
        #expect(clamped.highlights == -1)
        #expect(clamped.shadows == 1)
        #expect(clamped.logExposure == 3)
        #expect(clamped.logTemperature == 4000)
        #expect(clamped.logTint == -1)
        #expect(clamped.logStrength == 1)
        #expect(clamped.lutIntensity == 0)
        #expect(clamped.trimStart <= 3.0)
        let range = clamped.resolvedTrimRange(duration: 3.0)
        #expect(range.start <= range.end)
        #expect(range.start >= 0 && range.end <= 3.0001)
    }

    @Test func videoRecipeColorMappingAndExtent() {
        var recipe = VideoEditRecipe()
        recipe.logProfile = .appleLog
        recipe.logExposure = 0.4
        recipe.logTemperature = 7000
        recipe.logTint = 0.2
        recipe.logStrength = 0.8
        recipe.lutID = BuiltInLUT.kodakFilm.id
        recipe.lutIntensity = 0.7
        recipe.exposure = 0.3
        recipe.contrast = 1.1
        recipe.saturation = 1.2
        recipe.temperature = 6200
        recipe.highlights = -0.2
        recipe.shadows = 0.25
        recipe.trimStart = 0.5
        recipe.trimEnd = 2.0
        recipe.isMuted = true

        let mapped = recipe.colorRecipe()
        #expect(mapped.logProfile == .appleLog)
        #expect(mapped.logExposure == 0.4)
        #expect(mapped.logTemperature == 7000)
        #expect(mapped.logTint == 0.2)
        #expect(mapped.logStrength == 0.8)
        #expect(mapped.lutID == BuiltInLUT.kodakFilm.id)
        #expect(mapped.lutIntensity == 0.7)
        #expect(mapped.exposure == 0.3)
        #expect(mapped.contrast == 1.1)
        #expect(mapped.saturation == 1.2)
        #expect(mapped.temperature == 6200)
        #expect(mapped.highlights == -0.2)
        #expect(mapped.shadows == 0.25)
        #expect(!mapped.hasCropOrRotation)
        #expect(!mapped.watermark.isEnabled)

        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 36))
        let output = recipe.apply(to: input)
        #expect(output.extent == input.extent)
    }

    @Test func videoRecipeSpeedClampingAndOutputDuration() {
        var recipe = VideoEditRecipe()
        #expect(!recipe.hasSpeedChange)
        #expect(recipe.speedLabel == "1×")
        #expect(VideoEditRecipe.speedOptions == [0.5, 1, 1.5, 2])

        // 源时间轴 0.5–2.5s 共 2 秒：2× 快进后成片 1 秒，0.5× 慢放后成片 4 秒。
        recipe.trimStart = 0.5
        recipe.trimEnd = 2.5
        recipe.speed = 2
        #expect(recipe.hasSpeedChange)
        #expect(recipe.speedLabel == "2×")
        #expect(abs(recipe.trimmedDuration - 1.0) < 0.0001)

        let fast = recipe.clamped(duration: 3.0)
        #expect(fast.speed == 2)
        #expect(abs(fast.trimmedDuration - 1.0) < 0.0001)

        recipe.speed = 0.5
        #expect(abs(recipe.clamped(duration: 3.0).trimmedDuration - 4.0) < 0.0001)

        // 超出范围的倍率会被钳制到 0.25×…4×。
        recipe.speed = 0.01
        #expect(recipe.clamped(duration: 3.0).speed == 0.25)
        recipe.speed = 99
        #expect(recipe.clamped(duration: 3.0).speed == 4)

        // 变速不参与 .cube 导出映射。
        var mapped = recipe
        mapped.speed = 2
        mapped.exposure = 0.4
        #expect(mapped.colorRecipe().exposure == 0.4)
    }

    @Test func videoGradeToolsAreComplete() {
        #expect(VideoGradeTool.allCases.count == 8)
        var recipe = VideoEditRecipe()
        for tool in VideoGradeTool.allCases {
            #expect(!tool.title.isEmpty)
            #expect(!tool.symbol.isEmpty)
            #expect(tool.range.contains(tool.neutralValue))
            #expect(!tool.displayValue(tool.neutralValue).isEmpty)
            tool.set(99, in: &recipe)
            #expect(recipe.hasGrade)
            tool.set(tool.neutralValue, in: &recipe)
        }
        #expect(!recipe.hasGrade)
    }

    @Test func videoGradeVibranceAndTintMapToColorRecipe() {
        var recipe = VideoEditRecipe()
        recipe.vibrance = 0.45
        recipe.tint = -0.3
        recipe.contrast = 9
        #expect(recipe.hasGrade)
        let mapped = recipe.colorRecipe()
        #expect(abs(mapped.vibrance - 0.45) < 0.0001)
        #expect(abs(mapped.tint + 0.3) < 0.0001)
        // 钳制后再映射，避免越界传给 Core Image。
        let clamped = recipe.clamped(duration: 5)
        #expect(clamped.contrast == 1.5)
        #expect(abs(clamped.vibrance - 0.45) < 0.0001)
        #expect(abs(clamped.tint + 0.3) < 0.0001)
    }

    // MARK: - 相机 Apple Log

    @Test func cameraLogRequiresSupportedDevice() {
        let model = CameraModel()
        #expect(!model.supportsLogVideo)
        #expect(!model.isLogVideoEnabled)
        model.toggleLogVideo()
        #expect(!model.isLogVideoEnabled)
        #expect(model.errorMessage != nil)
        #expect(SettingsKey.defaultLogVideo == "camera.defaultLogVideo")
    }
}