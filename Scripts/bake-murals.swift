// Run from the project root with swift Scripts/bake-murals.swift.
// Only the four editable SVG originals feed the GPU atlas.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
let names = ["Shanghai", "Expedition", "Normandy", "Trials"]
let w=1280, h=528
guard let context=CGContext(data:nil,width:w,height:h*names.count,bitsPerComponent:8,bytesPerRow:w*4,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
else { fatalError("Cannot allocate mural atlas") }
let graphics=NSGraphicsContext(cgContext:context,flipped:false)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current=graphics
context.setShouldAntialias(true)
context.interpolationQuality = .high
for (i,name) in names.enumerated() {
    let url=root.appendingPathComponent("Art/History/\(name).svg")
    let source=try Data(contentsOf:url)
    guard let svg=String(data:source,encoding:.utf8),svg.contains("<path "),
          !svg.contains("<image"),!svg.contains("base64"),!svg.contains("<text"),
          let artwork=NSImage(data:source),artwork.size==NSSize(width:w,height:h) else {
        fatalError("Expected a path-only 1280 × 528 SVG for \(name)")
    }
    let frame=CGRect(x:0,y:h*(names.count-1-i),width:w,height:h)
    context.saveGState()
    context.clip(to:frame)
    artwork.draw(in:frame,from:NSRect(origin:.zero,size:artwork.size),operation:.sourceOver,fraction:1)
    context.restoreGState()
}
NSGraphicsContext.restoreGraphicsState()
let output=root.appendingPathComponent("Sources/Felicity/Resources/HistoryMurals.png")
guard let rgb=context.makeImage(),
      let gray=CGContext(data:nil,width:w,height:h*4,bitsPerComponent:8,bytesPerRow:w,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else {fatalError("Cannot allocate greyscale output")}
gray.draw(rgb,in:CGRect(x:0,y:0,width:w,height:4*h))
guard let atlas=gray.makeImage(),
      let encoder=CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString,1,nil)
else { fatalError("Cannot create PNG") }
CGImageDestinationAddImage(encoder,atlas,nil)
guard CGImageDestinationFinalize(encoder) else {fatalError("Cannot save PNG")}
