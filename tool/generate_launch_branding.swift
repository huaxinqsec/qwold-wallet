import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 5,
      let width = Int(arguments[2]),
      let height = Int(arguments[3]),
      let logo = NSImage(contentsOfFile: arguments[1]) else {
    fatalError("usage: generate_launch_branding logo width height output")
}

let image = NSImage(size: NSSize(width: width, height: height))
image.lockFocus()
NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()

let canvas = CGFloat(width)
let center = NSPoint(x: canvas / 2, y: CGFloat(height) * 0.57)

for (diameter, alpha, lineWidth) in [(0.76, 0.11, 1.0), (0.61, 0.17, 1.0), (0.47, 0.24, 1.5)] {
    let ring = NSBezierPath(ovalIn: NSRect(
        x: center.x - canvas * diameter / 2,
        y: center.y - canvas * diameter / 2,
        width: canvas * diameter,
        height: canvas * diameter
    ))
    ring.lineWidth = lineWidth
    NSColor.white.withAlphaComponent(alpha).setStroke()
    ring.stroke()
}

for index in 0..<24 {
    let angle = CGFloat(index) * .pi * 2 / 24
    let inner = canvas * 0.405
    let outer = inner + (index % 6 == 0 ? canvas * 0.018 : canvas * 0.009)
    let tick = NSBezierPath()
    tick.move(to: NSPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
    tick.line(to: NSPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
    tick.lineWidth = index % 6 == 0 ? 1.5 : 1
    NSColor.white.withAlphaComponent(index % 6 == 0 ? 0.28 : 0.12).setStroke()
    tick.stroke()
}

let logoWidth = canvas * 0.49
let logoHeight = logoWidth * logo.size.height / logo.size.width
let logoRect = NSRect(x: (canvas - logoWidth) / 2, y: center.y - logoHeight / 2, width: logoWidth, height: logoHeight)
logo.draw(
    in: logoRect,
    from: .zero,
    operation: .sourceOver,
    fraction: 1
)
NSColor(red: 0.82, green: 0.84, blue: 0.86, alpha: 1).setFill()
logoRect.fill(using: .sourceIn)

let centered = NSMutableParagraphStyle()
centered.alignment = .center
let title = NSAttributedString(
    string: "Qwold",
    attributes: [
        .font: NSFont.systemFont(ofSize: canvas * 0.075, weight: .semibold),
        .foregroundColor: NSColor(white: 0.96, alpha: 1),
        .kern: canvas * 0.002,
        .paragraphStyle: centered,
    ]
)
title.draw(in: NSRect(x: 0, y: CGFloat(height) * 0.285, width: canvas, height: CGFloat(height) * 0.12))

let subtitle = NSAttributedString(
    string: "Your assets. Truly yours.",
    attributes: [
        .font: NSFont.systemFont(ofSize: canvas * 0.027, weight: .medium),
        .foregroundColor: NSColor(white: 0.64, alpha: 1),
        .kern: canvas * 0.006,
        .paragraphStyle: centered,
    ]
)
subtitle.draw(in: NSRect(x: 0, y: CGFloat(height) * 0.225, width: canvas, height: CGFloat(height) * 0.07))
image.unlockFocus()

guard let data = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: data),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("failed to encode launch branding")
}
try png.write(to: URL(fileURLWithPath: arguments[4]))
