import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// `rebar snapshot`: runs the real bar off-screen with live data, renders each display's
/// layer tree over its wallpaper into a PNG, then exits. Needs no Screen Recording grant.
struct SnapshotRequest: Sendable {
    let directory: URL
    let appearance: ColorAppearance?
    let delay: TimeInterval
    let simulateNotch: Bool
    var popups = false
}

@MainActor
enum Snapshot {
    static var request: SnapshotRequest?

    /// Wallpaper shown below the bar so it is judged in context.
    private static let wallpaperBelow: Double = 64

    static func run(_ args: [String]) -> Int32 {
        var directory = URL(fileURLWithPath: "snapshots", isDirectory: true)
        var appearance: ColorAppearance?
        var delay: TimeInterval = 1.5
        var simulateNotch = false
        var popups = false
        var iterator = args.makeIterator()
        while let arg = iterator.next() {
            switch arg {
            case "--dark": appearance = .dark
            case "--light": appearance = .light
            case "--out":
                guard let value = iterator.next() else { return CLIUsage.error("--out needs a directory") }
                directory = URL(fileURLWithPath: (value as NSString).expandingTildeInPath, isDirectory: true)
            case "--delay":
                guard let value = iterator.next().flatMap(Double.init), value >= 0 else {
                    return CLIUsage.error("--delay needs seconds")
                }
                delay = value
            case "--notch":
                simulateNotch = true
            case "--popups":
                popups = true
            default:
                return CLIUsage.error("unknown snapshot option '\(arg)'")
            }
        }
        request = SnapshotRequest(
            directory: directory, appearance: appearance, delay: delay, simulateNotch: simulateNotch, popups: popups
        )
        runBar()
    }

    /// Waits for sources to settle, re-renders, writes the PNGs and exits the process.
    static func schedule(_ request: SnapshotRequest, renderer: BarRenderer, popupHost: PopupHost, rerender: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(request.delay))
            rerender()
            var status = write(renderer.snapshotImages(), request: request)
            if request.popups { status = max(status, await PopupSnapshot.write(popupHost, to: request.directory)) }
            exit(status)
        }
    }

    private static func write(_ shots: [BarRenderer.SnapshotImage], request: SnapshotRequest) -> Int32 {
        guard !shots.isEmpty else {
            CLIOutput.err("rebar: snapshot rendered no displays")
            return 1
        }
        do {
            try FileManager.default.createDirectory(at: request.directory, withIntermediateDirectories: true)
        } catch {
            CLIOutput.err("rebar: cannot create \(request.directory.path): \(error.localizedDescription)")
            return 1
        }
        var status: Int32 = 0
        for (index, shot) in shots.enumerated() {
            let name = "bar-\(shot.appearance.rawValue)-\(index + 1).png"
            let url = request.directory.appendingPathComponent(name)
            guard let image = composite(shot), save(image, to: url) else {
                CLIOutput.err("rebar: failed to write \(url.path)")
                status = 1
                continue
            }
            CLIOutput.out("\(url.path)  (\(shot.displayName))")
        }
        return status
    }

    private static func composite(_ shot: BarRenderer.SnapshotImage) -> CGImage? {
        let scale = shot.scale
        let width = shot.image.width
        let barHeight = shot.image.height
        let height = barHeight + Int((wallpaperBelow * scale).rounded())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: shot.appearance == .dark ? 0.1 : 0.9, alpha: 1)
        context.fill(canvas)
        if let wallpaper = wallpaper(for: shot.screen) {
            // Aspect-fill the full screen, then keep its top strip (CG is y-up).
            let screenSize = CGSize(width: Double(width), height: shot.screen.frame.height * scale)
            let fill = max(screenSize.width / Double(wallpaper.width), screenSize.height / Double(wallpaper.height))
            let drawn = CGSize(width: Double(wallpaper.width) * fill, height: Double(wallpaper.height) * fill)
            let origin = CGPoint(x: (screenSize.width - drawn.width) / 2, y: Double(height) - drawn.height + (drawn.height - screenSize.height) / 2)
            context.draw(wallpaper, in: CGRect(origin: origin, size: drawn))
        }
        let barRect = CGRect(x: 0, y: height - barHeight, width: width, height: barHeight)
        if shot.blur {
            // Stand-in for the system material, which only the window server can draw.
            context.setFillColor(gray: shot.appearance == .dark ? 0.14 : 0.95, alpha: 0.82)
            context.fill(barRect)
        }
        context.draw(shot.image, in: barRect)
        if shot.simulatedNotch {
            drawSimulatedNotch(in: context, width: Double(width), height: Double(height), barHeight: Double(barHeight))
        }
        return context.makeImage()
    }

    /// Paints the notch cut-out over the snapshot so the layout math is visible without a
    /// notched Mac.
    private static func drawSimulatedNotch(in context: CGContext, width: Double, height: Double, barHeight: Double) {
        let notchWidth = min(BarScreenGeometry.simulatedNotchWidth, width)
        let rect = CGRect(
            x: (width - notchWidth) / 2,
            y: height - barHeight + 4,
            width: notchWidth,
            height: barHeight + 24
        )
        context.saveGState()
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        let radius = 12.0
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
        context.restoreGState()
    }

    private static func wallpaper(for screen: NSScreen) -> CGImage? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil)
        else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func save(_ image: CGImage, to url: URL) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination)
    }
}
