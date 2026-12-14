#if canImport(SwiftUI)
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// "Tabletop Instrument × Thermal Print Shop" visual system.
///
/// Chrome stays achromatic (warm thermal paper in Light, matte tabletop slate in Dark) with a single
/// restrained periwinkle accent, so Magic card art and WUBRG+{C} mana pips carry all the color on screen.
@available(iOS 17, macOS 14, *)
enum Theme {
    /// Build an adaptive light/dark color across both iOS and macOS (for headless `swift test`).
    private static func adaptive(light: (CGFloat, CGFloat, CGFloat, CGFloat),
                                 dark: (CGFloat, CGFloat, CGFloat, CGFloat)) -> Color {
        #if canImport(UIKit)
        return Color(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
        #elseif canImport(AppKit)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
        #else
        return Color(red: light.0, green: light.1, blue: light.2, opacity: light.3)
        #endif
    }

    private static func hex(_ value: UInt32, alpha: CGFloat = 1) -> (CGFloat, CGFloat, CGFloat, CGFloat) {
        (
            CGFloat((value >> 16) & 0xFF) / 255,
            CGFloat((value >> 8) & 0xFF) / 255,
            CGFloat(value & 0xFF) / 255,
            alpha
        )
    }

    // Surfaces
    static let canvas = adaptive(light: hex(0xF5F4EF), dark: hex(0x0E0F12))
    static let surface = adaptive(light: hex(0xFFFFFF), dark: hex(0x18191F))
    static let recessed = adaptive(light: hex(0xECEAE2), dark: hex(0x121318))
    static let pillFill = adaptive(light: hex(0x14141A, alpha: 0.055), dark: hex(0xFFFFFF, alpha: 0.08))
    static let hardwareKey = adaptive(light: hex(0xFFFFFF), dark: hex(0x22242D))

    // Borders
    static let border = adaptive(light: hex(0x14141C, alpha: 0.09), dark: hex(0xFFFFFF, alpha: 0.09))
    static let borderStrong = adaptive(light: hex(0x14141C, alpha: 0.16), dark: hex(0xFFFFFF, alpha: 0.16))

    // Typography
    static let ink = adaptive(light: hex(0x141418), dark: hex(0xF4F3EE))
    static let inkSecondary = adaptive(light: hex(0x5E5D66), dark: hex(0x9A99A4))
    static let inkTertiary = adaptive(light: hex(0x8D8C96), dark: hex(0x666570))

    // Single restrained accent (DESIGN.md §8) + hardware status LEDs
    static let accent = adaptive(light: hex(0x5A67EE), dark: hex(0x7380F8))
    static let accentSoft = adaptive(light: hex(0x5A67EE, alpha: 0.12), dark: hex(0x7380F8, alpha: 0.18))
    static let printerGreen = adaptive(light: hex(0x16A34A), dark: hex(0x22C55E))
    static let printerGreenSoft = adaptive(light: hex(0x16A34A, alpha: 0.13), dark: hex(0x22C55E, alpha: 0.18))
    static let amber = adaptive(light: hex(0xD97706), dark: hex(0xF59E0B))
    static let amberSoft = adaptive(light: hex(0xD97706, alpha: 0.13), dark: hex(0xF59E0B, alpha: 0.18))

    // Mana Medallion gradient stops
    static let manaDiscTop = adaptive(light: hex(0xEAE8DE), dark: hex(0x272933))
    static let manaDiscBottom = adaptive(light: hex(0xDCD9CC), dark: hex(0x1C1D25))

    // Physical thermal receipt stock (always warm paper in both light & dark modes)
    static let thermalPaper = Color(red: 0xFA / 255, green: 0xF9 / 255, blue: 0xF4 / 255)
    static let cardShadowColor = adaptive(light: hex(0x14141C, alpha: 0.07), dark: hex(0x000000, alpha: 0.36))
}

// MARK: - Geometric Cat-Ear Thermal Printer Brand Mark

/// Minimal vector mark: a two-ear pocket thermal printer with a tiny serrated receipt tongue underneath.
@available(iOS 17, macOS 14, *)
struct CatPrinterMark: View {
    var color: Color = Theme.accent
    var lineWidth: CGFloat = 1.9

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height)
            let ox = (size.width - s) / 2
            let oy = (size.height - s) / 2
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: ox + (x / 36) * s, y: oy + (y / 36) * s)
            }

            let stroke = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)

            // Cat-ear housing silhouette
            var bodyPath = Path()
            bodyPath.move(to: pt(7, 13))
            bodyPath.addLine(to: pt(10, 6))
            bodyPath.addLine(to: pt(15, 10.5))
            bodyPath.addLine(to: pt(21, 10.5))
            bodyPath.addLine(to: pt(26, 6))
            bodyPath.addLine(to: pt(29, 13))
            bodyPath.addLine(to: pt(29, 23))
            bodyPath.addQuadCurve(to: pt(25, 27), control: pt(29, 27))
            bodyPath.addLine(to: pt(11, 27))
            bodyPath.addQuadCurve(to: pt(7, 23), control: pt(7, 27))
            bodyPath.closeSubpath()
            ctx.stroke(bodyPath, with: .color(color), style: stroke)

            // Eyes
            let eyeR = max(1.0, s * 0.044)
            let leftEye = pt(13.5, 16.5)
            let rightEye = pt(22.5, 16.5)
            ctx.fill(Path(ellipseIn: CGRect(x: leftEye.x - eyeR, y: leftEye.y - eyeR,
                                             width: eyeR * 2, height: eyeR * 2)),
                     with: .color(color))
            ctx.fill(Path(ellipseIn: CGRect(x: rightEye.x - eyeR, y: rightEye.y - eyeR,
                                             width: eyeR * 2, height: eyeR * 2)),
                     with: .color(color))

            // Tiny ω mouth
            var mouth = Path()
            mouth.move(to: pt(15.6, 19.6))
            mouth.addQuadCurve(to: pt(18, 19.6), control: pt(16.8, 21.3))
            mouth.addQuadCurve(to: pt(20.4, 19.6), control: pt(19.2, 21.3))
            ctx.stroke(mouth, with: .color(color),
                       style: StrokeStyle(lineWidth: max(1.1, lineWidth * 0.8), lineCap: .round, lineJoin: .round))

            // Serrated thermal paper tongue emerging from bottom slot
            var slip = Path()
            slip.move(to: pt(12.2, 27))
            slip.addLine(to: pt(12.2, 31.6))
            slip.addLine(to: pt(14.1, 30.2))
            slip.addLine(to: pt(16.0, 31.6))
            slip.addLine(to: pt(18.0, 30.2))
            slip.addLine(to: pt(20.0, 31.6))
            slip.addLine(to: pt(21.9, 30.2))
            slip.addLine(to: pt(23.8, 31.6))
            slip.addLine(to: pt(23.8, 27))
            ctx.stroke(slip, with: .color(color),
                       style: StrokeStyle(lineWidth: max(1.2, lineWidth * 0.85), lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Subtle Dot-Grid Instrument Texture

@available(iOS 17, macOS 14, *)
struct DotGridBackground: View {
    var spacing: CGFloat = 14
    var dotRadius: CGFloat = 0.8
    var color: Color = Theme.border

    var body: some View {
        Canvas { ctx, size in
            var y: CGFloat = spacing / 2
            while y < size.height {
                var x: CGFloat = spacing / 2
                while x < size.width {
                    let rect = CGRect(x: x - dotRadius, y: y - dotRadius,
                                      width: dotRadius * 2, height: dotRadius * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(color))
                    x += spacing
                }
                y += spacing
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Serrated Thermal Receipt Clip Shape

@available(iOS 17, macOS 14, *)
struct SerratedSlipShape: Shape {
    var toothWidth: CGFloat = 10
    var toothHeight: CGFloat = 4.5

    func path(in rect: CGRect) -> Path {
        let count = max(4, Int(round(rect.width / toothWidth)))
        let step = rect.width / CGFloat(count)
        var p = Path()

        // Top serrated edge
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + toothHeight))
        for i in 0..<count {
            let xMid = rect.minX + (CGFloat(i) + 0.5) * step
            let xEnd = rect.minX + CGFloat(i + 1) * step
            p.addLine(to: CGPoint(x: xMid, y: rect.minY))
            p.addLine(to: CGPoint(x: xEnd, y: rect.minY + toothHeight))
        }

        // Right edge
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - toothHeight))

        // Bottom serrated edge
        for i in stride(from: count - 1, through: 0, by: -1) {
            let xMid = rect.minX + (CGFloat(i) + 0.5) * step
            let xStart = rect.minX + CGFloat(i) * step
            p.addLine(to: CGPoint(x: xMid, y: rect.maxY))
            p.addLine(to: CGPoint(x: xStart, y: rect.maxY - toothHeight))
        }

        p.closeSubpath()
        return p
    }
}

// MARK: - Original IP-Clean Geometric Meowmir Card Back

/// An original tabletop card back (DESIGN.md §8): works instantly offline with zero WotC IP.
@available(iOS 17, macOS 14, *)
struct MeowmirCardBackView: View {
    var cornerRadius: CGFloat = 16

    private let frameTint = Color(red: 0x9A / 255, green: 0xA5 / 255, blue: 0xFF / 255)

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [
                    Color(red: 0x24 / 255, green: 0x27 / 255, blue: 0x3A / 255),
                    Color(red: 0x14 / 255, green: 0x16 / 255, blue: 0x21 / 255),
                    Color(red: 0x0E / 255, green: 0x10 / 255, blue: 0x18 / 255),
                ],
                center: UnitPoint(x: 0.5, y: 0.42),
                startRadius: 12,
                endRadius: 240
            )

            DotGridBackground(spacing: 14, dotRadius: 0.9, color: frameTint.opacity(0.14))
                .padding(14)

            RoundedRectangle(cornerRadius: max(6, cornerRadius - 6))
                .strokeBorder(frameTint.opacity(0.35), lineWidth: 1.4)
                .padding(12)

            RoundedRectangle(cornerRadius: max(4, cornerRadius - 10))
                .strokeBorder(frameTint.opacity(0.18), lineWidth: 0.8)
                .padding(18)

            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color(red: 0x0E / 255, green: 0x10 / 255, blue: 0x18 / 255).opacity(0.78))
                    Circle()
                        .strokeBorder(frameTint.opacity(0.45), lineWidth: 1.5)
                    CatPrinterMark(color: frameTint.opacity(0.92), lineWidth: 2.3)
                        .frame(width: 52, height: 52)
                }
                .frame(width: 108, height: 108)
                .shadow(color: Theme.accent.opacity(0.24), radius: 22)

                Text("MEOWMIR")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(3.0)
                    .foregroundStyle(frameTint.opacity(0.7))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
        )
    }
}
#endif
