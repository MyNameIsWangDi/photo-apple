import SwiftUI

/// 统一的圆形图标按钮（平面深色底 + 亮黄强调，不使用玻璃材质）。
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
                .background(isActive ? tint : Color.white.opacity(0.09), in: Circle())
                .overlay {
                    Circle().stroke(isActive ? tint : Color.white.opacity(0.10), lineWidth: 0.8)
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}