import StreamAgentsCore
import SwiftUI
import UIKit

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

    @MainActor
    static func configureStreamAppearance() {
        let tokens = DesignSystemTokens()
        tokens.colors.backgroundCoreApp = UIColor(hex: 0xF7F6F2)
        tokens.colors.backgroundCoreElevation1 = UIColor(hex: 0xF7F6F2)
        tokens.colors.backgroundCoreSurfaceDefault = UIColor(hex: 0xF2EFE9)
        tokens.colors.backgroundCoreSurfaceSubtle = UIColor(hex: 0xF2EFE9)
        tokens.colors.borderCoreDefault = UIColor(hex: 0xE5E1D8)
        tokens.colors.accentPrimary = UIColor(hex: 0x1F4E5F)
        tokens.colors.textPrimary = UIColor(hex: 0x1A1918)
        tokens.colors.textSecondary = UIColor(hex: 0x66625A)
        tokens.colors.textLink = UIColor(hex: 0x1F4E5F)

        let appearance = AIAppearance(tokens: tokens)
        appearance.colors.userMessageBackground = UIColor(hex: 0x1F4E5F)
        appearance.colors.userMessageText = .white
        appearance.colors.assistantMessageText = UIColor(hex: 0x1A1918)
        appearance.colors.assistantMessageLink = UIColor(hex: 0x1F4E5F)
        appearance.colors.inlineCodeBackground = UIColor(hex: 0xF2EFE9)
        appearance.fonts.assistantMessage = .system(size: 14.5, weight: .regular)
        appearance.fonts.inlineCode = .system(size: 12.5, weight: .regular, design: .monospaced)

        InjectedValues[\.aiAppearance] = appearance
    }
}

extension Color {
    init(hex: UInt32) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue)
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        let red = CGFloat((hex >> 16) & 0xFF) / 255.0
        let green = CGFloat((hex >> 8) & 0xFF) / 255.0
        let blue = CGFloat(hex & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue, alpha: 1.0)
    }
}

struct BubbleShape: Shape {
    var topLeading: CGFloat
    var topTrailing: CGFloat
    var bottomTrailing: CGFloat
    var bottomLeading: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let tl = min(min(topLeading, rect.width / 2), rect.height / 2)
        let tr = min(min(topTrailing, rect.width / 2), rect.height / 2)
        let br = min(min(bottomTrailing, rect.width / 2), rect.height / 2)
        let bl = min(min(bottomLeading, rect.width / 2), rect.height / 2)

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
