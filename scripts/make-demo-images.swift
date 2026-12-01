#!/usr/bin/env swift
// Draws the demo-mode images in Resources/Demo/ (debug builds only, see docs/SCREENSHOTS.md).
// Everything is drawn here with Core Graphics: no photos, fonts or artwork from elsewhere,
// so the output is ours and is released under CC0 (see Resources/Demo/LICENSE.md).
// Usage: swift scripts/make-demo-images.swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outDir = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("../Resources/Demo")
    .standardizedFileURL
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// A drawing context with the origin at the top left, like a screen.
func canvas(_ w: Int, _ h: Int, opaque: Bool, draw: (CGContext) -> Void) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = opaque ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: info)!
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: 1, y: -1)
    draw(ctx)
    return ctx.makeImage()!
}

func save(_ image: CGImage, _ name: String, jpeg: Bool) {
    let url = outDir.appendingPathComponent(name)
    let type = (jpeg ? UTType.jpeg : UTType.png).identifier as CFString
    let dest = CGImageDestinationCreateWithURL(url as CFURL, type, 1, nil)!
    let options = jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary : nil
    CGImageDestinationAddImage(dest, image, options)
    CGImageDestinationFinalize(dest)
    print("wrote \(name)")
}

/// Fills `clip` (the whole canvas when nil) with a linear gradient.
func linear(_ ctx: CGContext, _ colors: [CGColor], from: CGPoint, to: CGPoint, clip: CGRect? = nil) {
    ctx.saveGState()
    defer { ctx.restoreGState() }
    if let clip { ctx.clip(to: clip) }
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                              colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(gradient, start: from, end: to,
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func fillPath(_ ctx: CGContext, _ color: CGColor, _ build: (CGMutablePath) -> Void) {
    let path = CGMutablePath()
    build(path)
    ctx.addPath(path)
    ctx.setFillColor(color)
    ctx.fillPath()
}

/// A ridge line of hills across the image, from `base` (fraction of height) with a few bumps.
func ridge(_ ctx: CGContext, w: CGFloat, h: CGFloat, base: CGFloat, peaks: [(CGFloat, CGFloat)], color: CGColor) {
    fillPath(ctx, color) { p in
        p.move(to: CGPoint(x: 0, y: h))
        p.addLine(to: CGPoint(x: 0, y: base * h))
        var lastX: CGFloat = 0
        for (x, height) in peaks {
            let px = x * w
            p.addQuadCurve(to: CGPoint(x: px, y: (base - height) * h),
                           control: CGPoint(x: (lastX + px) / 2, y: base * h))
            lastX = px
        }
        p.addQuadCurve(to: CGPoint(x: w, y: base * h), control: CGPoint(x: (lastX + w) / 2, y: base * h))
        p.addLine(to: CGPoint(x: w, y: h))
        p.closeSubpath()
    }
}

// MARK: - Photos (720 × 720)

let side = 720
let s = CGFloat(side)

save(canvas(side, side, opaque: true) { ctx in
    // Sunset over a lake.
    linear(ctx, [rgb(0x2B1E5C), rgb(0xC2456B), rgb(0xF6A04D), rgb(0xFFD98A)],
           from: .zero, to: CGPoint(x: 0, y: s * 0.62))
    ctx.setFillColor(rgb(0xFFF1C1))
    ctx.fillEllipse(in: CGRect(x: s * 0.40, y: s * 0.44, width: s * 0.2, height: s * 0.2))
    ridge(ctx, w: s, h: s, base: 0.62, peaks: [(0.2, 0.10), (0.45, 0.05), (0.75, 0.13), (0.95, 0.06)],
          color: rgb(0x3A2347))
    linear(ctx, [rgb(0xE0805A), rgb(0x2A1F4F)], from: CGPoint(x: 0, y: s * 0.62), to: CGPoint(x: 0, y: s),
           clip: CGRect(x: 0, y: s * 0.62, width: s, height: s * 0.38))
    ctx.setFillColor(rgb(0xFFE7A8, 0.55))
    for i in 0..<9 {
        let y = s * (0.66 + CGFloat(i) * 0.035)
        let half = s * (0.11 - CGFloat(i) * 0.008)
        ctx.fill(CGRect(x: s / 2 - half, y: y, width: half * 2, height: 4))
    }
}, "photo-sunset.jpg", jpeg: true)

save(canvas(side, side, opaque: true) { ctx in
    // Snowy mountains on a clear day.
    linear(ctx, [rgb(0x5BA7E8), rgb(0xCFE8FA)], from: .zero, to: CGPoint(x: 0, y: s * 0.7))
    ridge(ctx, w: s, h: s, base: 0.66, peaks: [(0.3, 0.38), (0.62, 0.26), (0.9, 0.33)], color: rgb(0x6E7F99))
    fillPath(ctx, rgb(0xF4F7FB)) { p in
        p.move(to: CGPoint(x: s * 0.3, y: s * 0.28))
        p.addLine(to: CGPoint(x: s * 0.22, y: s * 0.38))
        p.addLine(to: CGPoint(x: s * 0.29, y: s * 0.36))
        p.addLine(to: CGPoint(x: s * 0.34, y: s * 0.39))
        p.addLine(to: CGPoint(x: s * 0.38, y: s * 0.37))
        p.closeSubpath()
    }
    ridge(ctx, w: s, h: s, base: 0.8, peaks: [(0.15, 0.12), (0.5, 0.08), (0.8, 0.14)], color: rgb(0x2F6B4F))
    ctx.setFillColor(rgb(0x1F4E3A))
    ctx.fill(CGRect(x: 0, y: s * 0.8, width: s, height: s * 0.2))
    ctx.setFillColor(rgb(0x173D2D))
    for i in 0..<12 {
        let x = s * (0.04 + CGFloat(i) * 0.085)
        let h = s * (0.1 + CGFloat((i * 7) % 5) * 0.015)
        fillPath(ctx, rgb(0x173D2D)) { p in
            p.move(to: CGPoint(x: x, y: s * 0.86 - h))
            p.addLine(to: CGPoint(x: x - s * 0.035, y: s * 0.86))
            p.addLine(to: CGPoint(x: x + s * 0.035, y: s * 0.86))
            p.closeSubpath()
        }
    }
}, "photo-mountains.jpg", jpeg: true)

save(canvas(side, side, opaque: true) { ctx in
    // Beach with turquoise water.
    linear(ctx, [rgb(0x7CC8F2), rgb(0xE6F6FF)], from: .zero, to: CGPoint(x: 0, y: s * 0.45))
    ctx.setFillColor(rgb(0xFFFFFF, 0.9))
    for (x, y, r) in [(0.2, 0.15, 0.06), (0.27, 0.13, 0.08), (0.34, 0.16, 0.05), (0.7, 0.22, 0.05), (0.76, 0.2, 0.07)] {
        ctx.fillEllipse(in: CGRect(x: s * x - s * r, y: s * y - s * r * 0.6, width: s * r * 2, height: s * r * 1.2))
    }
    linear(ctx, [rgb(0x1E88B8), rgb(0x3FC6C9)], from: CGPoint(x: 0, y: s * 0.45), to: CGPoint(x: 0, y: s * 0.68),
           clip: CGRect(x: 0, y: s * 0.45, width: s, height: s * 0.25))
    fillPath(ctx, rgb(0xF3DDB0)) { p in
        p.move(to: CGPoint(x: 0, y: s * 0.7))
        p.addQuadCurve(to: CGPoint(x: s, y: s * 0.62), control: CGPoint(x: s * 0.5, y: s * 0.74))
        p.addLine(to: CGPoint(x: s, y: s))
        p.addLine(to: CGPoint(x: 0, y: s))
        p.closeSubpath()
    }
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.85))
    ctx.setLineWidth(6)
    ctx.move(to: CGPoint(x: 0, y: s * 0.69))
    ctx.addQuadCurve(to: CGPoint(x: s, y: s * 0.61), control: CGPoint(x: s * 0.5, y: s * 0.72))
    ctx.strokePath()
    // A beach umbrella.
    ctx.setStrokeColor(rgb(0x6B4B2A))
    ctx.setLineWidth(8)
    ctx.move(to: CGPoint(x: s * 0.68, y: s * 0.62))
    ctx.addLine(to: CGPoint(x: s * 0.64, y: s * 0.85))
    ctx.strokePath()
    fillPath(ctx, rgb(0xE8505B)) { p in
        p.move(to: CGPoint(x: s * 0.52, y: s * 0.64))
        p.addQuadCurve(to: CGPoint(x: s * 0.84, y: s * 0.6), control: CGPoint(x: s * 0.66, y: s * 0.46))
        p.closeSubpath()
    }
}, "photo-beach.jpg", jpeg: true)

