import AppKit
import SwiftUI

/// App icons scaled once to the size the ring needs, because full icons hold ten or more large bitmaps.
final class IconCache {
    private static let size = 72.0
    private var cache: [String: NSImage] = [:]

    init() {
        // Icon style and dark icons can change with the system appearance.
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.cache = [:] }
        }
    }

    func icon(forFile path: String?, fallback: NSImage? = nil) -> NSImage {
        if let path, let live = Self.liveIcon(forFile: path) { return live }
        if let path, let cached = cache[path] { return cached }
        let source = path.map { NSWorkspace.shared.icon(forFile: $0) } ?? fallback ?? NSImage(named: NSImage.applicationIconName)!
        let icon = Self.scaled(source)
        if let path { cache[path] = icon }
        return icon
    }

    private static func scaled(_ image: NSImage) -> NSImage {
        let size = CGSize(width: size, height: size)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return image }
        bitmap.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let result = NSImage(size: size)
        result.addRepresentation(bitmap)
        return result
    }

    /// Calendar shows today's date and Clock shows the time, as they do in the Dock.
    static func liveIcon(forFile path: String, date: Date = .now) -> NSImage? {
        let view: AnyView
        switch path.trimmingSuffix("/") {
        case "/System/Applications/Calendar.app": view = AnyView(CalendarIcon(date: date))
        case "/System/Applications/Clock.app": view = AnyView(ClockIcon(date: date))
        default: return nil
        }
        let renderer = ImageRenderer(content: view.frame(width: 58, height: 58).frame(width: size, height: size))
        renderer.scale = 2
        return renderer.nsImage
    }
}

private extension String {
    func trimmingSuffix(_ suffix: String) -> String { hasSuffix(suffix) ? String(dropLast(suffix.count)) : self }
}

struct CalendarIcon: View {
    var date: Date

    var body: some View {
        VStack(spacing: -3) {
            Text(date, format: .dateTime.month(.abbreviated)).textCase(.uppercase)
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.red)
            Text(date, format: .dateTime.day()).font(.system(size: 34, weight: .regular)).foregroundStyle(.black)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [.white, Color(white: 0.93)], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 13, style: .continuous))
    }
}

struct ClockIcon: View {
    var date: Date

    var body: some View {
        let time = Calendar.current.dateComponents([.hour, .minute], from: date)
        let minute = Double(time.minute ?? 0), hour = Double(time.hour ?? 0) + minute / 60
        ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color(white: 0.1))
            Circle().fill(.white).padding(4)
            ForEach(0..<12) { mark in
                Capsule().fill(.black).frame(width: mark % 3 == 0 ? 2 : 1, height: 4).offset(y: -21).rotationEffect(.degrees(Double(mark) * 30))
            }
            hand(length: 13, width: 3, color: .black, degrees: hour * 30)
            hand(length: 19, width: 2, color: .black, degrees: minute * 6)
            Circle().fill(.orange).frame(width: 4, height: 4)
        }
    }

    private func hand(length: Double, width: Double, color: Color, degrees: Double) -> some View {
        Capsule().fill(color).frame(width: width, height: length).offset(y: -length / 2).rotationEffect(.degrees(degrees))
    }
}
