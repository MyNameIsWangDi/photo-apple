import CoreGraphics
import CoreImage
import Foundation
import Testing
import UIKit
@testable import PhotoApple

nonisolated private final class CollageTestImageBox: @unchecked Sendable {
    let images: [UIImage]
    init(_ images: [UIImage]) { self.images = images }
}

@MainActor
struct EditRecipeTests {
    @Test func defaultRecipeIsIdentity() {
        #expect(EditRecipe().isIdentity)
    }

    @Test func settingValueClampsToRange() {
        var recipe = EditRecipe()
        recipe.set(99, for: .exposure)
        #expect(recipe.exposure == 2.0)
        recipe.set(-99, for: .contrast)
        #expect(recipe.contrast == 0.5)
        recipe.set(12000, for: .temperature)
        #expect(recipe.temperature == 9000)
        #expect(!recipe.isIdentity)
    }

    @Test func neutralValuesRestoreIdentity() {
        var recipe = EditRecipe()
        for tool in EditTool.allCases {
            recipe.set(tool.range.upperBound, for: tool)
        }
        #expect(!recipe.isIdentity)
        for tool in EditTool.allCases {
            recipe.set(recipe.neutralValue(for: tool), for: tool)
        }
        #expect(recipe.isIdentity)
    }

    @Test func codableRoundTrip() throws {
        var recipe = EditRecipe()
        recipe.exposure = 0.7
        recipe.contrast = 1.2
        recipe.temperature = 7200
        recipe.vignette = 0.3

        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded == recipe)
    }

    @Test func applyPreservesExtent() {
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 48))
        var recipe = EditRecipe()
        recipe.exposure = 1.2
        recipe.contrast = 1.1
        recipe.shadows = 0.4
        recipe.sharpness = 0.3
        recipe.vignette = 0.5

        let output = recipe.apply(to: input)
        #expect(output.extent == input.extent)
    }

    // MARK: - Presets

    @Test func presetCountAndIdentity() {
        #expect(EditPreset.allCases.count == 19)
        #expect(EditPreset.original.recipe.isIdentity)
        #expect(EditPreset.allCases.allSatisfy { !$0.title.isEmpty })
    }

    @Test func nonOriginalPresetsChangeImage() {
        for preset in EditPreset.allCases where preset != .original {
            #expect(!preset.recipe.isIdentity, "预设 \(preset.title) 不应为空配方")
        }
    }

    @Test func monoPresetRemovesSaturation() {
        #expect(EditPreset.mono.recipe.saturation == 0)
        #expect(EditPreset.mono.recipe.contrast > 1)
    }

    @Test func allPresetsApplyAndPreserveExtent() {
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 32, height: 32))
        for preset in EditPreset.allCases {
            let output = preset.recipe.apply(to: input)
            #expect(output.extent == input.extent, "预设 \(preset.title) 改变了输出尺寸")
        }
    }

    // MARK: - Clarity & tool metadata

    @Test func clarityContributesToIdentityAndExtent() {
        var recipe = EditRecipe()
        recipe.clarity = 0.5
        #expect(!recipe.isIdentity)
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 32, height: 32))
        let output = recipe.apply(to: input)
        #expect(output.extent == input.extent)
        recipe.clarity = 0
        #expect(recipe.isIdentity)
    }

    @Test func toolMetadataIsComplete() {
        #expect(EditTool.allCases.count == 16)
        let neutralRecipe = EditRecipe()
        for tool in EditTool.allCases {
            #expect(!tool.title.isEmpty)
            #expect(!tool.symbol.isEmpty)
            #expect(tool.range.lowerBound < tool.range.upperBound)
            let neutral = neutralRecipe.neutralValue(for: tool)
            #expect(tool.range.contains(neutral))
            #expect(!tool.displayValue(neutral).isEmpty)
        }
    }

    @Test func noiseReductionClampsAndApplies() {
        var recipe = EditRecipe()
        #expect(recipe.isIdentity)
        recipe.set(99, for: .noiseReduction)
        #expect(recipe.noiseReduction == 1.0)
        #expect(!recipe.isIdentity)
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 60, height: 40))
        let output = recipe.apply(to: input)
        #expect(output.extent == input.extent)
    }

    @Test func clarityClampsToRange() {
        var recipe = EditRecipe()
        recipe.set(99, for: .clarity)
        #expect(recipe.clarity == 1.0)
        recipe.set(-5, for: .clarity)
        #expect(recipe.clarity == 0.0)
    }

    // MARK: - Crop, rotation & flip

    @Test func cropAspectProducesExpectedDimensions() {
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 120, height: 80))
        var recipe = EditRecipe()
        recipe.cropAspect = .square
        let square = recipe.apply(to: input)
        #expect(square.extent.width == 80)
        #expect(square.extent.height == 80)

        recipe.cropAspect = .portrait4x5
        let portrait = recipe.apply(to: input)
        #expect(portrait.extent.height == 80)
        #expect(portrait.extent.width == 64)
    }

    @Test func rotationSwapsDimensionsAndCycles() {
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 48))
        var recipe = EditRecipe()
        recipe.rotateQuarterTurns = 1
        let rotated = recipe.apply(to: input)
        #expect(rotated.extent.width == 48)
        #expect(rotated.extent.height == 64)

        recipe.rotateQuarterTurns = 2
        let half = recipe.apply(to: input)
        #expect(half.extent.width == 64)
        #expect(half.extent.height == 48)

        recipe.rotateQuarterTurns = 4
        #expect(!recipe.hasCropOrRotation)
        #expect(recipe.isIdentity)
    }

    @Test func flipAffectsIdentityAndCodable() throws {
        var recipe = EditRecipe()
        recipe.flipHorizontal = true
        #expect(!recipe.isIdentity)
        #expect(recipe.hasCropOrRotation)

        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded == recipe)

        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 30))
        let output = recipe.apply(to: input)
        #expect(output.extent.width == 40)
        #expect(output.extent.height == 30)
    }

    @Test func orientationMetadataIsComplete() {
        #expect(CropAspect.allCases.count == 9)
        for aspect in CropAspect.allCases {
            #expect(!aspect.title.isEmpty)
        }
        #expect(CropAspect.square.ratio == 1)
        #expect(CropAspect.original.ratio == nil)
        #expect(CropAspect.wide16x9.ratio != nil)
    }

    // MARK: - Grain

    @Test func grainContributesToIdentityAndExtent() {
        var recipe = EditRecipe()
        recipe.grain = 0.4
        #expect(!recipe.isIdentity)

        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 48, height: 32))
        let output = recipe.apply(to: input)
        #expect(output.extent == input.extent)

        recipe.set(99, for: .grain)
        #expect(recipe.grain == 1.0)
        recipe.set(-1, for: .grain)
        #expect(recipe.grain == 0.0)
        #expect(recipe.isIdentity)
    }

    @Test func filmPresetUsesGrain() {
        #expect(EditPreset.film.recipe.grain > 0)
        #expect(EditPreset.original.recipe.grain == 0)
        #expect(EditPreset.clean.recipe.grain == 0)
    }

    // MARK: - Preset intensity, portrait & watermark frames

    @Test func presetIntensityKeepsCropWatermarkAndPortrait() {
        var base = EditRecipe()
        base.cropAspect = .square
        base.watermark.style = .magazine
        base.portrait.smooth = 0.5

        let styled = base.applyingStyle(from: EditPreset.film.recipe, intensity: 0.5)
        #expect(styled.cropAspect == .square)
        #expect(styled.watermark.style == .magazine)
        #expect(styled.portrait.smooth == 0.5)
        #expect(styled.grain == EditPreset.film.recipe.grain * 0.5)

        let full = base.applyingStyle(from: EditPreset.film.recipe, intensity: 1)
        #expect(full.exposure == EditPreset.film.recipe.exposure)
        #expect(full.cropAspect == .square)
    }

    @Test func portraitSettingsContributeToRecipeAndCodable() throws {
        var recipe = EditRecipe()
        #expect(recipe.portrait.isIdentity)
        #expect(!recipe.hasPortrait)
        #expect(recipe.isIdentity)

        recipe.portrait = .oneTapBeauty
        #expect(!recipe.portrait.isIdentity)
        #expect(recipe.hasPortrait)
        #expect(!recipe.isIdentity)

        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded == recipe)
        #expect(decoded.portrait.smooth > 0)
    }

    @Test func liveFrameUnsupportedFeatureDetection() {
        var colorOnly = EditRecipe()
        colorOnly.exposure = 0.5
        colorOnly.logProfile = .appleLog
        #expect(!colorOnly.hasLiveFrameUnsupportedFeatures)

        var crop = EditRecipe()
        crop.cropAspect = .square
        #expect(crop.hasLiveFrameUnsupportedFeatures)

        var backdrop = EditRecipe()
        backdrop.backdrop.style = .blur
        #expect(backdrop.hasLiveFrameUnsupportedFeatures)

        var watermark = EditRecipe()
        watermark.watermark.style = .white
        #expect(watermark.hasLiveFrameUnsupportedFeatures)

        var overlay = EditRecipe()
        overlay.overlays = [TextOverlay(text: "测试")]
        #expect(overlay.hasLiveFrameUnsupportedFeatures)

        var grain = EditRecipe()
        grain.grain = 0.4
        #expect(grain.hasLiveFrameUnsupportedFeatures)

        var local = EditRecipe()
        local.local.exposure = 0.6
        #expect(local.hasLiveFrameUnsupportedFeatures)
    }

    @Test func liveFrameSkipsGrainAndWatermark() {
        var recipe = EditRecipe()
        recipe.grain = 1
        recipe.exposure = 0.4
        recipe.watermark.style = .polaroid
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 30))
        let frame = recipe.applyingLiveFrame(to: input, face: nil)
        #expect(frame.extent == input.extent)

        var style = EditRecipe()
        style.grain = 1
        let graded = EditRecipe().applyingStyle(from: style, intensity: 0.2)
        #expect(abs(graded.grain - 0.2) < 0.0001)
    }

    @Test func watermarkFrameStylesAreComplete() {
        #expect(WatermarkFrameStyle.allCases.count == 8)
        for style in WatermarkFrameStyle.allCases {
            #expect(!style.title.isEmpty)
            #expect(!style.subtitle.isEmpty)
        }
    }

    // MARK: - V9 tools: hue, glow, straighten, overlays

    @Test func hueAndGlowContributeToIdentityAndExtent() {
        var recipe = EditRecipe()
        recipe.hue = 45
        #expect(!recipe.isIdentity)
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 36, height: 28))
        let hueOut = recipe.apply(to: input)
        #expect(hueOut.extent == input.extent)

        recipe.hue = 0
        recipe.glow = 0.6
        #expect(!recipe.isIdentity)
        let glowOut = recipe.apply(to: input)
        #expect(glowOut.extent == input.extent)

        recipe.set(999, for: .hue)
        #expect(recipe.hue == 180)
        recipe.set(-999, for: .hue)
        #expect(recipe.hue == -180)
    }

    @Test func straightenAndOverlaysContributeToRecipe() throws {
        var recipe = EditRecipe()
        recipe.straighten = 6
        #expect(!recipe.isIdentity)
        #expect(recipe.hasCropOrRotation)
        let input = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 60, height: 40))
        let straightened = recipe.apply(to: input)
        #expect(straightened.extent == input.extent)

        recipe.straighten = 0
        recipe.overlays = [
            TextOverlay(
                text: "郑州 · 2026",
                fontStyle: .serif,
                color: .yellow,
                fontSize: 0.12,
                position: OverlayPosition(x: 0.2, y: 0.8),
                rotationDegrees: -12,
                hasBackground: true
            )
        ]
        #expect(recipe.hasOverlays)
        #expect(!recipe.isIdentity)

        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded == recipe)
        #expect(decoded.overlays.first?.text == "郑州 · 2026")

        var liveRecipe = recipe
        liveRecipe.grain = 1
        liveRecipe.watermark.style = .magazine
        let live = liveRecipe.applyingLiveFrame(to: input, face: nil)
        #expect(live.extent == input.extent)
        let normalized = liveRecipe
        #expect(normalized.hasOverlays)
    }

    @Test func overlayLimitsClampAndStickerPresetsAreComplete() {
        let position = OverlayPosition(x: -3, y: 9)
        #expect(position.x == 0.04)
        #expect(position.y == 0.96)

        let longText = String(repeating: "字", count: 90)
        let clamped = TextOverlay(
            text: longText,
            fontSize: 9,
            position: OverlayPosition(x: 0.5, y: 0.5),
            rotationDegrees: 100
        ).clamped()
        #expect(clamped.text.count == 60)
        #expect(clamped.fontSize == 0.20)
        #expect(clamped.rotationDegrees == 45)

        #expect(StickerPreset.all.count >= 8)
        #expect(StickerPreset.all.allSatisfy { !$0.title.isEmpty && !$0.emoji.isEmpty })
        #expect(OverlayFontStyle.allCases.count == 4)
        #expect(OverlayFontStyle.allCases.allSatisfy { !$0.title.isEmpty && !$0.symbol.isEmpty })
        #expect(OverlayColor.allCases.count == 8)
        #expect(OverlayColor.allCases.allSatisfy { !$0.title.isEmpty })
    }

    @Test func overlayComposerDrawsOntoImage() {
        let canvas = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 90)).image { context in
            UIColor(red: 0.2, green: 0.3, blue: 0.45, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 120, height: 90))
        }
        let overlays = [
            TextOverlay(text: "Hello", fontStyle: .rounded, color: .white, fontSize: 0.14, hasBackground: true),
            TextOverlay(text: "✨", fontSize: 0.18, position: OverlayPosition(x: 0.75, y: 0.25), isSticker: true)
        ]
        let output = OverlayComposer.render(canvas, overlays: overlays)
        #expect(output.size == canvas.size)
        #expect(output.pngData() != canvas.pngData())
    }

    @Test func presetCategoriesCoverAllPresets() {
        #expect(PresetCategory.allCases.count == 5)
        #expect(EditPreset.original.category == .all)
        let nonOriginal = EditPreset.allCases.filter { $0 != .original }
        #expect(nonOriginal.allSatisfy { $0.category != .all })
        for category in PresetCategory.allCases {
            #expect(!category.title.isEmpty)
        }
        #expect(EditPreset.allCases.filter { $0.category == .portrait }.count >= 4)
        #expect(EditPreset.allCases.filter { $0.category == .film }.count >= 5)
    }

    @Test func portraitMakeupAndPresetKindsAreComplete() {
        #expect(PortraitPresetKind.allCases.count == 3)
        #expect(PortraitPresetKind.allCases.allSatisfy { !$0.title.isEmpty && !$0.subtitle.isEmpty })
        #expect(LipColor.allCases.count == 5)
        #expect(LipColor.allCases.allSatisfy { !$0.title.isEmpty })

        #expect(!PortraitSettings.oneTapBeauty.isIdentity)
        let refined = PortraitPresetKind.refined.settings
        #expect(refined.lipTint > 0)
        #expect(refined.blush > 0)
        #expect(refined.jawline > 0)
        #expect(!refined.isIdentity)
        let clear = PortraitPresetKind.clear.settings
        #expect(clear.whiten > 0)
        #expect(!clear.isIdentity)
    }

    @Test func watermarkSubtitleRoundTrips() throws {
        var recipe = EditRecipe()
        recipe.watermark.style = .magazine
        recipe.watermark.text = "PHOTO DAILY"
        recipe.watermark.subtitle = "郑州 · 2026"
        recipe.watermark.alignment = .left
        #expect(recipe.hasWatermark)
        let data = try JSONEncoder().encode(recipe)
        let decoded = try JSONDecoder().decode(EditRecipe.self, from: data)
        #expect(decoded.watermark.subtitle == "郑州 · 2026")
        #expect(decoded == recipe)
    }

    // MARK: - Collage

    @Test func collageTemplatesMatchImageCounts() {
        for template in CollageTemplate.allCases {
            #expect(!template.title.isEmpty)
            #expect(!template.subtitle.isEmpty)
            for count in template.imageCountRange {
                let slots = template.slots(count: count)
                #expect(slots.count == count, "\(template.title) 在 \(count) 张时槽位数量不匹配")
                for slot in slots {
                    #expect(slot.minX >= -0.001 && slot.maxX <= 1.001, "\(template.title) 槽位横向越界")
                    #expect(slot.minY >= -0.001 && slot.maxY <= 1.001, "\(template.title) 槽位纵向越界")
                    #expect(slot.width > 0.01 && slot.height > 0.01, "\(template.title) 槽位尺寸过小")
                }
            }
        }
    }

    @Test func collageComposerRendersExpectedAspect() {
        let images = (0..<3).map { _ in
            UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
                UIColor.systemOrange.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
            }
        }
        for template in CollageTemplate.allCases where template.supports(count: 3) {
            let output = CollageComposer.render(template: template, images: images, targetWidth: 600)
            #expect(output != nil, "\(template.title) 渲染失败")
            if let output {
                let ratio = output.size.width / output.size.height
                #expect(abs(ratio - template.canvasAspect) < 0.02, "\(template.title) 画幅比例错误")
            }
        }
    }

    @Test func collageRenderRunsOffMainThread() async {
        let images = (0..<3).map { index in
            UIGraphicsImageRenderer(size: CGSize(width: 80, height: 60)).image { context in
                UIColor(red: 0.2 * CGFloat(index + 1), green: 0.4, blue: 0.6, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: 0, width: 80, height: 60))
            }
        }
        let box = CollageTestImageBox(images)
        let size = await Task.detached {
            CollageComposer.render(template: .grid4, images: box.images, targetWidth: 300)?.size
        }.value
        #expect(size == CGSize(width: 300, height: 300))
    }

    @Test func collageStyleClampsAndChangesLayout() {
        var style = CollageStyle(gapScale: 9, cornerScale: -2, palette: .blush)
        let clamped = style.clamped()
        #expect(clamped.gapScale == 2.0)
        #expect(clamped.cornerScale == 0)
        #expect(clamped.palette == .blush)
        #expect(CollageStyle().clamped() == CollageStyle())

        let tight = CollageTemplate.hero.slots(count: 3, gapScale: 0.3)
        let wide = CollageTemplate.hero.slots(count: 3, gapScale: 2.0)
        #expect(tight.count == 3 && wide.count == 3)
        #expect(tight != wide, "间距倍率应改变槽位布局")

        #expect(CollagePalette.allCases.count == 7)
        #expect(CollagePalette.allCases.allSatisfy { !$0.title.isEmpty })
        let template = CollageTemplate.grid4
        #expect(CollageStyle(palette: .night).backgroundColor(for: template) == CollagePalette.night.color)
        #expect(CollageStyle(palette: .original).backgroundColor(for: template) == template.backgroundColor)
    }

    @Test func collageComposerHonorsStyle() {
        let images = (0..<4).map { _ in
            UIGraphicsImageRenderer(size: CGSize(width: 50, height: 40)).image { context in
                UIColor.systemTeal.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 50, height: 40))
            }
        }
        let styled = CollageStyle(gapScale: 1.8, cornerScale: 0, palette: .night)
        let output = CollageComposer.render(
            template: .grid4,
            images: images,
            targetWidth: 720,
            style: styled
        )
        #expect(output != nil)
        if let output {
            #expect(abs(output.size.width / output.size.height - 1) < 0.02)
            if let cgImage = output.cgImage {
                // 统一转为 RGBA8 再采样，避免受 CGImage 原始字节序影响。
                let width = cgImage.width
                let height = cgImage.height
                var pixels = [UInt8](repeating: 0, count: width * height * 4)
                let colorSpace = CGColorSpaceCreateDeviceRGB()
                let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
                    guard let context = CGContext(
                        data: buffer.baseAddress,
                        width: width,
                        height: height,
                        bitsPerComponent: 8,
                        bytesPerRow: width * 4,
                        space: colorSpace,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                    ) else { return false }
                    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
                    return true
                }
                if drawn {
                    // 画布正中心位于四宫格的横纵间距交叉处，应显示自定义墨黑背景。
                    let offset = ((height / 2) * width + width / 2) * 4
                    let r = pixels[offset], g = pixels[offset + 1], b = pixels[offset + 2]
                    #expect(r < 40 && g < 40 && b < 40, "自定义背景色未生效：\(r),\(g),\(b)")
                }
            }
        }
    }
}
