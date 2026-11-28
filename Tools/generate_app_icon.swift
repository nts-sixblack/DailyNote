import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Run from the repository root with swift Tools/generate_app_icon.swift.
let catalog = URL(fileURLWithPath: "DailyNote/Assets.xcassets", isDirectory: true)
let iconSet = catalog.appendingPathComponent("AppIcon.appiconset", isDirectory: true)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32) -> CGColor {
    CGColor(
        red: CGFloat((hex >> 16) & 255) / 255,
        green: CGFloat((hex >> 8) & 255) / 255,
        blue: CGFloat(hex & 255) / 255,
        alpha: 1
    )
}

struct Palette {
    let ground: UInt32
    let paper: UInt32
    let fold: UInt32
    let ink: UInt32

    static let standard = Palette(ground: 0x164C46, paper: 0xF4FAF5, fold: 0x9ED5C5, ink: 0x1B6157)
    static let dark = Palette(ground: 0x102D29, paper: 0xD5F2E8, fold: 0x79BCAB, ink: 0x164C46)
    static let tinted = Palette(ground: 0x111111, paper: 0xF5F5F5, fold: 0xAAAAAA, ink: 0x222222)
}

func draw(size: Int, palette: Palette, roundedTile: Bool, to url: URL) {
    let alpha = roundedTile ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace, bitmapInfo: alpha.rawValue
    )!
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: CGFloat(size) / 1024, y: -CGFloat(size) / 1024)

    context.setFillColor(color(palette.ground))
    if roundedTile {
        context.addPath(CGPath(
            roundedRect: CGRect(x: 60, y: 60, width: 904, height: 904),
            cornerWidth: 207, cornerHeight: 207, transform: nil
        ))
        context.fillPath()
    } else {
        context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    }

    // The folded corner gives the sheet a distinctive silhouette at Home Screen sizes.
    let page = CGMutablePath()
    page.move(to: CGPoint(x: 358, y: 218))
    page.addLine(to: CGPoint(x: 563, y: 218))
    page.addQuadCurve(to: CGPoint(x: 586, y: 227), control: CGPoint(x: 577, y: 218))
    page.addLine(to: CGPoint(x: 722, y: 363))
    page.addQuadCurve(to: CGPoint(x: 732, y: 387), control: CGPoint(x: 732, y: 373))
    page.addLine(to: CGPoint(x: 732, y: 744))
    page.addQuadCurve(to: CGPoint(x: 678, y: 798), control: CGPoint(x: 732, y: 798))
    page.addLine(to: CGPoint(x: 358, y: 798))
    page.addQuadCurve(to: CGPoint(x: 304, y: 744), control: CGPoint(x: 304, y: 798))
    page.addLine(to: CGPoint(x: 304, y: 272))
    page.addQuadCurve(to: CGPoint(x: 358, y: 218), control: CGPoint(x: 304, y: 218))
    page.closeSubpath()
    context.setFillColor(color(palette.paper))
    context.addPath(page)
    context.fillPath()

    let fold = CGMutablePath()
    fold.move(to: CGPoint(x: 568, y: 219))
    fold.addLine(to: CGPoint(x: 731, y: 381))
    fold.addLine(to: CGPoint(x: 606, y: 381))
    fold.addQuadCurve(to: CGPoint(x: 568, y: 343), control: CGPoint(x: 568, y: 381))
    fold.closeSubpath()
    context.saveGState()
    context.addPath(page)
    context.clip()
    context.setFillColor(color(palette.fold))
    context.addPath(fold)
    context.fillPath()
    context.restoreGState()

    context.setStrokeColor(color(palette.ink))
    context.setLineWidth(32)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    for (y, end) in [(436.0, 536.0), (520.0, 620.0), (604.0, 481.0)] {
        context.move(to: CGPoint(x: 390, y: y))
        context.addLine(to: CGPoint(x: end, y: y))
    }
    context.move(to: CGPoint(x: 553, y: 650))
    context.addLine(to: CGPoint(x: 586, y: 683))
    context.addLine(to: CGPoint(x: 646, y: 622))
    context.strokePath()

    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(destination), "Could not write \(url.path)")
}

draw(size: 1024, palette: .standard, roundedTile: false, to: iconSet.appendingPathComponent("iOS.png"))
draw(size: 1024, palette: .dark, roundedTile: false, to: iconSet.appendingPathComponent("iOS-Dark.png"))
draw(size: 1024, palette: .tinted, roundedTile: false, to: iconSet.appendingPathComponent("iOS-Tinted.png"))
for size in [16, 32, 64, 128, 256, 512, 1024] {
    draw(size: size, palette: .standard, roundedTile: true, to: iconSet.appendingPathComponent("mac-\(size).png"))
}

let markSet = catalog.appendingPathComponent("BrandMark.imageset", isDirectory: true)
try FileManager.default.createDirectory(at: markSet, withIntermediateDirectories: true)
draw(size: 192, palette: .standard, roundedTile: false, to: markSet.appendingPathComponent("BrandMark.png"))
