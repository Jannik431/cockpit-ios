// Draws the app icon (the gauge from the app bar, flat) in the three iOS appearances.
// Usage: swift scripts/make-icon.swift   (writes into Cockpit/Resources/Assets.xcassets/AppIcon.appiconset)
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let outputDirectory = URL(fileURLWithPath: "Cockpit/Resources/Assets.xcassets/AppIcon.appiconset")

enum Appearance: String, CaseIterable {
    case light, dark, tinted
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func gray(_ white: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: white, green: white, blue: white, alpha: alpha)
}

/// Angle in degrees, 0 = right, counter-clockwise (CoreGraphics' y axis points up).
func point(center: CGPoint, radius: CGFloat, degrees: CGFloat) -> CGPoint {
    let radians = degrees * .pi / 180
    return CGPoint(x: center.x + cos(radians) * radius, y: center.y + sin(radians) * radius)
}

func draw(_ appearance: Appearance) -> CGImage {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

    // Flat colours of the design system (docs/design-system.md): background, gauge, needle.
    let (background, gauge, needle): (CGColor, CGColor, CGColor) = switch appearance {
    case .light: (color(0x0A5BC4), gray(1), gray(1))
    case .dark: (color(0x1C1C1E), color(0xF5F5F7), color(0x6CB0FF))
    case .tinted: (gray(0), gray(1), gray(0.75))
    }
    context.setFillColor(background)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))

    // Same mark as `AppMark` in the app: gauge open at the bottom, needle to the upper left.
    let center = CGPoint(x: 512, y: 484)
    let radius: CGFloat = 268
    context.setLineWidth(76)
    context.setLineCap(.round)
    context.setStrokeColor(gauge)
    context.addArc(center: center, radius: radius, startAngle: 225 * .pi / 180, endAngle: -45 * .pi / 180, clockwise: true)
    context.strokePath()

    context.setStrokeColor(needle)
    context.move(to: center)
    context.addLine(to: point(center: center, radius: 168, degrees: 140))
    context.strokePath()
    context.setFillColor(needle)
    context.fillEllipse(in: CGRect(x: center.x - 70, y: center.y - 70, width: 140, height: 140))

    return context.makeImage()!
}

for appearance in Appearance.allCases {
    let image = draw(appearance)
    let url = outputDirectory.appendingPathComponent("icon-\(appearance.rawValue).png")
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    precondition(CGImageDestinationFinalize(destination), "could not write \(url.path)")
    print("wrote \(url.path)")
}
