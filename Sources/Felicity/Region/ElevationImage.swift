import CoreGraphics
import CryptoKit
import ImageIO
import Foundation
import UniformTypeIdentifiers
import FelicityContracts

/// Read top row first. Keep linear 16-bit grayscale integers intact, including
/// TIFF rows with padding and network-byte-order PNGs.
extension MapProject {
    static func fromElevation(_ url:URL)throws->Self {
        // Inspect the same bounded bytes that will be decoded, even if the
        // source is being synchronised or replaced by another editor.
        let snapshot=try FileSnapshot.read(url,limit:64<<20)
        let options=[kCGImageSourceShouldCache:false] as CFDictionary
        guard let source=CGImageSourceCreateWithData(snapshot as CFData,options),
              let type=CGImageSourceGetType(source) as String?,
              type==UTType.png.identifier || type==UTType.tiff.identifier,
              CGImageSourceGetCount(source)==1,CGImageSourceGetStatus(source) == .statusComplete,
              let attrs=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let side=attrs[kCGImagePropertyPixelWidth] as? Int,side==attrs[kCGImagePropertyPixelHeight] as? Int,
              (16...4097).contains(side),let image=CGImageSourceCreateImageAtIndex(source,0,options),
              image.width==side,image.height==side,
              image.colorSpace?.model == .monochrome,image.bitsPerComponent==image.bitsPerPixel,
              [8,16].contains(image.bitsPerPixel),let data=image.dataProvider?.data,
              CGImageSourceGetStatusAtIndex(source,0) == .statusComplete,
              image.bytesPerRow>=side*(image.bitsPerPixel/8),image.bytesPerRow<=CFDataGetLength(data)/side,
              let bytes=CFDataGetBytePtr(data)
        else{throw Violation("heightImageRule")}
        var samples=[UInt16]();samples.reserveCapacity(side*side)
        let little=image.bitmapInfo.contains(.byteOrder16Little)
        for j in 0..<side{
            if j.isMultiple(of:64) {try Task.checkCancellation()}
            let row=bytes.advanced(by:j*image.bytesPerRow)
            for i in 0..<side{
                if image.bitsPerPixel==8 {samples.append(UInt16(row[i])*257)}
                else {
                    let a=UInt16(row[2*i]),b=UInt16(row[2*i+1])
                    samples.append(little ? a | (b<<8):(a<<8) | b)
                }
            }
        }
        let name=AssetTitle.fitting(url.deletingPathExtension().lastPathComponent,characters:72,bytes:320)
        // Re-importing an unchanged heightfield should resolve to the same
        // workshop entry instead of consuming a new package slot each time.
        let digest=SHA256.hash(data:snapshot).map{String(format:"%02x",$0)}.joined()
        let labels=name.isEmpty ? ["en":"Heightmap","zh-Hans":"高程图"]:["en":name,"zh-Hans":name]
        let spec=MapManifest("local."+digest,names:labels,
                            form:.heightfield,heights:side)
        try spec.validate()
        return Self(spec,raw:samples)
    }
}
