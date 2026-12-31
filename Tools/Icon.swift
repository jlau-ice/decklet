import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Compact ICNS with standard and Retina representations, generated without Xcode.
func render(_ pixels: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let g = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                      bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(pixels) / 1024
    g.scaleBy(x: s, y: s)
    func color(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: a)
    }
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
        CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
               cornerWidth: r, cornerHeight: r, transform: nil)
    }
    func gradient(_ path: CGPath, _ colors: [CGColor], _ start: CGPoint, _ end: CGPoint) {
        g.saveGState()
        g.addPath(path); g.clip()
        let ramp = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
        g.drawLinearGradient(ramp, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.restoreGState()
    }
    func light(_ clip: CGPath, _ point: CGPoint, _ radius: CGFloat, _ hex: Int, _ intensity: CGFloat) {
        g.saveGState()
        g.addPath(clip); g.clip()
        let ramp = CGGradient(colorsSpace: space, colors: [color(hex, intensity), color(hex, 0)] as CFArray, locations: nil)!
        g.drawRadialGradient(ramp, startCenter: point, startRadius: 0, endCenter: point, endRadius: radius, options: [])
        g.restoreGState()
    }
    func shadow(_ path: CGPath, _ dy: CGFloat, _ blur: CGFloat, _ alpha: CGFloat) {
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: -dy*s), blur: blur*s, color: color(0x091139, alpha))
        g.addPath(path); g.setFillColor(color(0x102366)); g.fillPath()
        g.restoreGState()
    }
    func rim(_ path: CGPath, _ thickness: CGFloat, _ intensity: CGFloat) {
        let line = path.copy(strokingWithWidth: thickness, lineCap: .round, lineJoin: .round, miterLimit: 1)
        let b = line.boundingBoxOfPath
        gradient(line, [color(0xFFFFFF, intensity), color(0xDDFBFF, intensity * 0.3), color(0xFFFFFF, intensity * 0.9)],
                 CGPoint(x: b.minX, y: b.maxY), CGPoint(x: b.maxX, y: b.minY))
    }

    let tile = box(104, 104, 816, 816, 186)
    shadow(tile, 14, 26, 0.36)
    gradient(tile, [color(0x4745E3), color(0x1657DB), color(0x071445)], CGPoint(x: 300, y: 900), CGPoint(x: 655, y: 103))
    light(tile, CGPoint(x: 895, y: 890), 730, 0x00F2F8, 0.98)
    light(tile, CGPoint(x: 72, y: 486), 450, 0x774AFF, 0.98)
    light(tile, CGPoint(x: 260, y: 94), 400, 0x3379FF, 0.65)
    rim(tile, 5, 0.36)

    // A frosted rear pane and a bright, glass-edged foreground window.
    let back = box(324, 423, 477, 349, 77)
    shadow(back, 15, 35, 0.26)
    gradient(back, [color(0xD4FFFA), color(0x45EFE8), color(0x0088CE)], CGPoint(x: 340, y: 800), CGPoint(x: 753, y: 381))
    light(back, CGPoint(x: 407, y: 582), 342, 0x0075D4, 0.77)
    rim(back, pixels < 64 ? 14 : 7, 0.95)

    let front = box(211, 280, 486, 381, 78)
    shadow(front, 23, 42, 0.42)
    gradient(front, [color(0xFFFFFF), color(0xA8EDFF), color(0x3B9DFF), color(0x5660FF)],
             CGPoint(x: 348, y: 686), CGPoint(x: 476, y: 288))
    light(front, CGPoint(x: 216, y: 270), 410, 0x3CE6FF, 0.82)
    light(front, CGPoint(x: 655, y: 470), 290, 0x6051FF, 0.48)
    rim(front, pixels < 64 ? 19 : 10, 0.96)
    if pixels >= 48 {
        for x in [278, 325, 372] {
            g.setFillColor(color(0x1147AA, 0.72))
            g.fillEllipse(in: CGRect(x: x, y: 578, width: 27, height: 27))
        }
    }

    // Round the pointer's tip and shoulder slightly to stay legible at Dock sizes.
    let pointer = CGMutablePath()
    pointer.move(to: CGPoint(x: 523, y: 493))
    pointer.addQuadCurve(to: CGPoint(x: 544, y: 509), control: CGPoint(x: 518, y: 518))
    pointer.addLine(to: CGPoint(x: 781, y: 391))
    pointer.addQuadCurve(to: CGPoint(x: 777, y: 365), control: CGPoint(x: 807, y: 376))
    pointer.addLine(to: CGPoint(x: 690, y: 349))
    pointer.addLine(to: CGPoint(x: 772, y: 253))
    pointer.addQuadCurve(to: CGPoint(x: 771, y: 232), control: CGPoint(x: 782, y: 241))
    pointer.addLine(to: CGPoint(x: 736, y: 202))
    pointer.addQuadCurve(to: CGPoint(x: 716, y: 205), control: CGPoint(x: 725, y: 193))
    pointer.addLine(to: CGPoint(x: 633, y: 302))
    pointer.addLine(to: CGPoint(x: 601, y: 225))
    pointer.addQuadCurve(to: CGPoint(x: 574, y: 227), control: CGPoint(x: 584, y: 199))
    pointer.closeSubpath()
    shadow(pointer, 15, 26, 0.51)
    gradient(pointer, [color(0xFFFFFF), color(0xE3EFFF)], CGPoint(x: 669, y: 371), CGPoint(x: 755, y: 198))
    rim(pointer, 5, 1)
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, g.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dest))
    return data as Data
}
func chunk(_ name: String, _ data: Data) -> Data {
    var length = UInt32(data.count + 8).bigEndian
    return Data(name.utf8) + Data(bytes: &length, count: 4) + data
}
var content = Data()
for (tag, size) in [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256),
                    ("ic09", 512), ("ic10", 1024), ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512)] {
    content += chunk(tag, render(size))
}
try chunk("icns", content).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
