import SwiftUI

/// 统一的圆形 Liquid Glass 图标按钮。
struct GlassIconButton: View {
    let systemName: String
    var size: CGFloat = 46
    var tint: Color = .yellow
    var isActive: Bool = false
    var foreground: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(isActive ? Color.black : foreground)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(glass, in: .circle)
    }

    private var glass: Glass {
        if isActive {
            return .regular.tint(tint).interactive()
        }
        return .regular.interactive()
    }
}