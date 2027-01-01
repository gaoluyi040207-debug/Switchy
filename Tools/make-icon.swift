// Draws the app icon. Run from the project folder: swift Tools/make-icon.swift
import AppKit

let folder = URL(filePath: "Switchy/Resources/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: Double(pixels) / 1024, y: Double(pixels) / 1024)

    let tile = NSBezierPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(srgbRed: 0.36, green: 0.30, blue: 0.93, alpha: 1), ending: NSColor(srgbRed: 0.10, green: 0.11, blue: 0.36, alpha: 1))!.draw(in: tile, angle: -90)

    let center = CGPoint(x: 512, y: 512)
    for index in 0..<6 {
        let middle = 90 - Double(index) * 60
        let path = NSBezierPath()
        path.appendArc(withCenter: center, radius: 300, startAngle: middle - 25.5, endAngle: middle + 25.5)
        path.appendArc(withCenter: center, radius: 135, startAngle: middle + 21, endAngle: middle - 21, clockwise: true)
        path.close()
        path.lineJoinStyle = .round
        path.lineWidth = 28
        let color = index == 1 ? NSColor(srgbRed: 1, green: 0.72, blue: 0.20, alpha: 1) : NSColor(white: 1, alpha: 1)
        color.setFill(); color.setStroke()
        path.fill(); path.stroke()
    }
    return bitmap.representation(using: .png, properties: [:])!
}

var images: [String] = []
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)@\(scale)x.png"
        try draw(size * scale).write(to: folder.appending(path: name))
        images.append(#"{"filename":"\#(name)","idiom":"mac","scale":"\#(scale)x","size":"\#(size)x\#(size)"}"#)
    }
}
try Data(#"{"images":[\#(images.joined(separator: ","))],"info":{"author":"xcode","version":1}}"#.utf8).write(to: folder.appending(path: "Contents.json"))
try Data(#"{"info":{"author":"xcode","version":1}}"#.utf8).write(to: folder.deletingLastPathComponent().appending(path: "Contents.json"))
