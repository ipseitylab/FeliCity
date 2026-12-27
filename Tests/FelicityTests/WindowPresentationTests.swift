import AppKit
import MetalKit
import ScreenCaptureKit
import Testing
@testable import Felicity

/// A correct shader readback can still be corrupted when the drawable is
/// displayed. Inspect only the game window owned by this test process, after
/// composition. Keep counts, never screenshots or audio.
private final class WindowProbe:NSObject,SCStreamOutput,@unchecked Sendable {
    struct Result {
        var frames=0,flashes=0,peak=0
    }
    let queue=DispatchQueue(label:"FeliCity window verification")
    private var counts=Result()
    var result:Result {queue.sync{counts}}

    func stream(_ stream:SCStream,didOutputSampleBuffer sample:CMSampleBuffer,of type:SCStreamOutputType) {
        guard type == .screen,let pixels=sample.imageBuffer,
              CVPixelBufferGetPixelFormatType(pixels)==kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixels,.readOnly) == kCVReturnSuccess else{return}
        defer{CVPixelBufferUnlockBaseAddress(pixels,.readOnly)}
        guard let base=CVPixelBufferGetBaseAddress(pixels) else{return}
        let width=CVPixelBufferGetWidth(pixels),height=CVPixelBufferGetHeight(pixels)
        let pitch=CVPixelBufferGetBytesPerRow(pixels)
        var bad=0
        for y in 0..<height {
            let row=base.advanced(by:y*pitch).assumingMemoryBound(to:UInt32.self)
            for x in 0..<width {
                let c=row[x]
                // Saturated magenta blocks in the daytime introduction scene.
                // Individual coloured signs and HUD icons are harmless.
                if (c & 0x00c080c0)==0x00c000c0 {
                    let green=(c>>8)&255
                    if min(c&255,(c>>16)&255)>green+120 {bad+=1}
                }
            }
        }
        counts.frames+=1
        counts.peak=max(counts.peak,bad)
        if bad>=128 {counts.flashes+=1}
    }
}

/// Opt in on a Mac with a graphical login. Use a separate test run so the
/// render loop and the compositor can run at their normal cadence.
@Test(.enabled(if:ProcessInfo.processInfo.environment["FEL_WINDOW_CHECK"]=="1"))
@MainActor func composedWindowDuringCameraMotion()async throws {
    let app=NSApplication.shared
    app.setActivationPolicy(.prohibited)
    app.finishLaunching()
    let desktop=try Desktop(try #require(MTLCreateSystemDefaultDevice()))
    let window=try #require(desktop.window as? GameWindow)
    let s=desktop.studio
    s.inspectMap()
    window.ignoresMouseEvents=true
    window.orderBack(nil)
    defer{window.orderOut(nil)}
    try await Task.sleep(for:.milliseconds(250))
    let view=try #require(window.surface)
    view.driveWhenOccluded=true
    let info=try await SCShareableContent.currentProcess
    let own=try #require(info.windows.first{$0.windowID==CGWindowID(window.windowNumber)})
    let filter=SCContentFilter(desktopIndependentWindow:own)
    let cfg=SCStreamConfiguration()
    cfg.width=Int(own.frame.width*window.backingScaleFactor)
    cfg.height=Int(own.frame.height*window.backingScaleFactor)
    cfg.ignoreShadowsSingleWindow=true
    cfg.pixelFormat=kCVPixelFormatType_32BGRA
    cfg.minimumFrameInterval=CMTime(value:1,timescale:165)
    cfg.showsCursor=false
    cfg.capturesAudio=false
    let start=s.viewRig.camera
    for mode in Upscale.allCases {
        s.scaler=mode
        let observer=WindowProbe()
        let stream=SCStream(filter:filter,configuration:cfg,delegate:nil)
        try stream.addStreamOutput(observer,type:.screen,sampleHandlerQueue:observer.queue)
        try await stream.startCapture()
        do {
            let timeout=ContinuousClock.now + .seconds(60)
            let first=s.renderer.frame
            while s.renderer.frame-first<420 {
                let frame=s.renderer.frame
                let i=(frame-first)%140
                switch i {
                case 0:s.viewRig.camera=start
                case 1..<40:s.viewRig.camera.pan(dx:i<20 ? 12:-12,dy:4)
                case 40..<100:s.viewRig.camera.zoom(i<70 ? -0.067:0.067)
                case 100..<120:s.viewRig.camera.orbit(dx:12,dy:-3)
                case 120:s.viewRig.camera=Camera(focus:V3(-204,8,-60),yaw:1.44,pitch:0.45,range:145)
                case 130:s.viewRig.camera=start
                default:break
                }
                s.projection.move()
                while frame==s.renderer.frame {
                    try #require(!s.failed && ContinuousClock.now<timeout)
                    try await Task.sleep(for:.milliseconds(1))
                }
            }
        }catch{
            try? await stream.stopCapture()
            throw error
        }
        try await stream.stopCapture()
        let result=observer.result
        print("Window \(mode) • \(result.frames) samples • \(result.flashes) flashes • peak \(result.peak) magenta pixels")
        #expect(s.renderer.active==mode)
        #expect(result.frames>=120)
        #expect(result.flashes==0)
    }
}
