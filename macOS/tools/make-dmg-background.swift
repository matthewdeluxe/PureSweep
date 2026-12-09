// Draws the background of the DMG window: a headline, an arrow from the app to Applications, and a hint
// about the first launch. build.sh places the icons on top (positions must match the constants below).
// Usage: swift tools/make-dmg-background.swift <output.tiff>
//
// Finder draws icon labels black in Light Mode and white in Dark Mode, and the colour can't be changed,
// so the background is a mid-tone that keeps both readable.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "background.tiff"

// Window content size and icon centres, in points from the top left. Keep in step with build.sh.
let W: CGFloat = 640, H: CGFloat = 470
let appX: CGFloat = 165, appsX: CGFloat = 475, rowY: CGFloat = 175

func draw(scale: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)            // points, so Finder shows the 2x version at the right size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    defer { NSGraphicsContext.restoreGraphicsState() }

    func y(_ top: CGFloat) -> CGFloat { H - top }      // AppKit draws from the bottom left

    // Background: purple to blue, like the app's Home and Cleanup pages but lighter.
    let all = NSRect(x: 0, y: 0, width: W, height: H)
    NSGradient(colors: [NSColor(srgbRed: 0.44, green: 0.38, blue: 0.77, alpha: 1),
                        NSColor(srgbRed: 0.30, green: 0.53, blue: 0.78, alpha: 1)])!.draw(in: all, angle: -20)
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.16), NSColor.white.withAlphaComponent(0)])!
        .draw(fromCenter: NSPoint(x: W * 0.5, y: y(rowY)), radius: 0, toCenter: NSPoint(x: W * 0.5, y: y(rowY)), radius: 300, options: [])

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
    shadow.shadowBlurRadius = 4
    shadow.shadowOffset = NSSize(width: 0, height: -1)

    func text(_ s: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat, top: CGFloat) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: NSColor.white.withAlphaComponent(alpha),
            .paragraphStyle: style, .shadow: shadow,
        ]
        let h = (s as NSString).size(withAttributes: attrs).height
        (s as NSString).draw(in: NSRect(x: 20, y: y(top) - h, width: W - 40, height: h), withAttributes: attrs)
    }

    text("Drag PureSweep to Applications", size: 22, weight: .bold, alpha: 1, top: 30)
    text("Then open it from your Applications folder.", size: 13, weight: .medium, alpha: 0.85, top: 62)

    // Arrow between the two icons.
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor.white.withAlphaComponent(0.9).set()
    let from = NSPoint(x: appX + 78, y: y(rowY)), to = NSPoint(x: appsX - 78, y: y(rowY))
    let line = NSBezierPath()
    line.move(to: from)
    line.line(to: NSPoint(x: to.x - 10, y: to.y))
    line.lineWidth = 5
    line.lineCapStyle = .round
    line.setLineDash([0.1, 11], count: 2, phase: 0)
    line.stroke()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: to.x + 4, y: to.y))
    head.line(to: NSPoint(x: to.x - 14, y: to.y + 13))
    head.line(to: NSPoint(x: to.x - 14, y: to.y - 13))
    head.close()
    head.lineJoinStyle = .round
    head.lineWidth = 4
    head.fill()
    head.stroke()
    NSGraphicsContext.restoreGraphicsState()

    text("First time? macOS asks you to approve PureSweep once. The note below shows how.", size: 12, weight: .medium, alpha: 0.85, top: 262)
    return rep
}

// One TIFF holding both sizes, so Finder uses the sharp one on Retina screens.
let tiff = NSBitmapImageRep.tiffRepresentationOfImageReps(in: [draw(scale: 1), draw(scale: 2)], using: .lzw, factor: 0)!
try! tiff.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
