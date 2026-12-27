import Foundation
import simd

/// 专业相机 Log 伽马曲线。参数取自各厂商公开白皮书 / 数据手册，独立于 UI 与 Core Image。
nonisolated enum LogProfile: String, CaseIterable, Identifiable, Codable, Sendable {
    case appleLog
    case sLog3
    case vLog
    case cLog3
    case dLog
    case fLog2

    var id: String { rawValue }

    /// 完整名称（面板胶囊与无障碍标签使用）。
    var title: String {
        switch self {
        case .appleLog: return "Apple Log"
        case .sLog3: return "Sony S-Log3"
        case .vLog: return "Panasonic V-Log"
        case .cLog3: return "Canon C-Log3"
        case .dLog: return "DJI D-Log"
        case .fLog2: return "Fujifilm F-Log2"
        }
    }

    /// 短名称（窄胶囊内使用）。
    var shortTitle: String {
        switch self {
        case .appleLog: return "Apple Log"
        case .sLog3: return "S-Log3"
        case .vLog: return "V-Log"
        case .cLog3: return "C-Log3"
        case .dLog: return "D-Log"
        case .fLog2: return "F-Log2"
        }
    }

    /// 对应的色域名称。
    var gamut: String {
        switch self {
        case .appleLog: return "BT.2020"
        case .sLog3: return "S-Gamut3.Cine"
        case .vLog: return "V-Gamut"
        case .cLog3: return "Cinema Gamut"
        case .dLog: return "D-Gamut"
        case .fLog2: return "F-Gamut"
        }
    }

    /// 适用机型说明。
    var deviceHint: String {
        switch self {
        case .appleLog: return "iPhone 15 Pro 及后续 Pro 机型"
        case .sLog3: return "Sony Alpha / FX / Venice"
        case .vLog: return "Panasonic Lumix / S 系列"
        case .cLog3: return "Canon Cinema EOS / EOS R"
        case .dLog: return "DJI Ronin / Mavic / Osmo"
        case .fLog2: return "Fujifilm X-H2S / GFX 等"
        }
    }

    var summary: String {
        "\(gamut) 广色域 · \(deviceHint)"
    }

    /// 18% 中灰在该 Log 曲线下的编码值（0...1），用于文档化与测试。
    var middleGrayCode: Double {
        LogCurve.encode(0.18, profile: self)
    }
}