save(canvas(side, side, opaque: true) { ctx in
    // A tent under the night sky.
    linear(ctx, [rgb(0x0B1030), rgb(0x24306B), rgb(0x3B4A8A)], from: .zero, to: CGPoint(x: 0, y: s * 0.75))
    var seed: UInt32 = 7
    func next() -> CGFloat { seed = seed &* 1_103_515_245 &+ 12345; return CGFloat((seed >> 8) % 1000) / 1000 }
    for _ in 0..<140 {
        let r = 1 + next() * 2.5
        ctx.setFillColor(rgb(0xFFFFFF, 0.5 + next() * 0.5))
        ctx.fillEllipse(in: CGRect(x: next() * s, y: next() * s * 0.6, width: r, height: r))
    }
    ctx.setFillColor(rgb(0xF5F1DC))
    ctx.fillEllipse(in: CGRect(x: s * 0.72, y: s * 0.1, width: s * 0.12, height: s * 0.12))
    ctx.setFillColor(rgb(0x0B1030))
    ctx.fillEllipse(in: CGRect(x: s * 0.75, y: s * 0.09, width: s * 0.12, height: s * 0.12))
    ridge(ctx, w: s, h: s, base: 0.78, peaks: [(0.25, 0.1), (0.6, 0.05), (0.9, 0.09)], color: rgb(0x141B3D))
    ctx.setFillColor(rgb(0x10162F))
    ctx.fill(CGRect(x: 0, y: s * 0.78, width: s, height: s * 0.22))
    fillPath(ctx, rgb(0xF2A541)) { p in
        p.move(to: CGPoint(x: s * 0.42, y: s * 0.6))
        p.addLine(to: CGPoint(x: s * 0.24, y: s * 0.86))
        p.addLine(to: CGPoint(x: s * 0.6, y: s * 0.86))
        p.closeSubpath()
    }
    fillPath(ctx, rgb(0xFFE0A3)) { p in
        p.move(to: CGPoint(x: s * 0.42, y: s * 0.7))
        p.addLine(to: CGPoint(x: s * 0.37, y: s * 0.86))
        p.addLine(to: CGPoint(x: s * 0.47, y: s * 0.86))
        p.closeSubpath()
    }
}, "photo-night.jpg", jpeg: true)

