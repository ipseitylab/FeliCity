import Foundation
import Metal
import simd
import FelicityContracts

/// Rigid placements, projected again from the previous displayed pose for
/// MetalFX. One mesh per asset state and one draw per visible detail tier.
struct MarinePose {
    var root:V4,axis:V4,oldRoot:V4,oldAxis:V4
    init(_ position:V3,_ bearing:V2,_ kind:Float,_ level:Float=0,_ span:Float=0,previous:Self?=nil) {
        root=V4(position,kind);axis=V4(bearing.x,bearing.y,level,span)
        oldRoot=previous?.root ?? root;oldAxis=previous?.axis ?? axis
    }
}

struct MarineProjection {
    let matrix:simd_float4x4
    let factors:V2
    init(_ matrix:simd_float4x4) {
        self.matrix=matrix
        let rows=matrix.transpose
        factors=V2(max(length((rows[0]+rows[3]).xyz3),length((rows[0]-rows[3]).xyz3)),
                   max(length((rows[1]+rows[3]).xyz3),length((rows[1]-rows[3]).xyz3)))
    }
    static func radius(_ kind:WharfKind)->Float {
        // Include the entire apron, corner bays and projecting crane arms.
        let margin:Float=kind == .oceanTerminal ? 92:43
        return length(kind.size*0.5)+margin
    }
    func tier(_ p:V3,_ r:Float)->Int? {
        let v=matrix*V4(p,1)
        if v.w+r<0 || v.w-r>12000 || abs(v.x)>v.w+factors.x*r || abs(v.y)>v.w+factors.y*r{return nil}
        return v.w<r*11 ? 2:v.w<r*34 ? 1:v.w<r*80 ? 0:-1
    }
}
final class MaritimePass {
    enum Model:Hashable {
        case pier(WharfKind)
        case vessel(SeaHull,Bool)
        case oceanFreight(Int)
        case boom,platform,shoreCrane,stack(Int),transporter,load,hoist
    }
    struct Key:Hashable {var type:Model;var detail:Int}
    struct Ranges {
        var proxy,start,base,medium,near:Int
        func vertices(_ level:Int)->Range<Int>{
            level<0 ? proxy..<start:start..<(level==0 ? base:level==1 ? medium:near)
        }
    }
    struct Draw {
        let vertices:Range<Int>,offset,count:Int
        let span:Bool
    }
    let lit,depth:MTLRenderPipelineState
    let device:MTLDevice
    private(set) var models:MTLBuffer?
    private var ranges=[Model:Ranges]()
    private var draws=[Draw]()
    private var history=[Int:MarinePose]()
    private var current=[Int:MarinePose]()
    private var bucketIndex=[Key:Int]()
    private var bucketKeys=[Key]()
    private var buckets=[[MarinePose]]()
    private var instances=[MarinePose]()
    private var disturbances=[V4]()
    private weak var scene:BufferedScene?
    init(_ d:MTLDevice,_ program:MetalProgram)throws {
        device=d
        lit=try program.render("marineVertex",fragment:"marineLight",output:.lit)
        depth=try program.render("marineVertex",fragment:nil,output:.depth)
    }
    private func bake()throws {
        var values=[V4]()
        func add(_ model:Model,_ part:Exterior) {
            let proxy=values.count
            values+=part.farProxy
            let i=values.count
            ranges[model]=Ranges(proxy:proxy,start:i,base:i+part.envelope.count,medium:i+part.envelope.count+part.features.count,near:i+part.count)
            values+=part.envelope;values+=part.features;values+=part.trim
        }
        for k in WharfKind.allCases where k != .oceanTerminal {add(.pier(k),Exterior(wharf:k))}
        var apron=Exterior(componentSize:WharfKind.oceanTerminal.size)
        apron.oceanApron(overview:false)
        add(.platform,apron);add(.shoreCrane,Exterior.sts())
        for i in 0..<5 {add(.stack(i),Exterior.boxBlock(i))}
        add(.transporter,Exterior.transporter());add(.load,Exterior.boxLoad());add(.hoist,Exterior.hoist())
        for h in SeaHull.allCases where h != .passengerCat {
            if h == .oceanCarrier {
                var single=Exterior(componentSize:[h.length,h.beam])
                single.cargoHull(h,loaded:false,stow:false)
                add(.vessel(h,false),single)
                for n in 0...4 {
                    var boxes=Exterior(componentSize:[h.length,h.beam])
                    boxes.bayStowage(LinesPlan(type:h),loaded:n>0,loadStep:n)
                    add(.oceanFreight(n),boxes)
                }
                continue
            }
            add(.vessel(h,false),Exterior(hull:h,loaded:false))
            if h == .coastalFeeder || h == .aggregateCarrier || h == .seineBoat {
                add(.vessel(h,true),Exterior(hull:h,loaded:true))
            }
        }
        var beam=Exterior(componentSize:[1,1])
        for j in 0..<12 {
            beam.block((Float(j)+0.5)/12,0,0.077,1.0/12,0.15,0.154,j%2==0 ? 0xf4f0dd:0xb3281e,soffit:true)
        }
        beam.block(0,0,1.48,0.044,0.4,0.29,-60)
        add(.boom,beam)
        guard values.count<1_000_000,let buffer=device.makeBuffer(length:values.count*16,options:.storageModeShared) else{throw Violation("capacity")}
        buffer.put(values);buffer.label="Waterfront / indexed by vessel state and dock design"
        models=buffer
    }
    func prepare(_ c:City,_ slot:FrameSlot,_ f:FrameData,_ s:BufferedScene)throws {
        draws.removeAll(keepingCapacity:true)
        slot.hulls=0
        guard let h=c.town.harbor,!h.empty else{
            if models != nil {models=nil;history=[:];current=[:];ranges=[:]}
            slot.maritime=nil;slot.wake=nil
            return
        }
        if scene !== s {history.removeAll(keepingCapacity:true);scene=s}
        if models==nil {try bake()}
        for i in 0..<bucketKeys.count {buckets[i].removeAll(keepingCapacity:true)}
        bucketIndex.removeAll(keepingCapacity:true)
        bucketKeys.removeAll(keepingCapacity:true)
        instances.removeAll(keepingCapacity:true)
        current.removeAll(keepingCapacity:true)
        disturbances.removeAll(keepingCapacity:true)
        let projection=MarineProjection(f.vp)
        @inline(__always) func visible(_ p:V3,_ r:Float)->Int? {projection.tier(p,r)}
        @inline(__always) func add(_ model:Model,_ tier:Int,_ pose:MarinePose) {
            let key=Key(type:model,detail:tier)
            if let idx=bucketIndex[key] {
                buckets[idx].append(pose)
            }else{
                let idx=bucketKeys.count
                bucketIndex[key]=idx
                bucketKeys.append(key)
                if idx<buckets.count {
                    buckets[idx].append(pose)
                }else{
                    buckets.append([pose])
                }
            }
        }
        for w in h.parts {
            let center=xyz(w.center,w.origin.y)
            guard let tier=visible(center,MarineProjection.radius(w.kind)) else{continue}
            if w.kind != .oceanTerminal {
                add(.pier(w.kind),tier,MarinePose(center,w.axis,0));continue
            }
            add(.platform,tier,MarinePose(center,w.axis,0))
            let normal=perp(w.axis)
            for berth in 0..<w.slots {
                let edge=w.apron(berth)
                let vessel=h.services.first{$0.berth==w.id && $0.bay==berth}
                for j in 0..<6 {
                    let band=edge+normal*((Float(j)-2.5)*48)
                    let crane=xyz(band,w.origin.y)
                    if let detail=visible(crane,113) {add(.shoreCrane,detail,MarinePose(crane,w.axis,0))}
                    for k in 0..<3 {
                        let block=xyz(band-w.axis*(Float(k)*207+259),w.origin.y)
                        if let detail=visible(block,98) {
                            add(.stack((j+berth+2*k)%5),detail,MarinePose(block,w.axis,0))
                        }
                    }
                    let p=vessel?.lifts?.first{$0.track==j}
                    let shuttle=xyz(band+w.axis*(p?.agv ?? -153),w.origin.y+0.15)
                    guard let detail=visible(shuttle,144) else{continue}
                    let token=1_100_000_000+w.id*133+berth*18+j*3
                    let agv=MarinePose(shuttle,w.axis,0,previous:history[token])
                    current[token]=agv
                    add(.transporter,detail,agv)
                    if let p {
                        let position=xyz(band+w.axis*p.box.x,w.origin.y+p.box.y+0.15)
                        let box=MarinePose(position,w.axis,-2,0,Float(p.order%113),previous:history[token+1])
                        current[token+1]=box;add(.load,detail,box)
                        if p.progress<7 || p.progress>21 {
                            let rise=(p.progress<7 ? Float(23):41)-p.box.y-2.59
                            let rig=MarinePose(position+V3(0,2.59,0),w.axis,6,max(0.1,rise),previous:history[token+2])
                            current[token+2]=rig;add(.hoist,0,rig)
                        }
                    }
                }
            }
        }
        let alpha=clamp(Float(c.traffic.residual ?? 0)*10,0,1)
        for boat in h.services {
            guard let dock=h.parts.first(where:{$0.id==boat.berth}) else{continue}
            let track=boat.renderedPose(dock,blend:alpha)
            let center=track.center,axis=track.heading
            guard visible(center,boat.hull.length*2.14) != nil else{continue}
            disturbances.append([center.x,center.z,axis.x,axis.y])
            disturbances.append([boat.hull.length,boat.hull.beam,boat.speed,center.y])
            guard var tier=visible(center,boat.hull.length) else{continue}
            let range=distance(center,f.eyeTime.xyz3)
            if range>max(440,boat.hull.length*2.2){tier=min(tier,1)}
            if range>max(2000,boat.hull.length*6){tier=min(tier,0)}
            let id=boat.id,ratio=Float(boat.payload)/Float(boat.hull.load)
            let level=0.076*sin(0.73*f.eyeTime.w+Float(id%29))-min(0.27,ratio*0.39)
            let pose=MarinePose(center+V3(0,level,0),axis,-1,boat.speed,Float((id+1)%99+1),previous:history[id])
            current[id]=pose
            if boat.hull == .oceanCarrier {
                let step=boat.payload==0 ? 0:clamp(Int(ceil(ratio*4)),1,4)
                add(.vessel(boat.hull,false),tier,pose)
                add(.oceanFreight(step),tier,pose)
            }else{
                let loaded=boat.payload>0 && boat.hull != .vehicleShip
                add(.vessel(boat.hull,loaded),tier,pose)
            }
        }
        if !disturbances.isEmpty {
            if slot.wake==nil {slot.wake=device.makeBuffer(length:Harbor.maxSailings*32,options:.storageModeShared)}
            guard let wake=slot.wake else{throw Violation("capacity")}
            wake.put(disturbances);slot.hulls=disturbances.count/2
        }
        for b in h.bridges {
            guard let range=s.leaves[b.id],visible(b.center,2*b.radius+22) != nil else{continue}
            let type=Float(1+SpanDesign.allCases.firstIndex(of:b.design)!)
            let pose=MarinePose(b.center,b.axis,type,b.motion,b.radius,previous:history[-b.id])
            current[-b.id]=pose
            draws.append(Draw(vertices:range,offset:instances.count,count:1,span:true))
            instances.append(pose)
            var down:Float=b.red ? 1:0
            if b.state == .spanWarning {down=smooth(b.elapsed/3.2)}
            if b.state == .roadRelease {down=1-smooth(b.elapsed/1.5)}
            for dir:Float in [-1,1] {
                let approach=b.center+xyz(b.axis*(b.stopLine*dir),1.22)
                for edge:Float in [-1,1] {
                    let p=approach+xyz(perp(b.axis)*edge*(b.halfWidth+0.5),0)
                    let key = -1_000_000_000-4*b.id-(dir>0 ? 2:0)-(edge>0 ? 1:0)
                    let bar=MarinePose(p,-perp(b.axis)*edge,5,down,b.halfWidth+0.42,previous:history[key])
                    current[key]=bar;add(.boom,0,bar)
                }
            }
        }
        swap(&history,&current)
        for (idx,key) in bucketKeys.enumerated() {
            guard let mesh=ranges[key.type] else{continue}
            let values=buckets[idx]
            draws.append(Draw(vertices:mesh.vertices(key.detail),offset:instances.count,count:values.count,span:false))
            instances+=values
        }
        let size=instances.count*MemoryLayout<MarinePose>.stride
        guard size>0 else{return}
        if size>(slot.maritime?.length ?? 0) {
            slot.maritime=device.makeBuffer(length:max(4096,(size+4095) & ~4095),options:.storageModeShared)
        }
        guard let buffer=slot.maritime else{throw Violation("capacity")}
        buffer.put(instances)
    }
    func draw(_ enc:DrawPass,_ f:FrameData,_ slot:FrameSlot,_ s:BufferedScene,shadow:Bool) {
        guard !draws.isEmpty,let memory=slot.maritime,let models else{return}
        enc.gpu.setRenderPipelineState(shadow ? depth:lit)
        enc.uniform(f,0,.vertex)
        for d in draws {
            guard let b=d.span ? s.spanDecks:models else{continue}
            enc.buffer(b,1);enc.buffer(memory,2,offset:d.offset*MemoryLayout<MarinePose>.stride)
            enc.gpu.drawPrimitives(primitiveType:.triangle,vertexStart:d.vertices.lowerBound,
                                   vertexCount:d.vertices.count,instanceCount:d.count)
        }
    }
}
