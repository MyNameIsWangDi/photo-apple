import Foundation
import simd

nonisolated enum LUTCubeError: LocalizedError, Equatable, Sendable {
    case unreadable
    case missingSize
    case invalidSize(Int)
    case invalidEntryCount(expected: Int, actual: Int)
    case invalidNumber(String)

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "无法读取 LUT 文件，请确认文件编码为 UTF-8 文本"
        case .missingSize:
            return "LUT 文件缺少 LUT_3D_SIZE 或 LUT_1D_SIZE"
        case .invalidSize(let size):
            return "不支持的 LUT 尺寸 \(size)，请使用 2–256 点 LUT"
        case .invalidEntryCount(let expected, let actual):
            return "LUT 数据行数不匹配：需要 \(expected) 行，实际 \(actual) 行"
        case .invalidNumber(let token):
            return "LUT 文件包含无效数值「\(token)」"
        }
    }
}

/// 解析后的 3D LUT：RGBA Float32 连续排列，R 变化最快（与 .cube 和 CIColorCube 一致）。
nonisolated struct LUTCube: Sendable, Equatable {
    let name: String
    let dimension: Int
    let rgba: [Float]

    init(name: String, dimension: Int, rgba: [Float]) {
        self.name = name
        self.dimension = dimension
        self.rgba = rgba
    }

    var isIdentityLike: Bool {
        let identity = LUTCube.identity(dimension: dimension)
        guard identity.rgba.count == rgba.count else { return false }
        for index in stride(from: 0, to: rgba.count, by: 4) {
            if abs(rgba[index] - identity.rgba[index]) > 0.002
                || abs(rgba[index + 1] - identity.rgba[index + 1]) > 0.002
                || abs(rgba[index + 2] - identity.rgba[index + 2]) > 0.002 {
                return false
            }
        }
        return true
    }

    static func identity(dimension: Int, name: String = "Identity") -> LUTCube {
        let n = max(dimension, 2)
        var values = [Float](repeating: 0, count: n * n * n * 4)
        let denominator = Float(n - 1)
        var offset = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    values[offset] = Float(r) / denominator
                    values[offset + 1] = Float(g) / denominator
                    values[offset + 2] = Float(b) / denominator
                    values[offset + 3] = 1
                    offset += 4
                }
            }
        }
        return LUTCube(name: name, dimension: n, rgba: values)
    }

    /// 在表自身的 [0,1] 坐标内做三线性采样。
    func sample(r: Double, g: Double, b: Double) -> SIMD3<Double> {
        let n = dimension
        guard n >= 2 else { return SIMD3<Double>(r, g, b) }
        let maxIndex = Double(n - 1)
        let rp = min(max(r, 0), 1) * maxIndex
        let gp = min(max(g, 0), 1) * maxIndex
        let bp = min(max(b, 0), 1) * maxIndex

        let r0 = Int(rp.rounded(.down))
        let g0 = Int(gp.rounded(.down))
        let b0 = Int(bp.rounded(.down))
        let r1 = min(r0 + 1, n - 1)
        let g1 = min(g0 + 1, n - 1)
        let b1 = min(b0 + 1, n - 1)
        let fr = rp - Double(r0)
        let fg = gp - Double(g0)
        let fb = bp - Double(b0)

        func texel(_ r: Int, _ g: Int, _ b: Int) -> SIMD3<Double> {
            let index = (r + g * n + b * n * n) * 4
            guard index + 2 < rgba.count else { return SIMD3<Double>(0, 0, 0) }
            return SIMD3<Double>(Double(rgba[index]), Double(rgba[index + 1]), Double(rgba[index + 2]))
        }

        let c000 = texel(r0, g0, b0)
        let c100 = texel(r1, g0, b0)
        let c010 = texel(r0, g1, b0)
        let c110 = texel(r1, g1, b0)
        let c001 = texel(r0, g0, b1)
        let c101 = texel(r1, g0, b1)
        let c011 = texel(r0, g1, b1)
        let c111 = texel(r1, g1, b1)

        let c00 = c000 * (1 - fr) + c100 * fr
        let c10 = c010 * (1 - fr) + c110 * fr
        let c01 = c001 * (1 - fr) + c101 * fr
        let c11 = c011 * (1 - fr) + c111 * fr
        let c0 = c00 * (1 - fg) + c10 * fg
        let c1 = c01 * (1 - fg) + c11 * fg
        return c0 * (1 - fb) + c1 * fb
    }

    /// 重采样到指定维度（用于 65 点 LUT 适配 Core Image 的 64 点上限）。
    func resampled(to targetDimension: Int, name: String? = nil) -> LUTCube {
        let target = max(targetDimension, 2)
        if target == dimension { return self }
        var values = [Float](repeating: 0, count: target * target * target * 4)
        let denominator = Double(target - 1)
        var offset = 0
        for b in 0..<target {
            for g in 0..<target {
                for r in 0..<target {
                    let color = sample(
                        r: Double(r) / denominator,
                        g: Double(g) / denominator,
                        b: Double(b) / denominator
                    )
                    values[offset] = Float(color.x)
                    values[offset + 1] = Float(color.y)
                    values[offset + 2] = Float(color.z)
                    values[offset + 3] = 1
                    offset += 4
                }
            }
        }
        return LUTCube(name: name ?? self.name, dimension: target, rgba: values)
    }

    /// 与恒等 LUT 做线性混合，返回给定强度下的立方体。
    func mixedWithIdentity(amount: Double, name: String? = nil) -> LUTCube {
        let t = Float(min(max(amount, 0), 1))
        if abs(t - 1) < 0.0001 { return self }
        let n = dimension
        let denominator = Float(max(n - 1, 1))
        var values = [Float](repeating: 0, count: rgba.count)
        var offset = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let idR = Float(r) / denominator
                    let idG = Float(g) / denominator
                    let idB = Float(b) / denominator
                    values[offset] = idR * (1 - t) + rgba[offset] * t
                    values[offset + 1] = idG * (1 - t) + rgba[offset + 1] * t
                    values[offset + 2] = idB * (1 - t) + rgba[offset + 2] * t
                    values[offset + 3] = 1
                    offset += 4
                }
            }
        }
        return LUTCube(name: name ?? self.name, dimension: n, rgba: values)
    }

    /// Core Image CIColorCube 需要的 Float32 RGBA Data。
    func coreImageData() -> Data {
        rgba.withUnsafeBufferPointer { buffer in
            Data(buffer: buffer)
        }
    }
}