// MARK: - Avatars (256 × 256, flat portraits and group icons)

struct Person {
    let file: String
    let background: (UInt32, UInt32)
    let skin: UInt32
    let hair: UInt32
    let shirt: UInt32
    let longHair: Bool
}

let people = [
    Person(file: "avatar-alex.png", background: (0x7FB3F5, 0x4A7FD9), skin: 0xE8B996, hair: 0x3B2A20, shirt: 0x2D3E50, longHair: false),
    Person(file: "avatar-emma.png", background: (0xF7B5C8, 0xE0728F), skin: 0xF2CDB0, hair: 0xA0522D, shirt: 0xFFFFFF, longHair: true),
    Person(file: "avatar-sam.png", background: (0x9EE2B8, 0x3FAF7A), skin: 0x8D5A3B, hair: 0x1C1C1C, shirt: 0xF2C14E, longHair: false),
    Person(file: "avatar-zoe.png", background: (0xD4B8F5, 0x8E63D6), skin: 0xC68E65, hair: 0x2B1B14, shirt: 0x5BC0BE, longHair: true),
]

let a = 256
let A = CGFloat(a)

for person in people {
    save(canvas(a, a, opaque: true) { ctx in
        linear(ctx, [rgb(person.background.0), rgb(person.background.1)], from: .zero, to: CGPoint(x: A, y: A))
        if person.longHair {
            fillPath(ctx, rgb(person.hair)) { p in
                p.addRoundedRect(in: CGRect(x: A * 0.28, y: A * 0.22, width: A * 0.44, height: A * 0.5),
                                 cornerWidth: A * 0.2, cornerHeight: A * 0.2)
            }
        }
        // Shoulders.
        fillPath(ctx, rgb(person.shirt)) { p in
            p.addEllipse(in: CGRect(x: A * 0.14, y: A * 0.72, width: A * 0.72, height: A * 0.6))
        }
        // Neck and head.
        ctx.setFillColor(rgb(person.skin))
        ctx.fill(CGRect(x: A * 0.44, y: A * 0.58, width: A * 0.12, height: A * 0.16))
        ctx.fillEllipse(in: CGRect(x: A * 0.33, y: A * 0.28, width: A * 0.34, height: A * 0.38))
        // Hair on top.
        fillPath(ctx, rgb(person.hair)) { p in
            p.move(to: CGPoint(x: A * 0.32, y: A * 0.44))
            p.addQuadCurve(to: CGPoint(x: A * 0.68, y: A * 0.44), control: CGPoint(x: A * 0.5, y: A * 0.12))
            p.addQuadCurve(to: CGPoint(x: A * 0.32, y: A * 0.44), control: CGPoint(x: A * 0.52, y: A * 0.3))
        }
        // Eyes and smile.
        ctx.setFillColor(rgb(0x2A1E1A))
        ctx.fillEllipse(in: CGRect(x: A * 0.42, y: A * 0.45, width: A * 0.035, height: A * 0.045))
        ctx.fillEllipse(in: CGRect(x: A * 0.545, y: A * 0.45, width: A * 0.035, height: A * 0.045))
        ctx.setStrokeColor(rgb(0x2A1E1A))
        ctx.setLineWidth(A * 0.018)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: A * 0.45, y: A * 0.555))
        ctx.addQuadCurve(to: CGPoint(x: A * 0.55, y: A * 0.555), control: CGPoint(x: A * 0.5, y: A * 0.6))
        ctx.strokePath()
    }, person.file, jpeg: false)
}

