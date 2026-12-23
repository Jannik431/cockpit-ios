// Draws the app icon (a gauge with the traffic-light zones of the app) in the three iOS appearances.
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

    // Background: indigo gradient (light), near black (dark), black for the system tint (tinted).
    let background: [CGColor] = switch appearance {
    case .light: [color(0x6D5DF6), color(0x3730A3)]
    case .dark: [color(0x24223A), color(0x0E0D16)]
    case .tinted: [gray(0.08), gray(0)]
    }
    let gradient = CGGradient(colorsSpace: nil, colors: background as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(size)), end: CGPoint(x: CGFloat(size), y: 0), options: [])

    // Soft light from the top.
    if appearance != .tinted {
        let glow = CGGradient(colorsSpace: nil, colors: [gray(1, appearance == .light ? 0.18 : 0.08), gray(1, 0)] as CFArray,
                              locations: [0, 1])!
        context.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 980), startRadius: 0,
                                   endCenter: CGPoint(x: 512, y: 980), endRadius: 720, options: [])
    }

    // Gauge: 240° sweep opening downwards, three zones with gaps.
    let center = CGPoint(x: 512, y: 440)
    let radius: CGFloat = 300
    let width: CGFloat = 76
    let zones: [(from: CGFloat, to: CGFloat, color: CGColor)] = switch appearance {
    case .light, .dark: [(210, 122, color(0x34C759)), (98, 52, color(0xFFD60A)), (28, -30, color(0xFF453A))]
    case .tinted: [(210, 122, gray(1)), (98, 52, gray(0.7)), (28, -30, gray(0.45))]
    }
    context.setLineWidth(width)
    context.setLineCap(.round)
    for zone in zones {
        context.setStrokeColor(zone.color)
        context.addArc(center: center, radius: radius, startAngle: zone.from * .pi / 180, endAngle: zone.to * .pi / 180,
                       clockwise: true)
        context.strokePath()
    }

    // Needle pointing into the green zone, with a hub.
    let needleColor = appearance == .light ? gray(1) : gray(0.96)
    let tip = point(center: center, radius: radius - 52, degrees: 140)
    let baseLeft = point(center: center, radius: 40, degrees: 140 + 90)
    let baseRight = point(center: center, radius: 40, degrees: 140 - 90)
    context.setFillColor(needleColor)
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: gray(0, appearance == .tinted ? 0 : 0.3))
    context.move(to: tip)
    context.addLine(to: baseLeft)
    context.addLine(to: baseRight)
    context.closePath()
    context.fillPath()
    context.fillEllipse(in: CGRect(x: center.x - 62, y: center.y - 62, width: 124, height: 124))
    context.setShadow(offset: .zero, blur: 0, color: nil)

    let hubColor: CGColor = switch appearance {
    case .light: color(0x4F46E5)
    case .dark: color(0x24223A)
    case .tinted: gray(0.08)
    }
    context.setFillColor(hubColor)
    context.fillEllipse(in: CGRect(x: center.x - 26, y: center.y - 26, width: 52, height: 52))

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