/// Adobe/Resolve 通用 `.cube` 文件解析器，支持 3D LUT、1D LUT、DOMAIN_MIN/MAX 与注释。
nonisolated enum LUTCubeParser {
    static let coreImageMaxDimension = 64

    static func parse(data: Data, fallbackName: String = "Imported LUT") throws -> LUTCube {
        guard var text = String(data: data, encoding: .utf8) else {
            throw LUTCubeError.unreadable
        }
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }

        var name = fallbackName
        var size3D: Int?
        var size1D: Int?
        var domainMin = SIMD3<Double>(0, 0, 0)
        var domainMax = SIMD3<Double>(1, 1, 1)
        var rows: [SIMD3<Double>] = []

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }

            if let quoted = quotedTitle(in: line) {
                name = quoted
                continue
            }

            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let keyword = tokens.first else { continue }
            let upper = keyword.uppercased()

            switch upper {
            case "TITLE":
                if tokens.count > 1 {
                    name = tokens.dropFirst().joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                }
            case "LUT_3D_SIZE":
                guard tokens.count >= 2, let value = Int(tokens[1]) else {
                    throw LUTCubeError.invalidNumber(tokens.dropFirst().first ?? "")
                }
                size3D = value
            case "LUT_1D_SIZE":
                guard tokens.count >= 2, let value = Int(tokens[1]) else {
                    throw LUTCubeError.invalidNumber(tokens.dropFirst().first ?? "")
                }
                size1D = value
            case "DOMAIN_MIN":
                domainMin = try parseVector(tokens)
            case "DOMAIN_MAX":
                domainMax = try parseVector(tokens)
            case "LUT_3D_INPUT_RANGE", "LUT_1D_INPUT_RANGE":
                guard tokens.count >= 3,
                      let low = Double(tokens[1]),
                      let high = Double(tokens[2]) else {
                    throw LUTCubeError.invalidNumber(line)
                }
                domainMin = SIMD3<Double>(low, low, low)
                domainMax = SIMD3<Double>(high, high, high)
            default:
                guard let first = Double(upper) else { continue }
                var red = first
                var green = first
                var blue = first
                if tokens.count >= 3 {
                    guard let g = Double(tokens[1]), let b = Double(tokens[2]) else {
                        throw LUTCubeError.invalidNumber(tokens[1])
                    }
                    green = g
                    blue = b
                }
                guard red.isFinite, green.isFinite, blue.isFinite else {
                    throw LUTCubeError.invalidNumber(keyword)
                }
                red = min(max(red, 0), 1)
                rows.append(SIMD3<Double>(red, min(max(green, 0), 1), min(max(blue, 0), 1)))
            }
        }

        // 数据行只可能是数值，上面通过 Double(upper) 进入 default。保证 DOMAIN 有效。
        if domainMax.x <= domainMin.x || domainMax.y <= domainMin.y || domainMax.z <= domainMin.z {
            domainMin = SIMD3<Double>(0, 0, 0)
            domainMax = SIMD3<Double>(1, 1, 1)
        }

        if let size = size3D {
            guard size >= 2, size <= 256 else { throw LUTCubeError.invalidSize(size) }
            let expected = size * size * size
            guard rows.count == expected else {
                throw LUTCubeError.invalidEntryCount(expected: expected, actual: rows.count)
            }
            let raw = LUTCube(name: name, dimension: size, rgba: flatten(rows))
            let isDefaultDomain = abs(domainMin.x) < 1e-9 && abs(domainMin.y) < 1e-9 && abs(domainMin.z) < 1e-9
                && abs(domainMax.x - 1) < 1e-9 && abs(domainMax.y - 1) < 1e-9 && abs(domainMax.z - 1) < 1e-9
            if isDefaultDomain && size <= coreImageMaxDimension {
                return raw
            }
            let target = min(size, coreImageMaxDimension)
            return resampleDomain(raw, targetDimension: target, domainMin: domainMin, domainMax: domainMax, name: name)
        }

        if let size = size1D {
            guard size >= 2, size <= 4096 else { throw LUTCubeError.invalidSize(size) }
            guard rows.count == size else {
                throw LUTCubeError.invalidEntryCount(expected: size, actual: rows.count)
            }
            return expand1D(rows, domainMin: domainMin, domainMax: domainMax, name: name)
        }

        throw LUTCubeError.missingSize
    }

    static func parse(url: URL) throws -> LUTCube {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw LUTCubeError.unreadable
        }
        let fallback = url.deletingPathExtension().lastPathComponent
        return try parse(data: data, fallbackName: fallback)
    }

    // MARK: - Helpers

    private static func quotedTitle(in line: String) -> String? {
        let upper = line.uppercased()
        guard upper.hasPrefix("TITLE") else { return nil }
        guard let start = line.firstIndex(of: "\""),
              let end = line.lastIndex(of: "\""),
              start < end else { return nil }
        let content = line[line.index(after: start)..<end]
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func parseVector(_ tokens: [String]) throws -> SIMD3<Double> {
        guard tokens.count >= 4,
              let x = Double(tokens[1]),
              let y = Double(tokens[2]),
              let z = Double(tokens[3]) else {
            throw LUTCubeError.invalidNumber(tokens.dropFirst().joined(separator: " "))
        }
        return SIMD3<Double>(x, y, z)
    }

    private static func flatten(_ rows: [SIMD3<Double>]) -> [Float] {
        var values = [Float](repeating: 0, count: rows.count * 4)
        var offset = 0
        for row in rows {
            values[offset] = Float(row.x)
            values[offset + 1] = Float(row.y)
            values[offset + 2] = Float(row.z)
            values[offset + 3] = 1
            offset += 4
        }
        return values
    }

    /// 把带 DOMAIN_MIN/MAX 的 LUT 重映射到 Core Image 的 [0,1] 输入域。
    private static func resampleDomain(
        _ raw: LUTCube,
        targetDimension: Int,
        domainMin: SIMD3<Double>,
        domainMax: SIMD3<Double>,
        name: String
    ) -> LUTCube {
        let target = max(targetDimension, 2)
        var values = [Float](repeating: 0, count: target * target * target * 4)
        let denominator = Double(target - 1)
        let span = SIMD3<Double>(domainMax.x - domainMin.x, domainMax.y - domainMin.y, domainMax.z - domainMin.z)
        var offset = 0
        for b in 0..<target {
            for g in 0..<target {
                for r in 0..<target {
                    let vr = Double(r) / denominator
                    let vg = Double(g) / denominator
                    let vb = Double(b) / denominator
                    let u = SIMD3<Double>(
                        min(max((vr - domainMin.x) / span.x, 0), 1),
                        min(max((vg - domainMin.y) / span.y, 0), 1),
                        min(max((vb - domainMin.z) / span.z, 0), 1)
                    )
                    let color = raw.sample(r: u.x, g: u.y, b: u.z)
                    values[offset] = Float(color.x)
                    values[offset + 1] = Float(color.y)
                    values[offset + 2] = Float(color.z)
                    values[offset + 3] = 1
                    offset += 4
                }
            }
        }
        return LUTCube(name: name, dimension: target, rgba: values)
    }

    /// 把 1D LUT 扩展为 33 点 3D LUT（三个通道独立查表）。
    private static func expand1D(
        _ table: [SIMD3<Double>],
        domainMin: SIMD3<Double>,
        domainMax: SIMD3<Double>,
        name: String
    ) -> LUTCube {
        let target = 33
        let count = table.count
        func lookup(_ value: Double, channel: Int) -> Double {
            let low = channel == 0 ? domainMin.x : (channel == 1 ? domainMin.y : domainMin.z)
            let high = channel == 0 ? domainMax.x : (channel == 1 ? domainMax.y : domainMax.z)
            let u = min(max((value - low) / max(high - low, 1e-9), 0), 1)
            let position = u * Double(count - 1)
            let i0 = Int(position.rounded(.down))
            let i1 = min(i0 + 1, count - 1)
            let f = position - Double(i0)
            let a = channel == 0 ? table[i0].x : (channel == 1 ? table[i0].y : table[i0].z)
            let b = channel == 0 ? table[i1].x : (channel == 1 ? table[i1].y : table[i1].z)
            return a * (1 - f) + b * f
        }

        var values = [Float](repeating: 0, count: target * target * target * 4)
        let denominator = Double(target - 1)
        var offset = 0
        for b in 0..<target {
            for g in 0..<target {
                for r in 0..<target {
                    values[offset] = Float(lookup(Double(r) / denominator, channel: 0))
                    values[offset + 1] = Float(lookup(Double(g) / denominator, channel: 1))
                    values[offset + 2] = Float(lookup(Double(b) / denominator, channel: 2))
                    values[offset + 3] = 1
                    offset += 4
                }
            }
        }
        return LUTCube(name: name, dimension: target, rgba: values)
    }
}