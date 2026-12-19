import Foundation

/// 内置滤镜预设：本质是一组 EditRecipe 参数，可在其基础上继续微调。
nonisolated enum EditPreset: String, CaseIterable, Identifiable, Sendable {
    case original
    case clean
    case film
    case mono
    case cool
    case warm
    case punch

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "原片"
        case .clean: return "通透"
        case .film: return "胶片"
        case .mono: return "黑白"
        case .cool: return "冷调"
        case .warm: return "暖阳"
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
            recipe.vibrance = 0.2
            recipe.highlights = 0.15
            recipe.shadows = 0.25
            recipe.clarity = 0.2
            recipe.sharpness = 0.25
            return recipe

        case .film:
            var recipe = EditRecipe()
            recipe.contrast = 0.92
            recipe.saturation = 0.8
            recipe.vibrance = 0.1
            recipe.temperature = 6900
            recipe.highlights = 0.2
            recipe.shadows = 0.2
            recipe.vignette = 0.35
            recipe.clarity = 0.1
            recipe.sharpness = 0.15
            recipe.grain = 0.28
            return recipe

        case .mono:
            var recipe = EditRecipe()
            recipe.exposure = 0.05
            recipe.contrast = 1.18
            recipe.saturation = 0
            recipe.clarity = 0.15
            recipe.sharpness = 0.3
            recipe.vignette = 0.25
            recipe.grain = 0.18
            return recipe

        case .cool:
            var recipe = EditRecipe()
            recipe.temperature = 5200
            recipe.contrast = 1.06
            recipe.saturation = 1.02
            recipe.vibrance = 0.15
            recipe.shadows = 0.15
            recipe.clarity = 0.1
            recipe.grain = 0.06
            return recipe

        case .warm:
            var recipe = EditRecipe()
            recipe.temperature = 7600
            recipe.exposure = 0.1
            recipe.contrast = 1.05
            recipe.saturation = 1.1
            recipe.vibrance = 0.2
            recipe.highlights = 0.1
            recipe.clarity = 0.1
            recipe.grain = 0.08
            return recipe

        case .punch:
            var recipe = EditRecipe()
            recipe.contrast = 1.22
            recipe.saturation = 1.22
            recipe.vibrance = 0.3
            recipe.clarity = 0.25
            recipe.sharpness = 0.35
            recipe.vignette = 0.2
            recipe.grain = 0.08
            return recipe
        }
    }
}