import SwiftUI
import UIKit

enum Theme {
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

    static let subtleUIColor = UIColor(red: 0xF2 / 255.0, green: 0xEF / 255.0, blue: 0xE9 / 255.0, alpha: 1.0)
    static let accentUIColor = UIColor(red: 0x1F / 255.0, green: 0x4E / 255.0, blue: 0x5F / 255.0, alpha: 1.0)
    static let inkUIColor = UIColor(red: 0x1A / 255.0, green: 0x19 / 255.0, blue: 0x18 / 255.0, alpha: 1.0)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

struct KiteShape: Shape {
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

struct KiteFoldsShape: Shape {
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

struct KiteMark: View {
    var inverted: Bool = false
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            KiteShape()
                .fill(inverted ? Theme.accent : Color.white)
            KiteFoldsShape()
                .stroke(
                    inverted ? Theme.accentSoft.opacity(0.65) : Theme.accent.opacity(0.35),
                    lineWidth: max(1.0, size * (1.35 / 24.0))
                )
        }
        .frame(width: size, height: size)
    }
}
