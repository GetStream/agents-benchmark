import StreamAgentsCore
import SwiftUI
import UIKit

enum KitebaseColors {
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

    static let uiInk = UIColor(red: 0x1A / 255.0, green: 0x19 / 255.0, blue: 0x18 / 255.0, alpha: 1)
    static let uiInkSecondary = UIColor(red: 0x66 / 255.0, green: 0x62 / 255.0, blue: 0x5A / 255.0, alpha: 1)
    static let uiAccent = UIColor(red: 0x1F / 255.0, green: 0x4E / 255.0, blue: 0x5F / 255.0, alpha: 1)
    static let uiCanvas = UIColor(red: 0xF7 / 255.0, green: 0xF6 / 255.0, blue: 0xF2 / 255.0, alpha: 1)
    static let uiSubtle = UIColor(red: 0xF2 / 255.0, green: 0xEF / 255.0, blue: 0xE9 / 255.0, alpha: 1)
    static let uiBorder = UIColor(red: 0xE5 / 255.0, green: 0xE1 / 255.0, blue: 0xD8 / 255.0, alpha: 1)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

@MainActor
func configureKitebaseAppearance() {
    let tokens = DesignSystemTokens()
    tokens.colors.backgroundCoreApp = KitebaseColors.uiCanvas
    tokens.colors.backgroundCoreSurfaceDefault = KitebaseColors.uiSubtle
    tokens.colors.backgroundCoreSurfaceSubtle = KitebaseColors.uiSubtle
    tokens.colors.borderCoreDefault = KitebaseColors.uiBorder
    tokens.colors.accentPrimary = KitebaseColors.uiAccent
    tokens.colors.textPrimary = KitebaseColors.uiInk
    tokens.colors.textSecondary = KitebaseColors.uiInkSecondary
    tokens.colors.textLink = KitebaseColors.uiAccent

    let appearance = AIAppearance(tokens: tokens)
    appearance.colors.assistantMessageText = KitebaseColors.uiInk
    appearance.colors.assistantMessageLink = KitebaseColors.uiAccent
    appearance.colors.inlineCodeBackground = KitebaseColors.uiSubtle
    appearance.colors.userMessageBackground = KitebaseColors.uiAccent
    appearance.colors.userMessageText = .white
    appearance.fonts.assistantMessage = Font.system(size: 14.5, weight: .regular)
    appearance.fonts.inlineCode = Font.system(size: 12.5, weight: .regular, design: .monospaced)

    InjectedValues[\.aiAppearance] = appearance
}

struct KiteMarkView: View {
    var inverted: Bool = false

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let sx = w / 24.0
            let sy = h / 24.0

            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 12 * sx, y: 2.5 * sy))
                    path.addLine(to: CGPoint(x: 20 * sx, y: 10.5 * sy))
                    path.addLine(to: CGPoint(x: 12 * sx, y: 21.5 * sy))
                    path.addLine(to: CGPoint(x: 4 * sx, y: 10.5 * sy))
                    path.closeSubpath()
                }
                .fill(inverted ? KitebaseColors.accent : Color.white)

                Path { path in
                    path.move(to: CGPoint(x: 12 * sx, y: 2.5 * sy))
                    path.addLine(to: CGPoint(x: 12 * sx, y: 21.5 * sy))
                    path.move(to: CGPoint(x: 4 * sx, y: 10.5 * sy))
                    path.addLine(to: CGPoint(x: 20 * sx, y: 10.5 * sy))
                }
                .stroke(
                    inverted
                        ? KitebaseColors.accentSoft.opacity(0.65)
                        : KitebaseColors.accent.opacity(0.35),
                    lineWidth: max(1.0, 1.35 * min(sx, sy))
                )
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

struct AsymmetricBubbleShape: Shape {
    var topLeading: CGFloat
    var topTrailing: CGFloat
    var bottomTrailing: CGFloat
    var bottomLeading: CGFloat

    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath()
        let tl = min(topLeading, min(rect.width, rect.height) / 2)
        let tr = min(topTrailing, min(rect.width, rect.height) / 2)
        let br = min(bottomTrailing, min(rect.width, rect.height) / 2)
        let bl = min(bottomLeading, min(rect.width, rect.height) / 2)

        path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        path.addArc(
            withCenter: CGPoint(x: rect.maxX - tr, y: rect.minY + tr),
            radius: tr,
            startAngle: -.pi / 2,
            endAngle: 0,
            clockwise: true
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        path.addArc(
            withCenter: CGPoint(x: rect.maxX - br, y: rect.maxY - br),
            radius: br,
            startAngle: 0,
            endAngle: .pi / 2,
            clockwise: true
        )
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        path.addArc(
            withCenter: CGPoint(x: rect.minX + bl, y: rect.maxY - bl),
            radius: bl,
            startAngle: .pi / 2,
            endAngle: .pi,
            clockwise: true
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        path.addArc(
            withCenter: CGPoint(x: rect.minX + tl, y: rect.minY + tl),
            radius: tl,
            startAngle: .pi,
            endAngle: 3 * .pi / 2,
            clockwise: true
        )
        path.close()
        return Path(path.cgPath)
    }
}