/// A group avatar: a gradient with a simple white symbol.
func groupAvatar(_ file: String, _ colors: (UInt32, UInt32), symbol: (CGContext) -> Void) {
    save(canvas(a, a, opaque: true) { ctx in
        linear(ctx, [rgb(colors.0), rgb(colors.1)], from: .zero, to: CGPoint(x: A, y: A))
        ctx.setFillColor(rgb(0xFFFFFF, 0.95))
        ctx.setStrokeColor(rgb(0xFFFFFF, 0.95))
        symbol(ctx)
    }, file, jpeg: false)
}

groupAvatar("avatar-family.png", (0xFFC371, 0xFF7E5F)) { ctx in
    // A house.
    fillPath(ctx, rgb(0xFFFFFF, 0.95)) { p in
        p.move(to: CGPoint(x: A * 0.5, y: A * 0.24))
        p.addLine(to: CGPoint(x: A * 0.22, y: A * 0.48))
        p.addLine(to: CGPoint(x: A * 0.78, y: A * 0.48))
        p.closeSubpath()
        p.addRect(CGRect(x: A * 0.3, y: A * 0.47, width: A * 0.4, height: A * 0.3))
    }
    fillPath(ctx, rgb(0xFF9966)) { p in
        p.addRoundedRect(in: CGRect(x: A * 0.45, y: A * 0.6, width: A * 0.1, height: A * 0.17),
                         cornerWidth: 4, cornerHeight: 4)
    }
}

