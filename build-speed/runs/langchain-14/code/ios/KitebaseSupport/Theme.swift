import SwiftUI

enum KitebaseTheme {
    static let canvas = Color(hex: 0xF7F6F2)
    static let surface = Color(hex: 0xFFFFFF)
    static let subtle = Color(hex: 0xF2EFE9)
    static let border = Color(hex: 0xE5E1D8)
    static let ink = Color(hex: 0x1A1918)
    static let inkSecondary = Color(hex: 0x66625A)
    static let inkMuted = Color(hex: 0x969187)
    static let accent = Color(hex: 0x1F4E5F)
    static let accentHover = Color(hex: 0x163B48)
    static let accentSoft = Color(hex: 0xE9F1F4)
    static let accentBorder = Color(hex: 0xD5E4EA)
    static let online = Color(hex: 0x1F8A5B)
    static let disabled = Color(hex: 0xD8D4CB)
    static let errorBg = Color(hex: 0xFEF2F2)
    static let errorBorder = Color(hex: 0xFECACA)
    static let errorText = Color(hex: 0xB91C1C)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

/// Geometric 4-point kite diamond brand mark matching DESIGN.md SVG coordinates (24x24 viewBox).
struct KiteDiamondShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var path = Path()
        path.move(to: CGPoint(x: 12 * sx, y: 2.5 * sy))
        path.addLine(to: CGPoint(x: 20 * sx, y: 10.5 * sy))
        path.addLine(to: CGPoint(x: 12 * sx, y: 21.5 * sy))
        path.addLine(to: CGPoint(x: 4 * sx, y: 10.5 * sy))
        path.closeSubpath()
        return path
    }
}

struct KiteFoldLinesShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var path = Path()
        path.move(to: CGPoint(x: 12 * sx, y: 2.5 * sy))
        path.addLine(to: CGPoint(x: 12 * sx, y: 21.5 * sy))
        path.move(to: CGPoint(x: 4 * sx, y: 10.5 * sy))
        path.addLine(to: CGPoint(x: 20 * sx, y: 10.5 * sy))
        return path
    }
}

struct KiteMarkView: View {
    var inverted: Bool = false

    var body: some View {
        GeometryReader { proxy in
            let strokeWidth = max(1.0, (proxy.size.width / 24.0) * 1.35)
            ZStack {
                KiteDiamondShape()
                    .fill(inverted ? KitebaseTheme.accent : Color.white)
                KiteFoldLinesShape()
                    .stroke(
                        inverted ? KitebaseTheme.accentSoft.opacity(0.65) : KitebaseTheme.accent.opacity(0.35),
                        lineWidth: strokeWidth
                    )
            }
        }
    }
}
