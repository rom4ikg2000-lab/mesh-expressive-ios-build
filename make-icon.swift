import AppKit
import Foundation

let folder = URL(fileURLWithPath: "MeshExpressive/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()
NSColor(calibratedRed: 0.19, green: 0.16, blue: 0.48, alpha: 1).setFill()
NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
NSColor.white.setFill()
let book = NSBezierPath(roundedRect: NSRect(x: 252, y: 205, width: 520, height: 620), xRadius: 70, yRadius: 70)
book.fill()
NSColor(calibratedRed: 0.19, green: 0.16, blue: 0.48, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 318, y: 317, width: 360, height: 32), xRadius: 16, yRadius: 16).fill()
NSBezierPath(roundedRect: NSRect(x: 318, y: 417, width: 300, height: 32), xRadius: 16, yRadius: 16).fill()
NSBezierPath(roundedRect: NSRect(x: 318, y: 517, width: 360, height: 32), xRadius: 16, yRadius: 16).fill()
NSBezierPath(roundedRect: NSRect(x: 318, y: 617, width: 245, height: 32), xRadius: 16, yRadius: 16).fill()
image.unlockFocus()
guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Cannot render app icon") }
try png.write(to: folder.appendingPathComponent("icon.png"))
let contents = """
{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
"""
try contents.write(to: folder.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
try "{\"info\":{\"author\":\"xcode\",\"version\":1}}".write(to: folder.deletingLastPathComponent().appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)

