import AppKit
import MetalKit
import FelicityContracts

extension Verification {
    /// Exercise the normal three frames in flight. A synchronous photo after
    /// every draw would hide cross-frame hazards on an untracked Metal heap.
    static func cameraMotion(_ d:MTLDevice)throws {
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:960,height:540),styleMask:[.titled],backing:.buffered,defer:false)
        let view=MTKView(frame:window.contentView!.bounds,device:d)
        view.isPaused=true;view.framebufferOnly=false;view.autoResizeDrawable=false
        window.contentView=view;window.alphaValue=0;window.ignoresMouseEvents=true;window.orderBack(nil)
        defer {window.orderOut(nil)}
        let mode=CommandLine.arguments.dropFirst(2).first.flatMap(Upscale.init(rawValue:)) ?? .temporal
        let width=1920,height=1080
        view.drawableSize=CGSize(width:width,height:height)
        // The paused probe obtains drawables directly from the layer.
        // MTKView.draw() would normally synchronise this size for us.
        (view.layer as? CAMetalLayer)?.drawableSize=view.drawableSize
        (view.layer as? CAMetalLayer)?.displaySyncEnabled=false
        var city=try City.alder()
        let built=try BuiltWorld(city)
        let renderer=try Renderer(d)
        let ring=try renderer.slots.map{_ in
            guard let b=d.makeBuffer(length:width*height*4,options:.storageModeShared) else{throw Violation("capacity")}
            return b
        }
        let slowStart=300,moving=slowStart+96,frames=moving+16
        var slowPrior=[UInt8](),peakFraction=0.0,peakMeanChange=0.0
        var peak=0,blank=0
        var prior=[UInt8](),worstChange=0
        for i in 0..<(frames+ring.count) {
            let k=i%ring.count
            if i>=ring.count {
                let slot=renderer.slots[k]
                guard renderer.targets?.outputW==width,renderer.targets?.outputH==height else{throw Violation("motion resolution")}
                guard slot.ready.wait(timeout:.now()+10) == .success else{throw Violation("motion GPU timeout")}
                slot.ready.signal()
                if let error=renderer.lastError {throw Violation(error)}
                let pixels=ring[k].contents().assumingMemoryBound(to:UInt8.self)
                var purple=0,lit=0
                for p in stride(from:0,to:width*height*4,by:4) {
                    let b=Int(pixels[p]),g=Int(pixels[p+1]),r=Int(pixels[p+2])
                    if min(b,r)>g+48 && max(b,r)>120 {purple+=1}
                    if max(r,g,b)>24 {lit+=1}
                }
                peak=max(peak,purple)
                if lit<width*height/10 {blank+=1}
                if purple>30 {print("Frame \(i-ring.count) purple \(purple)")}
                // Probe subpixel motion as well as drastic changes in pose.
                // Whole-image exposure jumps and large tiles flipping color
                // can pass both the blank-frame and the magenta tests.
                if (slowStart..<moving).contains(i-ring.count) {
                    var sample=[UInt8](),changed=0,brightnessDelta=0
                    sample.reserveCapacity(width*height/64)
                    for y in stride(from:4,to:height,by:8) {
                        for x in stride(from:4,to:width,by:8) {
                            let p=(y*width+x)*4
                            let luma=(Int(pixels[p])+2*Int(pixels[p+1])+Int(pixels[p+2]))/4
                            if !slowPrior.isEmpty {
                                let delta=luma-Int(slowPrior[sample.count])
                                brightnessDelta+=delta
                                if abs(delta)>48 {changed+=1}
                            }
                            sample.append(UInt8(luma))
                        }
                    }
                    slowPrior=sample
                    peakFraction=max(peakFraction,Double(changed)/Double(sample.count))
                    peakMeanChange=max(peakMeanChange,Double(abs(brightnessDelta))/Double(sample.count))
                }
                // Same view, different camera mode on each frame forces a
                // true history reset. Retain CPU samples before the ring
                // slot gets recycled. Black/purple checks miss this shimmer.
                if i-ring.count>=moving {
                    var sample=[UInt8](),changed=0
                    sample.reserveCapacity(width*height/16)
                    for y in stride(from:0,to:height,by:4) {
                        for x in stride(from:0,to:width,by:4) {
                            let offset=(y*width+x)*4
                            let luma=UInt8((Int(pixels[offset])+2*Int(pixels[offset+1])+Int(pixels[offset+2]))/4)
                            if !prior.isEmpty && abs(Int(luma)-Int(prior[sample.count]))>16 {changed+=1}
                            sample.append(luma)
                        }
                    }
                    prior=sample;worstChange=max(worstChange,changed)
                }
            }
            if i>=frames {continue}
            let t=Float(i)*0.092
            let r=Float(120)*exp(2.8*sin(t))
            if i>=moving {
                city.rig.camera=Camera(focus:V3(-350,12,-240),yaw:0.37,pitch:0.97,range:154,
                                       mode:i.isMultiple(of:2) ? .orbit:.free)
            }else if i>=slowStart {
                let tick=Float(i-slowStart)
                city.rig.camera=Camera(focus:V3(-350+tick*0.018,12,-240),yaw:0.37+tick*0.00031,
                                       pitch:0.97-0.0001*tick,range:154*exp(-tick*0.00051))
            }else if i<240 {
                city.rig.camera=Camera(focus:V3(-80+92*sin(t*1.3),5,25+83*cos(t)),yaw:t*0.64,pitch:0.53+0.36*cos(t),range:r)
            }else if i%10<6 {
                city.rig.camera.pan(dx:35,dy:-20)
                city.rig.camera.zoom(i<270 ? 0.1:-0.1)
            }
            let end=CACurrentMediaTime()+10
            while try !autoreleasepool(invoking:{try renderer.draw(view,city:city,geometry:built.geometry,
                revision:1,waterRevision:1,mode:mode,low:false,contours:false,sunAngle:0.82,probe:ring[k])}) {
                guard CACurrentMediaTime()<end else{throw Violation("motion drawable timeout")}
                Thread.sleep(forTimeInterval:0.0002)
            }
        }
        print("Camera motion \(mode.rawValue) • \(frames) frames • peak purple pixels \(peak)/\(width*height) • \(blank) blank")
        print("History resets • peak luminance changes over 16/255: \(worstChange)/\(prior.count)")
        print(String(format:"Slow pan, zoom and turn • peak mean change %.3f/255 • pixels changing over 48/255 at most %.2f%%",peakMeanChange,peakFraction*100))
        guard !slowPrior.isEmpty,peakMeanChange<4,peakFraction<0.15 else{throw Violation("camera luminance jump")}
        guard !prior.isEmpty,worstChange<prior.count/200 else{throw Violation("material shimmer")}
        guard blank==0,peak<=30 else{throw Violation("camera flash")}
    }
}