/// 各 Log 曲线的编解码公式。默认归一化到 0...1 全范围编码值。
nonisolated enum LogCurve {
    // MARK: - Apple Log (Apple Log Profile White Paper, Sept 2023)

    private static let appleR0 = -0.05641088
    private static let appleRt = 0.01
    private static let appleC = 47.28711236
    private static let appleBeta = 0.00964052
    private static let appleGamma = 0.08550479
    private static let appleDelta = 0.69336945

    private static var applePt: Double { appleC * pow(appleRt - appleR0, 2) }

    // MARK: - Decode（编码值 → 场景线性反射率）

    static func decode(_ signal: Double, profile: LogProfile) -> Double {
        switch profile {
        case .appleLog:
            let p = signal
            if p >= applePt {
                return pow(2, (p - appleDelta) / appleGamma) - appleBeta
            } else if p > 0 {
                return sqrt(p / appleC) + appleR0
            }
            return appleR0

        case .sLog3:
            let code = signal * 1023
            if code >= 171.2102946929 {
                return pow(10, (code - 420) / 261.5) * 0.19 - 0.01
            }
            return (code - 95) * 0.01125 / (171.2102946929 - 95)

        case .vLog:
            if signal < 0.181 {
                return (signal - 0.125) / 5.6
            }
            let b = 0.00873
            let c = 0.241514
            let d = 0.598206
            return pow(10, (signal - d) / c) - b

        case .cLog3:
            let x: Double
            if signal < 0.097465473 {
                x = -(pow(10, (0.12783901 - signal) / 0.36726845) - 1) / 14.98325
            } else if signal <= 0.15277891 {
                x = (signal - 0.12512219) / 1.9754798
            } else {
                x = (pow(10, (signal - 0.12240537) / 0.36726845) - 1) / 14.98325
            }
            // Canon 白皮书以 90% 白卡为 1.0，换算为场景反射率需乘 0.9。
            return x * 0.9

        case .dLog:
            if signal <= 0.14 {
                return (signal - 0.0929) / 6.025
            }
            return (pow(10, 3.89616 * signal - 2.27752) - 0.0108) / 0.9892

        case .fLog2:
            let a = 5.555556
            let b = 0.064829
            let c = 0.245281
            let d = 0.384316
            let e = 8.799461
            let f = 0.092864
            let cut2 = 0.100686685370811
            if signal < cut2 {
                return (signal - f) / e
            }
            return pow(10, (signal - d) / c) / a - b / a
        }
    }

    // MARK: - Encode（场景线性反射率 → 编码值，用于测试与合成 Log 样张）

    static func encode(_ reflectance: Double, profile: LogProfile) -> Double {
        let x = max(reflectance, -0.1)
        switch profile {
        case .appleLog:
            if x < appleR0 {
                return 0
            } else if x < appleRt {
                return min(max(appleC * pow(x - appleR0, 2), 0), 1)
            }
            return min(max(appleGamma * log2(x + appleBeta) + appleDelta, 0), 1)

        case .sLog3:
            let code: Double
            if x < 0.01125 {
                code = x * (171.2102946929 - 95) / 0.01125 + 95
            } else {
                code = 420 + log10((x + 0.01) / 0.19) * 261.5
            }
            return min(max(code / 1023, 0), 1)

        case .vLog:
            if x < 0.01 {
                return min(max(5.6 * x + 0.125, 0), 1)
            }
            return min(max(0.241514 * log10(x + 0.00873) + 0.598206, 0), 1)

        case .cLog3:
            let x90 = x / 0.9
            let y: Double
            if x90 < -0.014 {
                y = -0.36726845 * log10(1 - 14.98325 * x90) + 0.12783901
            } else if x90 <= 0.014 {
                y = 1.9754798 * x90 + 0.12512219
            } else {
                y = 0.36726845 * log10(14.98325 * x90 + 1) + 0.12240537
            }
            return min(max(y, 0), 1)

        case .dLog:
            if x <= 0.0078 {
                return min(max(6.025 * x + 0.0929, 0), 1)
            }
            return min(max(log10(x * 0.9892 + 0.0108) * 0.256663 + 0.584555, 0), 1)

        case .fLog2:
            let a = 5.555556
            let b = 0.064829
            let c = 0.245281
            let d = 0.384316
            let e = 8.799461
            let f = 0.092864
            let cut1 = 0.000889
            if x < cut1 {
                return min(max(e * x + f, 0), 1)
            }
            return min(max(c * log10(a * x + b) + d, 0), 1)
        }
    }
}

