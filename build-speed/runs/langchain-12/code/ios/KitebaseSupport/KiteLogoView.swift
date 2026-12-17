import SwiftUI

struct KiteDiamondShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width / 24.0
        let h = rect.height / 24.0
        var path = Path()
        path.move(to: CGPoint(x: 12 * w, y: 2.5 * h))
        path.addLine(to: CGPoint(x: 20 * w, y: 10.5 * h))
        path.addLine(to: CGPoint(x: 12 * w, y: 21.5 * h))
        path.addLine(to: CGPoint(x: 4 * w, y: 10.5 * h))
        path.closeSubpath()
        return path
    }
}

struct KiteFoldLinesShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width / 24.0
        let h = rect.height / 24.0
        var path = Path()
        path.move(to: CGPoint(x: 12 * w, y: 2.5 * h))
        path.addLine(to: CGPoint(x: 12 * w, y: 21.5 * h))
        path.move(to: CGPoint(x: 4 * w, y: 10.5 * h))
        path.addLine(to: CGPoint(x: 20 * w, y: 10.5 * h))
        return path
    }
}

struct KiteMarkView: View {
    var size: CGFloat = 18
    var inverted: Bool = false

    var body: some View {
        ZStack {
            KiteDiamondShape()
                .fill(inverted ? KiteTheme.accent : Color.white)
            KiteFoldLinesShape()
                .stroke(
                    inverted
                        ? KiteTheme.accentSoft.opacity(0.65)
                        : KiteTheme.accent.opacity(0.35),
                    lineWidth: max(1.0, size * (1.35 / 24.0))
                )
        }
        .frame(width: size, height: size)
    }
}

struct AssistantAvatarView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(KiteTheme.accentSoft)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(KiteTheme.accentBorder, lineWidth: 1)
            KiteMarkView(size: 14, inverted: true)
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}
