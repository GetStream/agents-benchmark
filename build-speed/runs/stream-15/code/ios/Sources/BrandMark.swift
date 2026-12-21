import SwiftUI

struct KiteDiamondShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 12.0 * sx, y: rect.minY + 2.5 * sy))
        path.addLine(to: CGPoint(x: rect.minX + 20.0 * sx, y: rect.minY + 10.5 * sy))
        path.addLine(to: CGPoint(x: rect.minX + 12.0 * sx, y: rect.minY + 21.5 * sy))
        path.addLine(to: CGPoint(x: rect.minX + 4.0 * sx, y: rect.minY + 10.5 * sy))
        path.closeSubpath()
        return path
    }
}

struct KiteFoldLinesShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 12.0 * sx, y: rect.minY + 2.5 * sy))
        path.addLine(to: CGPoint(x: rect.minX + 12.0 * sx, y: rect.minY + 21.5 * sy))
        path.move(to: CGPoint(x: rect.minX + 4.0 * sx, y: rect.minY + 10.5 * sy))
        path.addLine(to: CGPoint(x: rect.minX + 20.0 * sx, y: rect.minY + 10.5 * sy))
        return path
    }
}

struct KiteMarkView: View {
    let size: CGFloat
    var inverted: Bool = false

    var body: some View {
        ZStack {
            KiteDiamondShape()
                .fill(inverted ? KitebaseTheme.accent : Color.white)
            KiteFoldLinesShape()
                .stroke(
                    (inverted ? KitebaseTheme.accentSoft : KitebaseTheme.accent)
                        .opacity(inverted ? 0.65 : 0.35),
                    lineWidth: max(1.0, size * (1.35 / 24.0))
                )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct AssistantAvatarView: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(KitebaseTheme.accentSoft)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(KitebaseTheme.accentBorder, lineWidth: 1)
            )
            .overlay(KiteMarkView(size: 15, inverted: true))
            .frame(width: 26, height: 26)
            .accessibilityHidden(true)
    }
}
