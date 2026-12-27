import SwiftUI

/// 亮度直方图：以 64 级归一化柱状图展示当前画面的影调分布。
struct HistogramView: View {
    let histogram: [Double]

    var body: some View {
        Canvas { context, size in
            guard !histogram.isEmpty, size.width > 0, size.height > 0 else { return }
            let step = size.width / CGFloat(histogram.count)
            var path = Path()
            let baseline = size.height
            path.move(to: CGPoint(x: 0, y: baseline))
            for (index, value) in histogram.enumerated() {
                let height = max(1, size.height * CGFloat(min(max(value, 0), 1)))
                let x = CGFloat(index) * step
                path.addLine(to: CGPoint(x: x, y: baseline - height))
                path.addLine(to: CGPoint(x: x + step, y: baseline - height))
            }
            path.addLine(to: CGPoint(x: size.width, y: baseline))
            path.closeSubpath()
            context.fill(
                path,
                with: .linearGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.78),
                        Color.yellow.opacity(0.42),
                        Color.white.opacity(0.12)
                    ]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
        }
        .background(.white.opacity(0.05), in: .rect(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(.white.opacity(0.08), lineWidth: 0.6)
        }
        .accessibilityHidden(true)
    }
}