groupAvatar("avatar-team.png", (0x5EE7DF, 0x3D8BD9)) { ctx in
    // A briefcase.
    ctx.setLineWidth(A * 0.04)
    ctx.addPath(CGPath(roundedRect: CGRect(x: A * 0.4, y: A * 0.26, width: A * 0.2, height: A * 0.14),
                       cornerWidth: A * 0.04, cornerHeight: A * 0.04, transform: nil))
    ctx.strokePath()
    fillPath(ctx, rgb(0xFFFFFF, 0.95)) { p in
        p.addRoundedRect(in: CGRect(x: A * 0.22, y: A * 0.36, width: A * 0.56, height: A * 0.38),
                         cornerWidth: A * 0.06, cornerHeight: A * 0.06)
    }
    ctx.setFillColor(rgb(0x3D8BD9))
    ctx.fill(CGRect(x: A * 0.22, y: A * 0.5, width: A * 0.56, height: A * 0.025))
}

groupAvatar("avatar-trip.png", (0x96E6A1, 0x2E9E6B)) { ctx in
    // A tent with a pennant.
    fillPath(ctx, rgb(0xFFFFFF, 0.95)) { p in
        p.move(to: CGPoint(x: A * 0.5, y: A * 0.28))
        p.addLine(to: CGPoint(x: A * 0.2, y: A * 0.74))
        p.addLine(to: CGPoint(x: A * 0.8, y: A * 0.74))
        p.closeSubpath()
    }
    fillPath(ctx, rgb(0x2E9E6B)) { p in
        p.move(to: CGPoint(x: A * 0.5, y: A * 0.48))
        p.addLine(to: CGPoint(x: A * 0.41, y: A * 0.74))
        p.addLine(to: CGPoint(x: A * 0.59, y: A * 0.74))
        p.closeSubpath()
    }
    ctx.setLineWidth(A * 0.025)
    ctx.move(to: CGPoint(x: A * 0.5, y: A * 0.28))
    ctx.addLine(to: CGPoint(x: A * 0.5, y: A * 0.16))
    ctx.strokePath()
    fillPath(ctx, rgb(0xFFE066)) { p in
        p.move(to: CGPoint(x: A * 0.51, y: A * 0.16))
        p.addLine(to: CGPoint(x: A * 0.64, y: A * 0.2))
        p.addLine(to: CGPoint(x: A * 0.51, y: A * 0.24))
        p.closeSubpath()
    }
}

// MARK: - Sticker (512 × 512, transparent)

