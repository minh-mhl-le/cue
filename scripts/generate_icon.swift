import AppKit
import CoreGraphics
import Foundation

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate_icon.swift <out-png-path>\n", stderr)
    exit(1)
}
let outURL = URL(fileURLWithPath: args[1])
let size = 1024

let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { fatalError("Could not create CGContext") }

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r/255, green: g/255, blue: b/255, alpha: a)
}

let ink = color(23, 23, 23)
let blue = color(65, 131, 196)
let paleBlue = color(200, 222, 241)

// Apple HIG macOS icon canvas: transparent background with inset rounded squircle (824x824 centered).
ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

let inset: CGFloat = 100
let rect = CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2)
let s = rect.width
let radius = s * 0.225
let squircle = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: color(0, 0, 0, 0.22))
ctx.addPath(squircle)
ctx.setFillColor(ink)
ctx.fillPath()
ctx.restoreGState()

func drawRoundedSquare(_ r: CGRect, radius: CGFloat, fill: CGColor) {
    let path = CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(path)
    ctx.setFillColor(fill)
    ctx.fillPath()
}

// 4 progressive round dots near top
let dot = s * 0.042
let dgap = s * 0.028
let dtot = dot * 4 + dgap * 3
let dx0 = rect.midX - dtot / 2
let dy = rect.maxY - s * 0.195
let dotColors = [color(255, 255, 255, 0.22), color(255, 255, 255, 0.38), paleBlue, blue]
for i in 0..<4 {
    drawRoundedSquare(
        CGRect(x: dx0 + CGFloat(i) * (dot + dgap), y: dy, width: dot, height: dot),
        radius: dot * 0.24,
        fill: dotColors[i]
    )
}

// Centered crisp monospaced "cue" + signature blue underline caret
let font = NSFont.monospacedSystemFont(ofSize: s * 0.30, weight: .semibold)
let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
let str = NSAttributedString(string: "cue", attributes: attrs)
let line = CTLineCreateWithAttributedString(str)
let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
let drawX = rect.midX - s * 0.072 - bounds.width / 2
let drawY = rect.midY - s * 0.115
ctx.saveGState()
ctx.textMatrix = .identity
ctx.textPosition = CGPoint(x: drawX, y: drawY)
CTLineDraw(line, ctx)
ctx.restoreGState()

let barW = s * 0.138
let barH = s * 0.048
drawRoundedSquare(
    CGRect(x: rect.midX + s * 0.208, y: rect.midY - s * 0.138, width: barW, height: barH),
    radius: barH / 2,
    fill: blue
)

guard let cgImage = ctx.makeImage() else { fatalError("makeImage failed") }
let rep = NSBitmapImageRep(cgImage: cgImage)
guard let pngData = rep.representation(using: .png, properties: [:]) else { fatalError("png failed") }
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try pngData.write(to: outURL)
print("Generated icon PNG at \(outURL.path)")
