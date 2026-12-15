import SwiftUI

/// Renders only the supplied view hierarchy. Never orders a window on screen or reads screen pixels.
@MainActor
public enum ZenSnapshot {
    public enum Failure: Error {
        case cannotRender, invalidBaseline, sizeChanged, emptyView, mismatch(String)
    }

    public static func render<Content: View>(_ view: Content, dark: Bool) throws -> Data {
        _ = NSApplication.shared
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let content = view.environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.locale, Locale(identifier: "en_US"))
            .background(Color(nsColor: .windowBackgroundColor))
        let host = NSHostingView(rootView: content)
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        host.appearance = appearance
        let size = host.fittingSize
        window.setContentSize(size)
        window.contentView = host
        defer { window.close() }
        // A grouped SwiftUI Form mounts AppKit controls during layout. Give them a run loop turn.
        for _ in 0..<3 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.035))
        }
        let bounds = host.bounds
        guard bounds.width > 0, bounds.height > 0,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2),
                  pixelsHigh: Int(bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                  isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            throw Failure.cannotRender
        }
        bitmap.size = bounds.size
        host.cacheDisplay(in: bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw Failure.cannotRender }
        return png
    }

    /// Compare coarse luminance maps at a fixed scale. Tolerate minor font rasterization changes.
    static func map(_ data: Data) throws -> [UInt8] {
        guard let image = NSBitmapImageRep(data: data)?.cgImage else { throw Failure.invalidBaseline }
        let width = 64, height = 72
        var samples = [UInt8](repeating: 0, count: width * height)
        try samples.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { throw Failure.cannotRender }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        guard Int(samples.max() ?? 0) - Int(samples.min() ?? 0) > 32 else { throw Failure.emptyView }
        return samples
    }

    public static func compare(_ actual: Data, to baseline: Data) throws {
        guard let current = NSBitmapImageRep(data: actual), let expected = NSBitmapImageRep(data: baseline),
              current.pixelsWide == expected.pixelsWide, current.pixelsHigh == expected.pixelsHigh else {
            throw Failure.sizeChanged
        }
        let deltas = zip(try map(actual), try map(baseline)).map { abs(Int($0) - Int($1)) }
        let mean = Double(deltas.reduce(0, +)) / Double(deltas.count)
        let changed = deltas.filter { $0 > 24 }.count
        guard mean < 3.0, changed < 140 else {
            throw Failure.mismatch("Mean difference \(mean), \(changed) cells changed")
        }
    }

    /// Preserve the original macOS 15 references. Other systems have their own fixtures.
    public static func referenceDirectory(_ directory: URL, major: Int) -> URL {
        major == 15 ? directory : directory.appendingPathComponent("macos-\(major)", isDirectory: true)
    }

    public static func verify<Content: View>(_ view: Content, name: String, directory: URL,
                                             record: Bool = false) throws {
        let os = ProcessInfo.processInfo
        let major = os.operatingSystemVersion.majorVersion
        let directory = referenceDirectory(directory, major: major)
        let output = os.environment["ZEN_SNAPSHOT_OUTPUT"].flatMap { path in
            path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true)
        }
        let hasReferences = major == 15 || FileManager.default.fileExists(atPath: directory.path)
        for dark in [false, true] {
            let file = directory.appendingPathComponent(name + (dark ? "-dark.png" : "-light.png"))
            let image = try render(view, dark: dark)
            _ = try map(image)
            if let output {
                try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
                try image.write(to: output.appendingPathComponent(file.lastPathComponent), options: .atomic)
            }
            if record {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try image.write(to: file, options: .atomic)
            } else if !hasReferences && output != nil {
                print("No macOS \(major) references yet. Render only: \(file.lastPathComponent)")
            } else {
                do { try compare(image, to: Data(contentsOf: file)) }
                catch {
                    let output = FileManager.default.temporaryDirectory.appendingPathComponent("Zen-" + file.lastPathComponent)
                    try image.write(to: output, options: .atomic)
                    throw Failure.mismatch("\(file.lastPathComponent) failed with \(error). Actual at \(output.path)")
                }
            }
        }
    }
}
