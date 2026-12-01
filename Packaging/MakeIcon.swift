import AppKit

/// 在独立位图上按目标像素绘制，确保 Finder 小图标也保留书脊的留白。
func iconPNG(pixels: Int) throws -> Data {
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else {
        throw CocoaError(.fileWriteUnknown)
    }

    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)
    context.setShouldAntialias(true)
    let tile = CGRect(x: 64, y: 64, width: 896, height: 896)
    let shape = CGPath(roundedRect: tile, cornerWidth: 191, cornerHeight: 191, transform: nil)
    let green = CGColor(srgbRed: 24 / 255, green: 119 / 255, blue: 104 / 255, alpha: 1)
    let darkGreen = CGColor(srgbRed: 17 / 255, green: 91 / 255, blue: 81 / 255, alpha: 1)
    let lightGreen = CGColor(srgbRed: 45 / 255, green: 145 / 255, blue: 128 / 255, alpha: 1)
    context.setFillColor(green)
    context.addPath(shape)
    context.fillPath()
    context.saveGState()
    context.addPath(shape)
    context.clip()
    if let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [darkGreen, green, lightGreen] as CFArray, locations: [0, 0.56, 1]
    ) {
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 720, y: 64), end: CGPoint(x: 302, y: 960),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
    context.restoreGState()

    // 左右书页分别绘制，沿中轴留出书脊，在 16 像素版本中仍能辨认。
    let left = CGMutablePath()
    left.move(to: CGPoint(x: 250, y: 652))
    left.addQuadCurve(to: CGPoint(x: 490, y: 589), control: CGPoint(x: 368, y: 698))
    left.addLine(to: CGPoint(x: 490, y: 356))
    left.addQuadCurve(to: CGPoint(x: 250, y: 419), control: CGPoint(x: 383, y: 443))
    left.closeSubpath()
    context.setFillColor(CGColor(srgbRed: 0.98, green: 0.96, blue: 0.86, alpha: 1))
    context.addPath(left)
    context.fillPath()

    let right = CGMutablePath()
    right.move(to: CGPoint(x: 534, y: 589))
    right.addQuadCurve(to: CGPoint(x: 774, y: 652), control: CGPoint(x: 651, y: 698))
    right.addLine(to: CGPoint(x: 774, y: 419))
    right.addQuadCurve(to: CGPoint(x: 534, y: 356), control: CGPoint(x: 654, y: 443))
    right.closeSubpath()
    context.setFillColor(CGColor(srgbRed: 1, green: 0.99, blue: 0.92, alpha: 1))
    context.addPath(right)
    context.fillPath()

    guard let image = context.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return png
}

/// 向指定的 iconset 目录写入 macOS 使用的全部尺寸和 Retina 变体。
func makeIconset(at directory: URL) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        for density in 1...2 {
            var name = "icon_\(points)x\(points)"
            if density == 2 {
                name += "@2x"
            }
            let png = try iconPNG(pixels: points * density)
            try png.write(to: directory.appendingPathComponent(name + ".png"), options: .atomic)
        }
    }
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("用法：swift MakeIcon.swift 输出目录.iconset\n".utf8))
    exit(2)
}
try makeIconset(at: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