/// Log → Rec.709 显示变换：Log 解码 → 3×3 色域矩阵 → 高光压缩 → Rec.709 OETF → 轻微对比/饱和还原。
nonisolated enum LogTransform {
    /// 3×3 线性色域矩阵（行优先）：相机色域 → Rec.709。
    static func matrix(for profile: LogProfile) -> [[Double]] {
        switch profile {
        case .appleLog:
            // BT.2020 → Rec.709（D65 白点，行和为 1，保证中性灰不偏色）
            return [
                [1.660491, -0.587641, -0.072850],
                [-0.124550, 1.132900, -0.008350],
                [-0.018151, -0.100579, 1.118730]
            ]
        case .sLog3:
            // Sony S-Gamut3.Cine → Rec.709
            return [
                [1.6269, -0.5401, -0.0868],
                [-0.1785, 1.4179, -0.2394],
                [-0.0444, -0.1959, 1.2404]
            ]
        case .vLog:
            // Panasonic V-Gamut → Rec.709
            return [
                [1.806575, -0.695997, -0.110578],
                [-0.171979, 1.404322, -0.232343],
                [-0.025253, -0.202788, 1.228041]
            ]
        case .cLog3:
            // Canon Cinema Gamut → Rec.709
            return [
                [1.923598, -0.798602, -0.125039],
                [-0.204343, 1.495909, -0.291538],
                [-0.023715, -0.420205, 1.444117]
            ]
        case .dLog:
            // DJI D-Gamut → Rec.709
            return [
                [1.6746, -0.5797, -0.0949],
                [-0.1656, 1.4010, -0.2354],
                [-0.0221, -0.3250, 1.3471]
            ]
        case .fLog2:
            // Fujifilm F-Gamut 与 BT.2020 原色一致
            return [
                [1.660491, -0.587641, -0.072850],
                [-0.124550, 1.132900, -0.008350],
                [-0.018151, -0.100579, 1.118730]
            ]
        }
    }

    static func luma(_ rgb: SIMD3<Double>) -> Double {
        0.2126 * rgb.x + 0.7152 * rgb.y + 0.0722 * rgb.z
    }

    /// 高光软肩：亮度超过膝点后平滑压缩到 1.0，避免高光硬切。
    static func softShoulder(_ luminance: Double) -> Double {
        let knee = 0.78
        let white = 7.0
        if luminance <= knee { return max(luminance, 0) }
        let compressed = knee + (1 - knee) * (1 - exp(-(luminance - knee) / (white - knee)))
        return min(max(compressed, 0), 1)
    }

    /// BT.709 OETF（显示编码）。
    static func rec709OETF(_ linear: Double) -> Double {
        let l = min(max(linear, 0), 1)
        if l < 0.018 {
            return 4.5 * l
        }
        return 1.099 * pow(l, 0.45) - 0.099
    }

    /// 把 Log 编码信号（0...1）转换为 Rec.709 显示编码（0...1）。
    static func convert(signal: SIMD3<Double>, profile: LogProfile) -> SIMD3<Double> {
        let decoded = SIMD3<Double>(
            LogCurve.decode(signal.x, profile: profile),
            LogCurve.decode(signal.y, profile: profile),
            LogCurve.decode(signal.z, profile: profile)
        )
        return convert(linear: decoded, profile: profile)
    }

    /// 场景线性（相机色域）→ Rec.709 显示编码。
    static func convert(linear: SIMD3<Double>, profile: LogProfile) -> SIMD3<Double> {
        let m = matrix(for: profile)
        var rgb = SIMD3<Double>(
            m[0][0] * linear.x + m[0][1] * linear.y + m[0][2] * linear.z,
            m[1][0] * linear.x + m[1][1] * linear.y + m[1][2] * linear.z,
            m[2][0] * linear.x + m[2][1] * linear.y + m[2][2] * linear.z
        )
        rgb = SIMD3<Double>(max(rgb.x, 0), max(rgb.y, 0), max(rgb.z, 0))

        // 以亮度为准做高光压缩，保持色相不偏移。
        let lum = luma(rgb)
        if lum > 0.78 {
            let mapped = softShoulder(lum)
            let scale = mapped / max(lum, 1e-6)
            rgb *= scale
        }

        var encoded = SIMD3<Double>(
            rec709OETF(rgb.x),
            rec709OETF(rgb.y),
            rec709OETF(rgb.z)
        )

        // 轻微 S 曲线恢复显示对比，使 Log 画面回到自然反差。
        let curved = SIMD3<Double>(
            encoded.x * encoded.x * (3 - 2 * encoded.x),
            encoded.y * encoded.y * (3 - 2 * encoded.y),
            encoded.z * encoded.z * (3 - 2 * encoded.z)
        )
        encoded = encoded * 0.88 + curved * 0.12

        // 轻微饱和恢复（Log 画面偏灰）。
        let displayLuma = luma(encoded)
        encoded = SIMD3<Double>(
            displayLuma + (encoded.x - displayLuma) * 1.08,
            displayLuma + (encoded.y - displayLuma) * 1.08,
            displayLuma + (encoded.z - displayLuma) * 1.08
        )

        return SIMD3<Double>(
            min(max(encoded.x, 0), 1),
            min(max(encoded.y, 0), 1),
            min(max(encoded.z, 0), 1)
        )
    }
}