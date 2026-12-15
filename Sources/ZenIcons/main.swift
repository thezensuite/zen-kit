import AppKit

// Vector masters use bottom-left coordinates in a 1024 pt square.
// All shapes are clipped to a transparency layer so cutouts preserve the plate.
struct Shape: Decodable {
    enum Ink: String, Decodable { case primary, secondary, cutout }
    let ink: Ink
    let rect: [CGFloat]
    let radius: CGFloat
}

struct Recipe: Decodable {
    let shapes: [Shape]
    func validate() throws {
        guard (2...32).contains(shapes.count), shapes.contains(where: { $0.ink == .primary }),
              shapes.contains(where: { $0.ink == .secondary }) else { throw Issue.invalidMaster }
        for shape in shapes {
            let r = shape.rect
            guard r.count == 4, r[0] >= 200, r[1] >= 200, r[2] >= 24, r[3] >= 24,
                  r[0] + r[2] <= 824, r[1] + r[3] <= 824,
                  shape.radius >= 0, shape.radius * 2 <= min(r[2], r[3]) else { throw Issue.invalidMaster }
        }
    }
}

enum Issue: Error { case invalidMaster, cannotRender, staleExport(String), usage }

func plate() {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: 512, y: 926))
    for (end, first, second) in [
        (NSPoint(x: 926, y: 512), NSPoint(x: 906, y: 926), NSPoint(x: 926, y: 906)),
        (NSPoint(x: 512, y: 98), NSPoint(x: 926, y: 118), NSPoint(x: 906, y: 98)),
        (NSPoint(x: 98, y: 512), NSPoint(x: 118, y: 98), NSPoint(x: 98, y: 118)),
        (NSPoint(x: 512, y: 926), NSPoint(x: 98, y: 906), NSPoint(x: 118, y: 926))
    ] { path.curve(to: end, controlPoint1: first, controlPoint2: second) }
    path.close()
    NSColor(srgbRed: 24/255, green: 25/255, blue: 27/255, alpha: 1).setFill()
    path.fill()
}

func render(_ recipe: Recipe, size: Int, template: Bool) throws -> NSBitmapImageRep {
    guard let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let graphics = NSGraphicsContext(bitmapImageRep: image) else { throw Issue.cannotRender }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = graphics
    let context = graphics.cgContext
    let scale = CGFloat(size) / (template ? 590 : 1024)
    context.scaleBy(x: scale, y: scale)
    if template { context.translateBy(x: -217, y: -217) } else { plate() }
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    for shape in recipe.shapes {
        let r = shape.rect
        context.saveGState()
        switch shape.ink {
        case .primary: (template ? NSColor.black : .white).setFill()
        case .secondary:
            let muted = NSColor(srgbRed: 152/255, green: 154/255, blue: 158/255, alpha: 1)
            (template ? NSColor.black.withAlphaComponent(0.62) : muted).setFill()
        case .cutout: context.setBlendMode(.clear)
        }
        let rect = NSRect(x: r[0], y: r[1], width: r[2], height: r[3])
        NSBezierPath(roundedRect: rect, xRadius: shape.radius, yRadius: shape.radius).fill()
        context.restoreGState()
    }
    context.endTransparencyLayer()
    return image
}

// Compare decoded samples so PNG metadata and compression changes do not affect CI.
func matches(_ rendered: NSBitmapImageRep, _ file: URL) -> Bool {
    guard let encoded = rendered.representation(using: .png, properties: [:]),
          let image = NSBitmapImageRep(data: encoded),
          let data = try? Data(contentsOf: file), let previous = NSBitmapImageRep(data: data), previous.pixelsWide == image.pixelsWide,
          previous.pixelsHigh == image.pixelsHigh, previous.hasAlpha, previous.samplesPerPixel == 4,
          previous.bitsPerSample == 8 else { return false }
    var expected = [Int](repeating: 0, count: 4)
    var actual = expected
    var changed = 0
    for y in 0..<image.pixelsHigh {
        for x in 0..<image.pixelsWide {
            image.getPixel(&expected, atX: x, y: y)
            previous.getPixel(&actual, atX: x, y: y)
            if zip(actual, expected).contains(where: { abs($0 - $1) > 5 }) { changed += 1 }
        }
    }
    return changed <= image.pixelsWide * image.pixelsHigh / 1000
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    guard args.count == 1 || (args.count == 2 && args[1] == "--check") else { throw Issue.usage }
    let directory = URL(fileURLWithPath: args[0], isDirectory: true)
    let recipe = try JSONDecoder().decode(Recipe.self, from: Data(contentsOf: directory.appendingPathComponent("Icon.json")))
    try recipe.validate()
    for (name, size) in [("AppIcon.png", 1024), ("MenuBarTemplate.png", 18), ("MenuBarTemplate@2x.png", 36)] {
        let url = directory.appendingPathComponent(name)
        let image = try render(recipe, size: size, template: size < 1024)
        if args.count == 2 {
            guard matches(image, url) else { throw Issue.staleExport(name) }
        } else {
            guard let data = image.representation(using: .png, properties: [:]) else { throw Issue.cannotRender }
            try data.write(to: url, options: .atomic)
        }
    }
} catch {
    fputs("zen-icons <resource-directory> [--check]\n\(error)\n", stderr)
    exit(1)
}
