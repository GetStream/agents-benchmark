import SwiftUI

struct KiteDiamondShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var path = Path()
        path.move(to: CGPoint(x: 12.0 * sx, y: 2.5 * sy))
        path.addLine(to: CGPoint(x: 20.0 * sx, y: 10.5 * sy))
        path.addLine(to: CGPoint(x: 12.0 * sx, y: 21.5 * sy))
        path.addLine(to: CGPoint(x: 4.0 * sx, y: 10.5 * sy))
        path.closeSubpath()
        return path
    }
}

struct KiteFoldLinesShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var path = Path()
        path.move(to: CGPoint(x: 12.0 * sx, y: 2.5 * sy))
        path.addLine(to: CGPoint(x: 12.0 * sx, y: 21.5 * sy))
        path.move(to: CGPoint(x: 4.0 * sx, y: 10.5 * sy))
        path.addLine(to: CGPoint(x: 20.0 * sx, y: 10.5 * sy))
        return path
    }
}

struct KiteMarkView: View {
    var size: CGFloat = 18
    var inverted: Bool = false

    var body: some View {
        ZStack {
            KiteDiamondShape()
                .fill(inverted ? Theme.accent : Color.white)
            KiteFoldLinesShape()
                .stroke(
                    (inverted ? Theme.accentSoft : Theme.accent)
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
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.accentSoft)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Theme.accentBorder, lineWidth: 1)
            KiteMarkView(size: 14, inverted: true)
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}
