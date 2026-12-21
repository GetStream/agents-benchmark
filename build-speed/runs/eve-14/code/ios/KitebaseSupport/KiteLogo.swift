import SwiftUI

struct KiteDiamondShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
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
        var path = Path()
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        path.move(to: CGPoint(x: 12.0 * sx, y: 2.5 * sy))
        path.addLine(to: CGPoint(x: 12.0 * sx, y: 21.5 * sy))
        path.move(to: CGPoint(x: 4.0 * sx, y: 10.5 * sy))
        path.addLine(to: CGPoint(x: 20.0 * sx, y: 10.5 * sy))
        return path
    }
}

struct KiteMarkView: View {
    var inverted: Bool = false
    var size: CGFloat = 20

    var body: some View {
        let fillColor = inverted ? KiteTheme.accent : Color.white
        let strokeColor = inverted ? KiteTheme.accentSoft.opacity(0.65) : KiteTheme.accent.opacity(0.35)

        ZStack {
            KiteDiamondShape()
                .fill(fillColor)
            KiteFoldLinesShape()
                .stroke(strokeColor, lineWidth: max(1.0, size * (1.35 / 24.0)))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
