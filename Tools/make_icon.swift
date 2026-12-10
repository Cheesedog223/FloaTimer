// Draws the FloaTimer app icon at 1024×1024 and writes it as a PNG.
// Usage: swift Tools/make_icon.swift <output.png>
// Tools/make_icon.sh turns it into FloaTimer/Resources/AppIcon.icns.
import AppKit

let size: CGFloat = 1024
let output = CommandLine.arguments.dropFirst().first ?? "icon_1024.png"

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
else { fatalError("no context") }

// macOS icon grid: an 824pt rounded square centred on the 1024 canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Tile with its drop shadow.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.35))
ctx.addPath(tilePath)
ctx.setFillColor(color(0x1B1F4B))
ctx.fillPath()
ctx.restoreGState()

// Deep indigo gradient, lighter at the top.
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
let bg = CGGradient(colorsSpace: nil, colors: [color(0x4A4FB8), color(0x262A6E), color(0x12153A)] as CFArray,
                    locations: [0, 0.5, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

// Soft shadow on the "floor" so the stopwatch reads as hovering.
ctx.saveGState()
ctx.translateBy(x: 512, y: 185)
ctx.scaleBy(x: 1, y: 0.16)
let floor = CGGradient(colorsSpace: nil, colors: [color(0x000000, 0.45), color(0x000000, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(floor, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 250, options: [])
ctx.restoreGState()
ctx.restoreGState()

let center = CGPoint(x: 512, y: 490)
let radius: CGFloat = 245
let ring: CGFloat = 52

// Everything belonging to the stopwatch casts one shadow downward.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -26), blur: 40, color: color(0x000000, 0.45))
ctx.beginTransparencyLayer(auxiliaryInfo: nil)

// Crown stem and button on top, side button at 45°.
ctx.setFillColor(color(0xFFFFFF))
ctx.addPath(CGPath(roundedRect: CGRect(x: 512 - 26, y: center.y + radius - 10, width: 52, height: 70),
                   cornerWidth: 10, cornerHeight: 10, transform: nil))
ctx.fillPath()
ctx.addPath(CGPath(roundedRect: CGRect(x: 512 - 70, y: center.y + radius + 48, width: 140, height: 50),
                   cornerWidth: 25, cornerHeight: 25, transform: nil))
ctx.fillPath()
ctx.saveGState()
ctx.translateBy(x: center.x, y: center.y)
ctx.rotate(by: -.pi / 4)
ctx.addPath(CGPath(roundedRect: CGRect(x: -32, y: radius - 10, width: 64, height: 74),
                   cornerWidth: 16, cornerHeight: 16, transform: nil))
ctx.fillPath()
ctx.restoreGState()

// Dial face.
ctx.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
ctx.setFillColor(color(0x0E1030, 0.92))
ctx.fillPath()

// Ring: white track, then the orange elapsed arc from 12 o'clock clockwise.
let arcRadius = radius - ring / 2
ctx.setLineWidth(ring)
ctx.setStrokeColor(color(0xFFFFFF))
ctx.addArc(center: center, radius: arcRadius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
ctx.strokePath()
ctx.setLineCap(.round)
ctx.setStrokeColor(color(0xFF9F0A))
ctx.addArc(center: center, radius: arcRadius, startAngle: .pi / 2, endAngle: .pi / 2 - .pi * 1.4, clockwise: true)
ctx.strokePath()

// Hand pointing to where the arc ends, and the centre cap.
let handAngle = CGFloat.pi / 2 - .pi * 1.4
let handLength = radius - ring - 34
ctx.setLineWidth(26)
ctx.setStrokeColor(color(0xFFFFFF))
ctx.move(to: center)
ctx.addLine(to: CGPoint(x: center.x + cos(handAngle) * handLength, y: center.y + sin(handAngle) * handLength))
ctx.strokePath()
ctx.addEllipse(in: CGRect(x: center.x - 34, y: center.y - 34, width: 68, height: 68))
ctx.setFillColor(color(0xFF9F0A))
ctx.fillPath()

ctx.endTransparencyLayer()
ctx.restoreGState()

guard let image = ctx.makeImage(),
      let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
else { fatalError("encode failed") }
try data.write(to: URL(fileURLWithPath: output))
print("Wrote \(output)")
