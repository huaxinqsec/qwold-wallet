import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3,
      let logo = NSImage(contentsOfFile: arguments[1]) else {
    fatalError("usage: generate_launch_logo logo output")
}

let canvasSize: CGFloat = 960
let image = NSImage(size: NSSize(width: canvasSize, height: canvasSize))
image.lockFocus()
NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: canvasSize, height: canvasSize).fill()
let logoWidth = canvasSize * 0.72
let logoHeight = logoWidth * logo.size.height / logo.size.width
logo.draw(
    in: NSRect(
        x: (canvasSize - logoWidth) / 2,
        y: (canvasSize - logoHeight) / 2,
        width: logoWidth,
        height: logoHeight
    ),
    from: .zero,
    operation: .sourceOver,
    fraction: 1
)
image.unlockFocus()

guard let data = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: data),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("failed to encode launch logo")
}
try png.write(to: URL(fileURLWithPath: arguments[2]))
