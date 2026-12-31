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
    func plate(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat,
               _ top: CGColor, _ bottom: CGColor, shadow: CGFloat = 0) {
        let rect = CGRect(x: x, y: y, width: w, height: h)
        let path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        g.saveGState()
        if shadow > 0 {
            g.setShadow(offset: CGSize(width: 0, height: -14*s), blur: shadow*s, color: color(0x051338, 0.32))
            g.addPath(path); g.setFillColor(bottom); g.fillPath()
            g.setShadow(offset: .zero, blur: 0, color: nil)
        }
        g.addPath(path); g.clip()
        let gradient = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: nil)!
        g.drawLinearGradient(gradient, start: CGPoint(x: x, y: rect.maxY), end: CGPoint(x: rect.midX, y: y),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.restoreGState()
    }
    plate(100, 100, 824, 824, 190, color(0x559AFF), color(0x233CBD), shadow: 24)
    plate(300, 410, 484, 334, 71, color(0xC1FFFA), color(0x4EC5FC), shadow: 35)
    plate(222, 307, 506, 356, 76, color(0xFFFFFF), color(0xD1E7FF), shadow: 37)
    plate(253, 337, 444, 246, 48, color(0x55C7FF), color(0x3961ED))
    for x in [288, 335, 382] {
        plate(CGFloat(x), 608, 29, 29, 14.5, color(0x4F6BCA), color(0x3F54B4))
    }
    plate(435, 210, 154, 35, 18, color(0xFFFFFF), color(0xCDF4FF))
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