// A white die-cut border, sun rays, and a face clipped to a circle.
save(canvas(512, 512, opaque: false) { ctx in
    let S: CGFloat = 512
    ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 14, color: rgb(0x000000, 0.25))
    ctx.setFillColor(rgb(0xFFFFFF))
    ctx.fillEllipse(in: CGRect(x: S * 0.06, y: S * 0.06, width: S * 0.88, height: S * 0.88))
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.saveGState()
    ctx.translateBy(x: S / 2, y: S / 2)
    for i in 0..<12 {
        ctx.saveGState()
        ctx.rotate(by: CGFloat(i) * .pi / 6)
        fillPath(ctx, rgb(0xFFA41B)) { p in
            p.move(to: CGPoint(x: -S * 0.055, y: -S * 0.28))
            p.addLine(to: CGPoint(x: 0, y: -S * 0.4))
            p.addLine(to: CGPoint(x: S * 0.055, y: -S * 0.28))
            p.closeSubpath()
        }
        ctx.restoreGState()
    }
    ctx.restoreGState()
    let face = CGRect(x: S * 0.22, y: S * 0.22, width: S * 0.56, height: S * 0.56)
    ctx.saveGState()
    ctx.addEllipse(in: face)
    ctx.clip()
    linear(ctx, [rgb(0xFFE76A), rgb(0xFFB627)], from: CGPoint(x: 0, y: face.minY), to: CGPoint(x: 0, y: face.maxY))
    ctx.restoreGState()
    // Sunglasses.
    ctx.setFillColor(rgb(0x23232B))
    ctx.addPath(CGPath(roundedRect: CGRect(x: S * 0.3, y: S * 0.4, width: S * 0.17, height: S * 0.11),
                       cornerWidth: S * 0.04, cornerHeight: S * 0.04, transform: nil))
    ctx.addPath(CGPath(roundedRect: CGRect(x: S * 0.53, y: S * 0.4, width: S * 0.17, height: S * 0.11),
                       cornerWidth: S * 0.04, cornerHeight: S * 0.04, transform: nil))
    ctx.fillPath()
    ctx.fill(CGRect(x: S * 0.46, y: S * 0.42, width: S * 0.08, height: S * 0.02))
    ctx.setFillColor(rgb(0xFFFFFF, 0.6))
    ctx.fill(CGRect(x: S * 0.33, y: S * 0.42, width: S * 0.04, height: S * 0.02))
    ctx.fill(CGRect(x: S * 0.56, y: S * 0.42, width: S * 0.04, height: S * 0.02))
    // Cheeks and a big smile.
    ctx.setFillColor(rgb(0xFF7A59, 0.5))
    ctx.fillEllipse(in: CGRect(x: S * 0.27, y: S * 0.54, width: S * 0.08, height: S * 0.05))
    ctx.fillEllipse(in: CGRect(x: S * 0.65, y: S * 0.54, width: S * 0.08, height: S * 0.05))
    fillPath(ctx, rgb(0x7A2E1F)) { p in
        p.move(to: CGPoint(x: S * 0.38, y: S * 0.58))
        p.addQuadCurve(to: CGPoint(x: S * 0.62, y: S * 0.58), control: CGPoint(x: S * 0.5, y: S * 0.74))
        p.closeSubpath()
    }
}, "sticker-sun.png", jpeg: false)

// MARK: - File card preview (520 × 220, the top of the sample PDF's first page)

save(canvas(520, 220, opaque: true) { ctx in
    ctx.setFillColor(rgb(0xFFFFFF))
    ctx.fill(CGRect(x: 0, y: 0, width: 520, height: 220))
    linear(ctx, [rgb(0x96E6A1), rgb(0x2E9E6B)], from: .zero, to: CGPoint(x: 520, y: 100),
           clip: CGRect(x: 0, y: 0, width: 520, height: 100))
    // A tent like the group avatar, as the page's header picture.
    fillPath(ctx, rgb(0xFFFFFF, 0.95)) { p in
        p.move(to: CGPoint(x: 260, y: 20))
        p.addLine(to: CGPoint(x: 222, y: 82))
        p.addLine(to: CGPoint(x: 298, y: 82))
        p.closeSubpath()
    }
    // Title and body lines.
    ctx.setFillColor(rgb(0x23323B))
    ctx.fill(CGRect(x: 32, y: 122, width: 220, height: 16))
    ctx.setFillColor(rgb(0xB8C2C8))
    for (i, w) in [456, 420, 440, 300].enumerated() {
        ctx.fill(CGRect(x: 32, y: 154 + CGFloat(i) * 18, width: CGFloat(w), height: 8))
    }
}, "doc-plan.png", jpeg: false)
