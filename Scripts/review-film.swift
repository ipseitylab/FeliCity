import Foundation
import AVFoundation
import CoreVideo
import ImageIO

// A silent review of frames produced by the game. No system or window capture.
@main struct FrameReview {
    struct Failed:Error {let message:String;init(_ text:String){message=text}}
    static func main() async throws {
        guard CommandLine.arguments.count>2 else{throw Failed("usage review-film input-folder output.mp4")}
        let input=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let output=URL(fileURLWithPath:CommandLine.arguments[2])
        let list=try FileManager.default.contentsOfDirectory(at:input,includingPropertiesForKeys:nil)
            .filter{$0.pathExtension=="png"}.sorted{$0.lastPathComponent<$1.lastPathComponent}
        guard let first=list.first else{throw Failed("no recorded frames")}
        func load(_ file:URL)throws->CGImage {
            guard let read=CGImageSourceCreateWithURL(file as CFURL,nil),
                  let image=CGImageSourceCreateImageAtIndex(read,0,nil) else{throw Failed("bad frame")}
            return image
        }
        let frame=try load(first),w=frame.width,h=frame.height
        let writer=try AVAssetWriter(outputURL:output,fileType:.mp4)
        let settings:[String:Any]=[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:w,AVVideoHeightKey:h,
                                   AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:14_000_000,
                                   AVVideoProfileLevelKey:AVVideoProfileLevelH264HighAutoLevel]]
        let pixels=AVAssetWriterInput(mediaType:.video,outputSettings:settings)
        let format:[String:Any]=[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
                                 kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h,
                                 kCVPixelBufferCGImageCompatibilityKey as String:true,
                                 kCVPixelBufferCGBitmapContextCompatibilityKey as String:true]
        guard #available(macOS 26.0,*) else{throw Failed("Review encoder needs macOS 26 or later")}
        var source:CVPixelBufferPool?
        guard CVPixelBufferPoolCreate(nil,nil,format as CFDictionary,&source)==kCVReturnSuccess,
              let pool=source,writer.canAdd(pixels) else{throw Failed("writer format")}
        let sink=writer.inputPixelBufferReceiver(for:pixels,pixelBufferAttributes:nil)
        try writer.start()
        writer.startSession(atSourceTime:.zero)
        for (index,file) in list.enumerated(){
            let frame=try autoreleasepool { ()throws->CVReadOnlyPixelBuffer in
                var slot:CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil,pool,&slot)==kCVReturnSuccess,let buf=slot else{throw Failed("frame storage")}
                CVPixelBufferLockBaseAddress(buf,[])
                do{
                    defer{CVPixelBufferUnlockBaseAddress(buf,[])}
                    guard let ctx=CGContext(data:CVPixelBufferGetBaseAddress(buf),width:w,height:h,bitsPerComponent:8,
                          bytesPerRow:CVPixelBufferGetBytesPerRow(buf),space:CGColorSpace(name:CGColorSpace.sRGB)!,
                          bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue|CGImageAlphaInfo.premultipliedFirst.rawValue)
                          else{throw Failed("context")}
                    ctx.draw(try load(file),in:CGRect(x:0,y:0,width:w,height:h))
                }
                return CVReadOnlyPixelBuffer(unsafeBuffer:buf)
            }
            try await sink.append(frame,with:CMTime(value:Int64(index),timescale:30))
        }
        sink.finish()
        writer.endSession(atSourceTime:CMTime(value:Int64(list.count),timescale:30))
        await writer.finishWriting()
        guard writer.status == .completed else{throw writer.error ?? Failed("close")}
        let file=AVURLAsset(url:output)
        let tracks=try await file.load(.tracks)
        let time=try await file.load(.duration)
        guard tracks.count==1,tracks.first?.mediaType == .video,abs(time.seconds-Double(list.count)/30)<0.01 else{throw Failed("verification")}
        print("Verified \(w) × \(h) H.264 • \(list.count) frames • \(time.seconds) s • video only")
    }
}
