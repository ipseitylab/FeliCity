import Metal
import Foundation
import simd
import FelicityContracts

/// A page covers 256 m. Store only pages touched by a scar. Opaque fragments
/// and vegetation object shaders share one lookup, independent of land LOD.
struct ScorchMap {
    static let side=128
    static func cell(_ meters:Float)->Int {clamp(Int(floor(meters/256))+64,0,127)}
    static func encode(_ sites:[FireSite],scenes:[Int:IncidentScene]=[:])->[UInt32] {
        var active=[Int:[Int]]()
        for (i,s) in sites.enumerated() where s.char>0.001 {
            let r=s.radius*1.14
            for y in cell(s.point.y-r)...cell(s.point.y+r) {
                for x in cell(s.point.x-r)...cell(s.point.x+r) {
                    active[x+y*side,default:[]].append(i)
                }
            }
        }
        var pages=[UInt32](repeating:0,count:side*side)
        pages.reserveCapacity(side*side+sites.count*93)
        for key in active.keys.sorted() {
            let indices=active[key]!
            pages[key]=UInt32(pages.count)
            pages.append(UInt32(indices.count))
            for i in indices {
                let site=sites[i]
                pages.append(site.point.x.bitPattern);pages.append(site.point.y.bitPattern)
                pages.append((1/site.radius).bitPattern);pages.append(site.char.bitPattern)
                pages.append(site.heat.bitPattern)
                if let scene=scenes[site.id] {
                    for p in [scene.front,scene.roof] {
                        pages.append(p.x.bitPattern);pages.append(p.y.bitPattern);pages.append(p.z.bitPattern)
                    }
                }else{pages+=Array(repeating:0,count:6)}
            }
        }
        return pages
    }
}
final class FireFrame {
    var ground:MTLBuffer?
    var appliance,emitters:MTLBuffer?
    var stage=IncidentStage()
    func arrange(_ d:MTLDevice,city:City,geometry:Geometry,version:UInt64)throws {
        stage.gather(city,geometry,version)
        func send<E>(_ values:[E],into b:inout MTLBuffer?)throws {
            let size=MemoryLayout<E>.stride*values.count
            if size==0 {return}
            if (b?.length ?? 0)<size {
                guard let allocation=d.makeBuffer(length:size+4096,options:.storageModeShared) else{throw Violation("capacity")}
                b=allocation
            }
            b?.put(values)
        }
        try send(stage.gear,into:&appliance)
        try send(stage.effects,into:&emitters)
    }
    private var cached=[FireSite]()
    private var scenes:Set<Int>=[]
    private var baked:UInt64=0
    var active:Bool {!cached.isEmpty}
    func prepare(_ d:MTLDevice,sites:[FireSite],frame:inout FrameData)throws->Bool {
        frame.foliage.w=sites.isEmpty ? 0:1
        if sites==cached && (sites.isEmpty || baked==stage.revision && scenes.count==stage.sites.count && stage.sites.keys.allSatisfy(scenes.contains)) {return false}
        if !sites.isEmpty {
            let words=ScorchMap.encode(sites,scenes:stage.sites)
            if ground==nil || ground!.length<words.count*4 {
                guard let buf=d.makeBuffer(length:words.count*4+2048,options:.storageModeShared) else{throw Violation("capacity")}
                buf.label="Forest • active fuel and fire recovery"
                ground=buf
            }
            ground?.put(words)
        }
        cached=sites;baked=stage.revision;scenes=Set(stage.sites.keys)
        return true
    }
}
struct FirePass {
    let equipment,plume:MTLRenderPipelineState
    init(_ lib:MetalProgram)throws {
        equipment=try lib.render("fireGear",fragment:"motorLight",output:.lit)
        plume=try lib.render("fireSprite",fragment:"fireScatter",output:.particles)
    }
    func draw(_ enc:DrawPass,_ f:FrameData,_ slot:FireFrame,depth:MTLDepthStencilState) {
        if !slot.stage.gear.isEmpty {
            enc.gpu.setRenderPipelineState(equipment)
            enc.uniform(f,0,.vertex)
            enc.buffer(slot.appliance,1,.vertex)
            enc.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:0,vertexCount:slot.stage.gear.count)
        }
        if !slot.stage.effects.isEmpty {
            enc.gpu.setDepthStencilState(depth)
            enc.gpu.setRenderPipelineState(plume)
            enc.uniform(f,0,.vertex)
            enc.buffer(slot.emitters,1,.vertex)
            enc.gpu.drawPrimitives(primitiveType:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:slot.stage.effects.count*168)
        }
    }
}
