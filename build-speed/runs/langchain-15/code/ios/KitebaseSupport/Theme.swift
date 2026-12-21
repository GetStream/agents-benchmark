import SwiftUI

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
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

/// Geometric 4-point kite diamond brand mark matching DESIGN.md SVG geometry (24x24 viewBox).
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
    let size: CGFloat
    var inverted: Bool = false

    var body: some View {
        ZStack {
            KiteDiamondShape()
                .fill(inverted ? Theme.accent : Color.white)
            KiteFoldLinesShape()
                .stroke(
                    inverted ? Theme.accentSoft.opacity(0.65) : Theme.accent.opacity(0.35),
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
                .fill(Theme.accentSoft)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Theme.accentBorder, lineWidth: 1)
                )
            KiteMarkView(size: 15, inverted: true)
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}

struct BubbleCornerShape: Shape {
    let topLeading: CGFloat
    let topTrailing: CGFloat
    let bottomTrailing: CGFloat
    let bottomLeading: CGFloat

    func path(in rect: CGRect) -> Path {
        let tl = min(topLeading, min(rect.width / 2, rect.height / 2))
        let tr = min(topTrailing, min(rect.width / 2, rect.height / 2))
        let br = min(bottomTrailing, min(rect.width / 2, rect.height / 2))
        let bl = min(bottomLeading, min(rect.width / 2, rect.height / 2))

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        path.addArc(
            center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr),
            radius: tr,
            startAngle: .degrees(-90),
            endAngle: .degrees(0),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        path.addArc(
            center: CGPoint(x: rect.maxX - br, y: rect.maxY - br),
            radius: br,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        path.addArc(
            center: CGPoint(x: rect.minX + bl, y: rect.maxY - bl),
            radius: bl,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        path.addArc(
            center: CGPoint(x: rect.minX + tl, y: rect.minY + tl),
            radius: tl,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}
