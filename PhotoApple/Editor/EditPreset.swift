import Foundation

/// 滤镜分类（用于滤镜面板顶部的分组胶囊）。
nonisolated enum PresetCategory: String, CaseIterable, Identifiable, Sendable {
    case all
    case portrait
    case film
    case landscape
    case mono

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .portrait: return "人像"
        case .film: return "胶片"
        case .landscape: return "风景"
        case .mono: return "黑白"
        }
    }
}

/// 内置氛围滤镜 / 一键出片预设：本质是一组 EditRecipe 调色参数，可叠加人像、裁剪与水印，并支持强度调节。
nonisolated enum EditPreset: String, CaseIterable, Identifiable, Sendable {
    case original
    case clean
    case film
    case fuji
    case ccd
    case soft
    case flash
    case sunset
    case blueHour
    case mint
    case cream
    case retro
    case cinematic
    case polaroid
    case night
    case peach
    case forest
    case mono
    case punch

    var id: String { rawValue }

    /// 滤镜所属分类，用于滤镜面板顶部的分组胶囊。
    var category: PresetCategory {
        switch self {
        case .clean, .soft, .cream, .peach:
            return .portrait
        case .film, .fuji, .ccd, .flash, .retro, .polaroid:
            return .film
        case .sunset, .blueHour, .mint, .cinematic, .night, .forest, .punch:
            return .landscape
        case .mono:
            return .mono
        case .original:
            return .all
        }
    }

    var title: String {
        switch self {
        case .original: return "原片"
        case .clean: return "通透"
        case .film: return "胶片"
        case .fuji: return "富士"
        case .ccd: return "CCD"
        case .soft: return "柔光"
        case .flash: return "直闪"
        case .sunset: return "落日"
        case .blueHour: return "蓝调"
        case .mint: return "薄荷"
        case .cream: return "奶油"
        case .retro: return "复古"
        case .cinematic: return "电影"
        case .polaroid: return "拍立得"
        case .night: return "夜色"
        case .peach: return "蜜桃"
        case .forest: return "森系"
        case .mono: return "黑白"
        case .punch: return "浓郁"
        }
    }

    var recipe: EditRecipe {
        switch self {
        case .original:
            return EditRecipe()

        case .clean:
            var recipe = EditRecipe()
            recipe.exposure = 0.15
            recipe.contrast = 1.08
            recipe.saturation = 1.06
            recipe.vibrance = 0.20
            recipe.highlights = 0.15
            recipe.shadows = 0.25
            recipe.clarity = 0.20
            recipe.sharpness = 0.25
            return recipe

        case .film:
            var recipe = EditRecipe()
            recipe.exposure = 0.02
            recipe.contrast = 0.92
            recipe.saturation = 0.82
            recipe.vibrance = 0.12
            recipe.temperature = 6900
            recipe.tint = 0.04
            recipe.highlights = 0.22
            recipe.shadows = 0.22
            recipe.vignette = 0.35
            recipe.clarity = 0.10
            recipe.sharpness = 0.15
            recipe.grain = 0.28
            recipe.fade = 0.14
            return recipe

        case .fuji:
            var recipe = EditRecipe()
            recipe.exposure = 0.10
            recipe.contrast = 0.96
            recipe.saturation = 0.90
            recipe.vibrance = 0.18
            recipe.temperature = 7000
            recipe.tint = 0.07
            recipe.highlights = 0.25
            recipe.shadows = 0.25
            recipe.clarity = 0.08
            recipe.glow = 0.18
            recipe.fade = 0.20
            recipe.grain = 0.18
            recipe.vignette = 0.12
            return recipe

        case .ccd:
            var recipe = EditRecipe()
            recipe.exposure = 0.08
            recipe.contrast = 1.12
            recipe.saturation = 1.14
            recipe.vibrance = 0.22
            recipe.temperature = 6100
            recipe.tint = -0.03
            recipe.highlights = -0.08
            recipe.shadows = 0.08
            recipe.clarity = 0.16
            recipe.sharpness = 0.28
            recipe.vignette = 0.22
            recipe.grain = 0.14
            recipe.fade = 0.04
            return recipe

        case .soft:
            var recipe = EditRecipe()
            recipe.exposure = 0.18
            recipe.contrast = 0.94
            recipe.saturation = 0.96
            recipe.vibrance = 0.12
            recipe.temperature = 6800
            recipe.highlights = 0.28
            recipe.shadows = 0.20
            recipe.clarity = 0.05
            recipe.glow = 0.55
            recipe.fade = 0.12
            recipe.grain = 0.05
            recipe.vignette = 0.08
            return recipe

        case .flash:
            var recipe = EditRecipe()
            recipe.exposure = 0.14
            recipe.contrast = 1.12
            recipe.saturation = 1.08
            recipe.vibrance = 0.16
            recipe.temperature = 6000
            recipe.tint = -0.04
            recipe.highlights = -0.10
            recipe.shadows = -0.05
            recipe.clarity = 0.24
            recipe.sharpness = 0.32
            recipe.vignette = 0.18
            recipe.grain = 0.06
            return recipe

        case .sunset:
            var recipe = EditRecipe()
            recipe.exposure = 0.08
            recipe.contrast = 1.04
            recipe.saturation = 1.12
            recipe.vibrance = 0.24
            recipe.temperature = 7700
            recipe.tint = 0.08
            recipe.highlights = 0.18
            recipe.shadows = 0.16
            recipe.clarity = 0.10
            recipe.glow = 0.38
            recipe.vignette = 0.16
            recipe.grain = 0.06
            recipe.fade = 0.05
            return recipe

        case .blueHour:
            var recipe = EditRecipe()
            recipe.exposure = -0.04
            recipe.contrast = 1.08
            recipe.saturation = 0.94
            recipe.vibrance = 0.14
            recipe.temperature = 5000
            recipe.tint = -0.08
            recipe.highlights = -0.10
            recipe.shadows = 0.22
            recipe.clarity = 0.12
            recipe.sharpness = 0.15
            recipe.vignette = 0.28
            recipe.grain = 0.10
            recipe.fade = 0.04
            return recipe

        case .mint:
            var recipe = EditRecipe()
            recipe.exposure = 0.12
            recipe.contrast = 0.98
            recipe.saturation = 1.04
            recipe.vibrance = 0.18
            recipe.temperature = 5800
            recipe.tint = 0.14
            recipe.highlights = 0.22
            recipe.shadows = 0.20
            recipe.clarity = 0.08
            recipe.glow = 0.14
            recipe.grain = 0.04
            return recipe

        case .cream:
            var recipe = EditRecipe()
            recipe.exposure = 0.15
            recipe.contrast = 0.92
            recipe.saturation = 0.90
            recipe.vibrance = 0.12
            recipe.temperature = 6900
            recipe.tint = 0.04
            recipe.highlights = 0.26
            recipe.shadows = 0.26
            recipe.clarity = 0.06
            recipe.glow = 0.35
            recipe.fade = 0.18
            recipe.grain = 0.07
            return recipe

        case .retro:
            var recipe = EditRecipe()
            recipe.exposure = 0.04
            recipe.contrast = 0.96
            recipe.saturation = 0.82
            recipe.vibrance = 0.10
            recipe.temperature = 7100
            recipe.tint = 0.05
            recipe.highlights = 0.15
            recipe.shadows = 0.15
            recipe.clarity = 0.08
            recipe.sharpness = 0.10
            recipe.vignette = 0.36
            recipe.grain = 0.34
            recipe.fade = 0.30
            recipe.glow = 0.10
            return recipe

        case .cinematic:
            var recipe = EditRecipe()
            recipe.exposure = 0.02
            recipe.contrast = 1.12
            recipe.saturation = 0.90
            recipe.vibrance = 0.14
            recipe.temperature = 6300
            recipe.tint = -0.05
            recipe.highlights = -0.15
            recipe.shadows = 0.26
            recipe.clarity = 0.20
            recipe.sharpness = 0.18
            recipe.vignette = 0.35
            recipe.grain = 0.16
            recipe.fade = 0.08
            return recipe

        case .polaroid:
            var recipe = EditRecipe()
            recipe.exposure = 0.10
            recipe.contrast = 0.92
            recipe.saturation = 0.88
            recipe.vibrance = 0.10
            recipe.temperature = 7000
            recipe.tint = 0.03
            recipe.highlights = 0.30
            recipe.shadows = 0.30
            recipe.clarity = 0.06
            recipe.glow = 0.28
            recipe.fade = 0.26
            recipe.grain = 0.12
            recipe.vignette = 0.14
            return recipe

        case .night:
            var recipe = EditRecipe()
            recipe.exposure = 0.05
            recipe.contrast = 1.14
            recipe.saturation = 0.92
            recipe.vibrance = 0.20
            recipe.temperature = 5600
            recipe.tint = -0.04
            recipe.highlights = -0.20
            recipe.shadows = 0.34
            recipe.clarity = 0.15
            recipe.sharpness = 0.20
            recipe.vignette = 0.40
            recipe.grain = 0.18
            return recipe

        case .peach:
            var recipe = EditRecipe()
            recipe.exposure = 0.12
            recipe.contrast = 1.00
            recipe.saturation = 1.05
            recipe.vibrance = 0.22
            recipe.temperature = 6800
            recipe.tint = 0.05
            recipe.highlights = 0.20
            recipe.shadows = 0.22
            recipe.clarity = 0.08
            recipe.glow = 0.32
            recipe.fade = 0.08
            recipe.grain = 0.05
            return recipe

        case .forest:
            var recipe = EditRecipe()
            recipe.exposure = 0.05
            recipe.contrast = 1.02
            recipe.saturation = 0.90
            recipe.vibrance = 0.15
            recipe.temperature = 5900
            recipe.tint = 0.12
            recipe.highlights = 0.20
            recipe.shadows = 0.25
            recipe.clarity = 0.12
            recipe.sharpness = 0.10
            recipe.vignette = 0.20
            recipe.grain = 0.10
            recipe.fade = 0.06
            return recipe

        case .mono:
            var recipe = EditRecipe()
            recipe.exposure = 0.05
            recipe.contrast = 1.18
            recipe.saturation = 0
            recipe.clarity = 0.15
            recipe.sharpness = 0.30
            recipe.vignette = 0.25
            recipe.grain = 0.18
            recipe.fade = 0.04
            return recipe

        case .punch:
            var recipe = EditRecipe()
            recipe.contrast = 1.22
            recipe.saturation = 1.22
            recipe.vibrance = 0.30
            recipe.clarity = 0.25
            recipe.sharpness = 0.35
            recipe.vignette = 0.20
            recipe.grain = 0.08
            return recipe
        }
    }
}