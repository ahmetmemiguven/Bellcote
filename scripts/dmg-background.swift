// Draws the .dmg window background: an arrow from Bellcote.app to the Applications link and a
// one-line hint. Writes a 1x and a 2x PNG; scripts/make-dmg-layout.sh joins them into
// Resources/DMG/background.tiff. The window and icon positions there must match the constants here.
// Usage: swift scripts/dmg-background.swift <output folder>
import AppKit

let width: CGFloat = 660
let height: CGFloat = 400
// Icon centres in Finder's coordinates (origin top-left), the same as in make-dmg-layout.sh.
let appCenter = CGPoint(x: 180, y: 180)
let linkCenter = CGPoint(x: 480, y: 180)

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")

func render(scale: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    // Flip so the drawing uses Finder's top-left origin.
    let cg = context.cgContext
    cg.translateBy(x: 0, y: height)
    cg.scaleBy(x: 1, y: -1)

    // Light background: Finder keeps dark icon labels on a background picture, also in Dark Mode.
    let gradient = NSGradient(colors: [NSColor(srgbRed: 0.98, green: 0.97, blue: 0.96, alpha: 1),
                                       NSColor(srgbRed: 0.93, green: 0.91, blue: 0.90, alpha: 1)])!
    gradient.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: 90)

    // Arrow between the two icons (128 pt icons, so leave about 80 pt around each centre).
    let ink = NSColor(srgbRed: 0.62, green: 0.17, blue: 0.20, alpha: 0.85)
    ink.setStroke()
    let startX = appCenter.x + 86
    let endX = linkCenter.x - 86
    let y = appCenter.y
    let control2 = NSPoint(x: endX - 50, y: y - 22)
    let shaft = NSBezierPath()
    shaft.move(to: NSPoint(x: startX, y: y))
    shaft.curve(to: NSPoint(x: endX, y: y),
                controlPoint1: NSPoint(x: startX + 50, y: y - 22),
                controlPoint2: control2)
    shaft.lineWidth = 4
    shaft.lineCapStyle = .round
    shaft.stroke()
    // Arrowhead symmetric around the curve's direction at its end.
    let dx = endX - control2.x, dy = y - control2.y
    let angle = atan2(dy, dx)
    let length: CGFloat = 16
    func barb(_ offset: CGFloat) -> NSPoint {
        NSPoint(x: endX - length * cos(angle + offset), y: y - length * sin(angle + offset))
    }
    let head = NSBezierPath()
    head.move(to: barb(.pi / 5))
    head.line(to: NSPoint(x: endX, y: y))
    head.line(to: barb(-.pi / 5))
    head.lineWidth = 4
    head.lineCapStyle = .round
    head.lineJoinStyle = .round
    head.stroke()

    // Hint under the icons (their labels end around y = 265).
    let text = "Drag Bellcote to Applications to install it"
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 15, weight: .medium),
        .foregroundColor: NSColor(srgbRed: 0.33, green: 0.31, blue: 0.31, alpha: 1),
        .paragraphStyle: paragraph,
    ]
    // Text draws upside down in the flipped context, so draw it in an unflipped one.
    cg.saveGState()
    cg.translateBy(x: 0, y: height)
    cg.scaleBy(x: 1, y: -1)
    NSAttributedString(string: text, attributes: attrs)
        .draw(in: NSRect(x: 0, y: height - 320 - 20, width: width, height: 22))
    cg.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
try render(scale: 1).write(to: outDir.appendingPathComponent("background.png"))
try render(scale: 2).write(to: outDir.appendingPathComponent("background@2x.png"))
print("✅ \(outDir.path)/background.png, background@2x.png")
