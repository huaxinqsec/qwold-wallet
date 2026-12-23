import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 4,
      let width = Int(arguments[1]),
      let height = Int(arguments[2]) else {
    fatalError("usage: generate_launch_background width height output")
}

let image = NSImage(size: NSSize(width: width, height: height))
image.lockFocus()
NSColor(red: 11 / 255, green: 11 / 255, blue: 11 / 255, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()
image.unlockFocus()

guard let data = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: data),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("failed to encode launch background")
}
try png.write(to: URL(fileURLWithPath: arguments[3]))
