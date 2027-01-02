import SwiftUI

/// 直方图：有 RGB 统计时绘制三通道叠加图，否则回退到亮度单色图。
struct HistogramView: View {
    let histogram: [Double]
    var red: [Double] = []
    var green: [Double] = []
    var blue: [Double] = []

    private var hasRGBChannels: Bool {
        !red.isEmpty && red.count == green.count && green.count == blue.count
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            if hasRGBChannels {
                let channels: [([Double], Color)] = [
                    (blue, Color(red: 0.22, green: 0.56, blue: 1.0)),
                    (green, Color(red: 0.18, green: 0.88, blue: 0.40)),
                    (red, Color(red: 1.0, green: 0.24, blue: 0.22))
                ]
                for (values, color) in channels {
                    let path = channelPath(values, size: size)
                    context.fill(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [color.opacity(0.52), color.opacity(0.10)]),
                            startPoint: .zero,
                            endPoint: CGPoint(x: 0, y: size.height)
                        )
                    )
                    context.stroke(path, with: .color(color.opacity(0.78)), lineWidth: 0.8)
                }
            } else if !histogram.isEmpty {
                let path = channelPath(histogram, size: size)
                context.fill(
                    path,
                    with: .linearGradient(
                        Gradient(colors: [
                            EditorPalette.yellow.opacity(0.78),
                            EditorPalette.yellow.opacity(0.20)
                        ]),
                        startPoint: .zero,
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )
            }
        }
        .accessibilityHidden(true)
    }

    private func channelPath(_ values: [Double], size: CGSize) -> Path {
        guard !values.isEmpty else { return Path() }
        let step = size.width / CGFloat(values.count)
        let baseline = size.height
        var path = Path()
        path.move(to: CGPoint(x: 0, y: baseline))
        for (index, value) in values.enumerated() {
            let height = max(1, size.height * CGFloat(min(max(value, 0), 1)))
            let x = CGFloat(index) * step
            path.addLine(to: CGPoint(x: x, y: baseline - height))
            path.addLine(to: CGPoint(x: x + step, y: baseline - height))
        }
        path.addLine(to: CGPoint(x: size.width, y: baseline))
        path.closeSubpath()
        return path
    }
}
