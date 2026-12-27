import Foundation
import simd

/// 内置电影感创意 LUT。采用确定性解析变换生成 33 点立方体，无需额外资源文件。
nonisolated enum BuiltInLUT: String, CaseIterable, Identifiable, Sendable {
    case tealOrange
    case kodakFilm
    case fujiClassic
    case bleachBypass
    case cyberNeon
    case warmHongKong
    case glacier
    case silverMono
    case noirMono
    case japaneseSoft
    case wasteland
    case sunsetGold

    var id: String { "builtin.\(rawValue)" }

    var title: String {
        switch self {
        case .tealOrange: return "青橙电影"
        case .kodakFilm: return "柯达胶片"
        case .fujiClassic: return "富士经典"
        case .bleachBypass: return "漂白旁路"
        case .cyberNeon: return "赛博霓虹"
        case .warmHongKong: return "暖调港风"
        case .glacier: return "冰川冷调"
        case .silverMono: return "银盐黑白"
        case .noirMono: return "高反差黑白"
        case .japaneseSoft: return "日系柔雾"
        case .wasteland: return "废土黄沙"
        case .sunsetGold: return "落日熔金"
        }
    }

    var subtitle: String {
        switch self {
        case .tealOrange: return "冷影暖高 · 好莱坞商业大片"
        case .kodakFilm: return "暖调颗粒感 · 经典彩色负片"
        case .fujiClassic: return "青绿冷影 · 低饱和纪实"
        case .bleachBypass: return "高反差低饱和 · 战争史诗"
        case .cyberNeon: return "洋红影调 · 霓虹高光"
        case .warmHongKong: return "暖黄绿调 · 复古港片"
        case .glacier: return "干净蓝调 · 冷冽通透"
        case .silverMono: return "中性黑白 · 细腻灰阶"
        case .noirMono: return "强烈反差 · 黑色电影"
        case .japaneseSoft: return "低对比空气感 · 暖白肤色"
        case .wasteland: return "黄沙低饱和 · 废土末日"
        case .sunsetGold: return "金色高光 · 浓郁落日"
        }
    }

    var symbol: String {
        switch self {
        case .tealOrange: return "circle.lefthalf.filled"
        case .kodakFilm: return "film"
        case .fujiClassic: return "camera.filters"
        case .bleachBypass: return "drop.halffull"
        case .cyberNeon: return "sparkles"
        case .warmHongKong: return "sun.haze"
        case .glacier: return "snowflake"
        case .silverMono: return "circle.righthalf.filled"
        case .noirMono: return "moonphase.waning.crescent"
        case .japaneseSoft: return "cloud.sun"
        case .wasteland: return "desert"
        case .sunsetGold: return "sunset"
        }
    }

    func makeCube(dimension: Int = 33) -> LUTCube {
        let n = max(dimension, 2)
        var values = [Float](repeating: 0, count: n * n * n * 4)
        let denominator = Double(n - 1)
        var offset = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let input = SIMD3<Double>(
                        Double(r) / denominator,
                        Double(g) / denominator,
                        Double(b) / denominator
                    )
                    let output = transform(input)
                    values[offset] = Float(clamp01(output.x))
                    values[offset + 1] = Float(clamp01(output.y))
                    values[offset + 2] = Float(clamp01(output.z))
                    values[offset + 3] = 1
                    offset += 4
                }
            }
        }
        return LUTCube(name: title, dimension: n, rgba: values)
    }

    /// 纯函数调色公式，便于单测与性能调优。
    func transform(_ rgb: SIMD3<Double>) -> SIMD3<Double> {
        switch self {
        case .tealOrange:
            var c = contrast(rgb, 1.15, pivot: 0.48)
            c = smoothContrast(c, 0.28)
            let l = luma(c)
            let shadow = pow(max(1 - l, 0), 1.6)
            let highlight = pow(max(l, 0), 1.4)
            c += SIMD3<Double>(-0.050, 0.024, 0.060) * shadow
            c += SIMD3<Double>(0.080, 0.030, -0.060) * highlight
            c = saturate(c, 1.17)
            return contrast(c, 1.03, pivot: 0.5)

        case .kodakFilm:
            var c = lift(rgb, 0.022)
            c = contrast(c, 1.10, pivot: 0.47)
            let l = luma(c)
            let highlight = smoothstep(0.38, 1.0, l)
            let shadow = 1 - smoothstep(0.0, 0.55, l)
            c += SIMD3<Double>(0.050, 0.018, -0.040) * highlight
            c += SIMD3<Double>(-0.012, 0.020, 0.008) * shadow
            c = saturate(c, 1.05)
            c.x *= 1.025
            c.z *= 0.985
            return c

        case .fujiClassic:
            var c = contrast(rgb, 1.08, pivot: 0.5)
            c = saturate(c, 0.87)
            let l = luma(c)
            c += SIMD3<Double>(-0.028, 0.012, 0.028) * (1 - l)
            c += SIMD3<Double>(0.015, 0.022, -0.018) * l
            c.x *= 0.975
            c = lift(c, 0.012)
            return c

        case .bleachBypass:
            var c = saturate(rgb, 0.34)
            c = contrast(c, 1.36, pivot: 0.45)
            c = smoothContrast(c, 0.42)
            return c

        case .cyberNeon:
            var c = contrast(rgb, 1.20, pivot: 0.48)
            let l = luma(c)
            let shadow = pow(max(1 - l, 0), 1.8)
            let highlight = pow(max(l, 0), 1.5)
            c += SIMD3<Double>(0.115, -0.045, 0.135) * shadow
            c += SIMD3<Double>(-0.030, 0.070, 0.110) * highlight
            c = saturate(c, 1.42)
            return contrast(c, 1.04, pivot: 0.5)

        case .warmHongKong:
            var c = lift(rgb, 0.038)
            c = contrast(c, 1.07, pivot: 0.46)
            c = saturate(c, 0.92)
            let l = luma(c)
            c += SIMD3<Double>(0.085, 0.040, -0.055) * l
            c += SIMD3<Double>(-0.018, 0.025, 0.020) * (1 - l)
            return gain(c, 0.02)

        case .glacier:
            var c = contrast(rgb, 1.13, pivot: 0.48)
            c = saturate(c, 0.95)
            let l = luma(c)
            c += SIMD3<Double>(-0.050, -0.010, 0.075) * (1 - l)
            c += SIMD3<Double>(-0.022, 0.002, 0.038) * l
            c.z *= 1.05
            return c

        case .silverMono:
            let l = luma(rgb)
            var mono = SIMD3<Double>(l, l, l)
            mono = contrast(mono, 1.18, pivot: 0.46)
            mono = smoothContrast(mono, 0.18)
            mono += SIMD3<Double>(-0.006, 0.0, 0.010)
            return lift(mono, 0.010)

        case .noirMono:
            let l = luma(rgb)
            var mono = SIMD3<Double>(l, l, l)
            mono = contrast(mono, 1.52, pivot: 0.43)
            mono = smoothContrast(mono, 0.5)
            mono += SIMD3<Double>(-0.012, -0.004, 0.014)
            mono = lift(mono, -0.025)
            return mono

        case .japaneseSoft:
            var c = lift(rgb, 0.055)
            c = contrast(c, 0.90, pivot: 0.5)
            c = saturate(c, 0.85)
            let l = luma(c)
            c += SIMD3<Double>(0.050, 0.014, 0.018) * l
            c += SIMD3<Double>(0.000, 0.018, 0.032) * (1 - l)
            return c

        case .wasteland:
            var c = saturate(rgb, 0.60)
            c = contrast(c, 1.22, pivot: 0.46)
            c = smoothContrast(c, 0.32)
            let l = luma(c)
            c.x *= 1.09
            c.y *= 1.02
            c.z *= 0.78
            c += SIMD3<Double>(0.035, 0.030, 0.0) * (1 - l)
            return c

        case .sunsetGold:
            var c = contrast(rgb, 1.14, pivot: 0.46)
            let l = luma(c)
            c += SIMD3<Double>(0.085, 0.048, -0.052) * pow(max(l, 0), 1.3)
            c += SIMD3<Double>(-0.020, -0.004, 0.055) * pow(max(1 - l, 0), 2.0)
            c = saturate(c, 1.20)
            return c
        }
    }

    // MARK: - Color helpers

    private func clamp01(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    private func luma(_ rgb: SIMD3<Double>) -> Double {
        0.2126 * rgb.x + 0.7152 * rgb.y + 0.0722 * rgb.z
    }

    private func saturate(_ rgb: SIMD3<Double>, _ amount: Double) -> SIMD3<Double> {
        let l = luma(rgb)
        return SIMD3<Double>(
            l + (rgb.x - l) * amount,
            l + (rgb.y - l) * amount,
            l + (rgb.z - l) * amount
        )
    }

    private func contrast(_ rgb: SIMD3<Double>, _ amount: Double, pivot: Double) -> SIMD3<Double> {
        SIMD3<Double>(
            pivot + (rgb.x - pivot) * amount,
            pivot + (rgb.y - pivot) * amount,
            pivot + (rgb.z - pivot) * amount
        )
    }

    private func lift(_ rgb: SIMD3<Double>, _ amount: Double) -> SIMD3<Double> {
        SIMD3<Double>(
            rgb.x * (1 - amount) + amount,
            rgb.y * (1 - amount) + amount,
            rgb.z * (1 - amount) + amount
        )
    }

    private func gain(_ rgb: SIMD3<Double>, _ amount: Double) -> SIMD3<Double> {
        rgb * (1 + amount)
    }

    private func smoothContrast(_ rgb: SIMD3<Double>, _ strength: Double) -> SIMD3<Double> {
        func curve(_ x: Double) -> Double {
            let c = clamp01(x)
            let s = c * c * (3 - 2 * c)
            return c * (1 - strength) + s * strength
        }
        return SIMD3<Double>(curve(rgb.x), curve(rgb.y), curve(rgb.z))
    }

    private func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        let t = clamp01((x - edge0) / max(edge1 - edge0, 1e-6))
        return t * t * (3 - 2 * t)
    }
}