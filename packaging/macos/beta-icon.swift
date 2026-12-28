// Apply the channel badge only to the temporary iconset, before signing.
import AppKit
import Foundation

for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    let input = try Data(contentsOf: url)
    guard let source = NSBitmapImageRep(data: input),
          let original = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: source.pixelsWide,
            pixelsHigh: source.pixelsHigh, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let ctx = NSGraphicsContext(bitmapImageRep: original) else { fatalError(path) }
    let n = CGFloat(original.pixelsWide)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    source.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
    let width = round(n * (n <= 32 ? 0.87 : 0.60))
    let height = round(width * 0.43)
    let rect = NSRect(x: n - width, y: 0, width: width, height: height)
    NSColor(srgbRed: 1, green: 0.75, blue: 0.12, alpha: 1).setFill()
    NSBezierPath(roundedRect: rect, xRadius: height * 0.25, yRadius: height * 0.25).fill()
    let label = NSAttributedString(string: "BETA", attributes: [
        .font: NSFont.systemFont(ofSize: width * 0.315, weight: .heavy),
        .foregroundColor: NSColor.black
    ])
    label.draw(at: NSPoint(x: rect.midX - label.size().width/2, y: rect.midY - label.size().height/2))
    NSGraphicsContext.restoreGraphicsState()
    guard let png = original.representation(using: .png, properties: [:]) else { fatalError(path) }
    try png.write(to: url, options: .atomic)
}
