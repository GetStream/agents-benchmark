import SwiftUI

struct KiteDiamondShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: w * (12.0 / 24.0), y: h * (2.5 / 24.0)))
        path.addLine(to: CGPoint(x: w * (20.0 / 24.0), y: h * (10.5 / 24.0)))
        path.addLine(to: CGPoint(x: w * (12.0 / 24.0), y: h * (21.5 / 24.0)))
        path.addLine(to: CGPoint(x: w * (4.0 / 24.0), y: h * (10.5 / 24.0)))
        path.closeSubpath()
        return path
    }
}

struct KiteFoldLinesShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        // Vertical fold
        path.move(to: CGPoint(x: w * (12.0 / 24.0), y: h * (2.5 / 24.0)))
        path.addLine(to: CGPoint(x: w * (12.0 / 24.0), y: h * (21.5 / 24.0)))
        // Horizontal fold
        path.move(to: CGPoint(x: w * (4.0 / 24.0), y: h * (10.5 / 24.0)))
        path.addLine(to: CGPoint(x: w * (20.0 / 24.0), y: h * (10.5 / 24.0)))
        return path
    }
}

struct KiteMarkView: View {
    var size: CGFloat = 18
    var inverted: Bool = false

    var body: some View {
        ZStack {
            KiteDiamondShape()
                .fill(inverted ? KBTheme.accent : Color.white)
            KiteFoldLinesShape()
                .stroke(
                    (inverted ? KBTheme.accentSoft : KBTheme.accent)
                        .opacity(inverted ? 0.65 : 0.35),
                    lineWidth: max(1.0, size * (1.35 / 24.0))
                )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct BrandBadgeView: View {
    var size: CGFloat
    var cornerRadius: CGFloat
    var markSize: CGFloat
    var withShadow: Bool = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(KBTheme.accent)
            .frame(width: size, height: size)
            .overlay(KiteMarkView(size: markSize, inverted: false))
            .shadow(
                color: withShadow ? KBTheme.accent.opacity(0.18) : .clear,
                radius: withShadow ? 12 : 0,
                x: 0,
                y: withShadow ? 8 : 0
            )
    }
}

struct AssistantAvatarView: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(KBTheme.accentSoft)
            .frame(width: 26, height: 26)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(KBTheme.accentBorder, lineWidth: 1)
            )
            .overlay(KiteMarkView(size: 14, inverted: true))
    }
}
