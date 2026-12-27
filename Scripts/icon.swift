import AppKit

let folder=URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
let community=CommandLine.arguments.last=="community"
let source=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appending(path:"Sources/Felicity/Resources/FeliCity.svg")
guard let mark=NSImage(contentsOf:source),mark.isValid else{fatalError("Missing artwork at \(source.path)")}

func color(_ hex:Int)->NSColor {
    NSColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
}

func drawCommunityIcon() {
    let mask=NSBezierPath(roundedRect:NSRect(x:72,y:72,width:880,height:880),xRadius:198,yRadius:198)
    mask.addClip()
    NSGradient(colors:[color(0x324553),color(0x57738b)])!.draw(in:mask,angle:90)
    for (x,h) in [(225,344),(419,536),(613,418)] {
      let rect=NSRect(x:x,y:240,width:163,height:h)
      color(0xeef4fb).setFill()
      NSBezierPath(roundedRect:rect,xRadius:24,yRadius:24).fill()
      for y in stride(from:312,to:240+h-32,by:80){
        color(0x405261).setFill()
        NSBezierPath(rect:NSRect(x:x+33,y:y,width:97,height:39)).fill()
      }
    }
    NSColor.white.withAlphaComponent(0.42).setStroke();mask.lineWidth=6;mask.stroke()
}

for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let w=size*scale
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w,pixelsHigh:w,bitsPerSample:8,samplesPerPixel:4,
                                    hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context=NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.current=context
        let cg=context.cgContext,unit=CGFloat(w)/1024
        cg.scaleBy(x:unit,y:unit)
        // Shadow the assembled silhouette once, never the individual faces.
        cg.setShadow(offset:CGSize(width:0,height:-12*unit),blur:24*unit,color:CGColor(gray:0,alpha:0.26))
        cg.beginTransparencyLayer(auxiliaryInfo:nil)
        if community {
            drawCommunityIcon()
        } else {
            let pad:CGFloat=w<=32 ? 64:100
            let tile=NSRect(x:pad,y:pad,width:1024-2*pad,height:1024-2*pad)
            mark.draw(in:tile,from:.zero,operation:.sourceOver,fraction:1)
        }
        cg.endTransparencyLayer()
        NSGraphicsContext.current=nil
        let name="icon_\(size)x\(size)"+(scale==1 ? "":"@2x")+".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name))
    }
}
