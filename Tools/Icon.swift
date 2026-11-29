import AppKit

// Draw each representation in its native resolution so Finder and Spotlight both get a crisp icon.
let directory = URL(fileURLWithPath: CommandLine.arguments[1])
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 100, y: CGFloat(pixels) / 100)
        let tile = NSBezierPath(roundedRect: NSRect(x: 6, y: 6, width: 88, height: 88), xRadius: 20, yRadius: 20)
        let top = NSColor(srgbRed: 0.18, green: 0.49, blue: 0.43, alpha: 1)
        let bottom = NSColor(srgbRed: 0.04, green: 0.24, blue: 0.24, alpha: 1)
        NSGradient(starting: bottom, ending: top)!.draw(in: tile, angle: 90)
        let ivory = NSColor(srgbRed: 0.94, green: 0.99, blue: 0.92, alpha: 1)
        ivory.setStroke()
        let pocket = NSBezierPath(roundedRect: NSRect(x: 22, y: 29, width: 56, height: 42), xRadius: 8, yRadius: 8)
        pocket.lineWidth = 4
        pocket.stroke()
        ivory.setFill()
        NSBezierPath(roundedRect: NSRect(x: 39, y: 61, width: 22, height: 11), xRadius: 4, yRadius: 4).fill()
        for x in [34, 46, 58] {
            NSBezierPath(ovalIn: NSRect(x: x, y: 41, width: 8, height: 8)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        let name = "icon_\(points)x\(points)\(suffix).png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
