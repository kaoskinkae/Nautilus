import AppKit

// Reuse the transparent DLNA artwork at Dock scale.
let canvas = NSRect(x: 0, y: 0, width: 1024, height: 1024)
let image = NSImage(size: canvas.size)
let shell = NSImage(contentsOfFile: "Shell.png")!
image.lockFocus()
let tile = canvas.insetBy(dx: 62, dy: 62)
NSBezierPath(roundedRect: tile, xRadius: 204, yRadius: 204).addClip()
NSGradient(colors: [
  NSColor(srgbRed: 0.03, green: 0.30, blue: 0.48, alpha: 1),
  NSColor(srgbRed: 0.015, green: 0.07, blue: 0.20, alpha: 1),
  NSColor(srgbRed: 0.15, green: 0.10, blue: 0.48, alpha: 1),
])!.draw(in: tile, angle: -62)
shell.draw(in: tile.insetBy(dx: 16, dy: 16).offsetBy(dx: 0, dy: 14))
image.unlockFocus()
let png = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(
  using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: ".build/mac-icon.png"))
