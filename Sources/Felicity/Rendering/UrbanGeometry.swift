import Foundation
import simd
import MetalKit
import FelicityContracts

struct Envelope:Sendable {
    var base:V4          // xyz and alignment padding
    var plan:V4          // signed tangent, width, depth
    var profile:V4       // height, podium, setback altitude, setback
    var finish:SIMD4<UInt32> // finish group, use, variation, colour
}
struct AlignmentStrip:Sendable {
    var ends:V4          // left, right, start height, end height
    var surface:V4       // colour, dash period, painted interval, LOD radius
}
struct SpanGeometry:Sendable {
    var a,b:V4           // position and metric station
    var flank:V4         // width-scaled cross vectors at either end
    var shape:SIMD4<UInt32> // strip range, visible radius, type
}
struct AvenueLight:Sendable {
    var base:V4
    var direction:V4
}
struct Neighborhood:Sendable {
    var active=false
    var library=ModelBank()
    var stock=[Envelope]()
    var roadways=[SpanGeometry]()
    var profile=[AlignmentStrip]()
    var lampPosts=[AvenueLight]()
    var memory:Int {
        library.bytes+stock.count*MemoryLayout<Envelope>.stride+roadways.count*MemoryLayout<SpanGeometry>.stride +
        profile.count*MemoryLayout<AlignmentStrip>.stride+lampPosts.count*MemoryLayout<AvenueLight>.stride
    }
    mutating func strips(_ s:Section,bridge:Bool=false,entrances:Int=0,slope:CurbApron?=nil)->Range<Int>{
        let apron=slope ?? CurbApron(openings:entrances)
        let gates=CurbGaps(s,apron.openings),dropped=CurbGaps(s,apron.sides)
        func sidewalk(_ a:Float,_ b:Float,_ part:Strip) {
            apron.pave(a,b,part){start,end,left,right,tone in
                // Negative periods encode the two far-edge heights. The
                // road mesh pass has no need for a dash interval here.
                let spec=V4(Float(tone),-1-left.y,right.y,9000)
                profile.append(AlignmentStrip(ends:V4(start,end,left.x,right.x),surface:spec))
            }
        }
        let first=profile.count
        func stripe(_ a:Float,_ b:Float,_ height:Float,_ rgb:Int,bottom:Float?=nil,period:Float=0,span:Float=0,limit:Float=9000){
            profile.append(AlignmentStrip(ends:V4(a,b,bottom ?? height,height),surface:V4(Float(rgb),period,span,limit)))
        }
        let paint=0xd9dbd4
        let layout=s.layout
        let w=s.asphalt/2
        if s.custom {
            for lane in layout {
                let l=lane.left,r=lane.right,code=lane.strip.kind
                if code == .sidewalk && dropped.interrupts(lane.center) {
                    sidewalk(lane.center<0 ? r:l,lane.center<0 ? l:r,lane.strip)
                    continue
                }
                if gates.interrupts(lane.center) && code == .green {
                    stripe(l,r,0.048,PavementFinish.coating(Strip(.drive),0x595a5b))
                    continue
                }
                let color:Int
                switch code {
                case .drive:color=0x474e53
                case .brtLane:color=0x9e493b
                case .brtPlatform:color=0xb7b6ab
                case .bus:color=0x8e4838
                case .pierReserve:color=0x9c9d92
                case .nonMotor:color=0x38666a
                case .green:color=0x638249
                case .sidewalk:color=0xc3bfae
                case .parking:color=0x595a5b
                case .railTrack:color=0x787269
                case .shoulder:color=0x525458
                }
                let raised=code == .brtPlatform || code == .sidewalk || code == .green || code == .pierReserve
                let finish=code == .drive && lane.strip.paint == nil ?
                    PavementFinish.asphalt(-lane.center,width:lane.strip.width):PavementFinish.coating(lane.strip,color)
                stripe(l,r,raised ? 0.18:code == .parking ? 0.035:0,finish)
                if raised {
                    for x in [l,r] {stripe(x,x,0.18,0x989996,bottom:0,limit:850);stripe(x-0.075,x+0.075,0.188,0xc6c5b9,limit:1250)}
                }
                if code == .pierReserve {
                    for side:Float in [-1,1] {
                        let p=lane.center+side*(lane.strip.width*0.5-0.22)
                        stripe(p-0.145,p+0.145,0.504,0xb2b2a6)
                        stripe(p+side*0.145,p+side*0.145,0.51,0x82867f,bottom:0.1)
                        stripe(p+side*0.145,p+side*0.145,0.46,0xe9ad44,bottom:0.28,period:4.2,span:0.66,limit:620)
                    }
                }
                if code == .railTrack {
                    for v:Float in [-0.77,0.77]{stripe(lane.center+v-0.075,lane.center+v+0.075,0.064,0xafb6b5)}
                }
            }
            for i in layout.indices.dropFirst() {
                let a=layout[i-1],b=layout[i],x=b.left
                if gates.interrupts(x) && !s.tidalBoundary(x) {continue}
                if a.strip.kind.active && b.strip.kind.active {
                    if s.tidalBoundary(x) {
                        for side:Float in [-1,1]{stripe(x+side*0.161-0.064,x+side*0.161+0.064,0.053,0xe9c269,period:6.7,span:3.64,limit:1800)}
                    }else if a.strip.direction != b.strip.direction {
                        for side:Float in [-1,1] {stripe(x+side*0.134-0.061,x+side*0.134+0.061,0.033,0xe8c16f,limit:1500)}
                    }else if a.strip.kind == .drive && b.strip.kind == .drive {
                        stripe(x-0.07,x+0.07,0.033,paint,period:8,span:3.52,limit:1500)
                    }else {stripe(x-0.086,x+0.086,0.035,paint,limit:1500)}
                }

            }
        }else {
            stripe(-w,w,0,PavementFinish.asphalt(0,width:s.lane,median:s.divide>0,centered:s.lanes%2 != 0))
            for f:Float in [-1,1] {
                if s.walk && dropped.has(f) {
                    sidewalk(w*f,s.half*f,Strip(.sidewalk))
                }else if s.walk {
                    stripe(w*f,s.half*f,0.18,PavementFinish.coating(Strip(.sidewalk),0xc3bfae))
                    stripe(w*f,w*f,0.18,0x8d9090,bottom:0,limit:1200)
                    stripe(w*f-0.08,w*f+0.08,0.19,0xc6c4b8,limit:1250)
                }
                if !gates.has(f) {stripe((w-0.32)*f,(w-0.17)*f,0.026,paint,limit:1500)}
            }
            for i in 1..<s.lanes {
                let x=s.offset(i)-s.lane*0.5
                if i==s.lanes/2 && s.median {
                    let h=s.divide/2
                    stripe(-h,h,0.13,0x6c8144)
                    for sign:Float in [-1,1] {stripe(sign*h-0.113,sign*h+0.113,0.15,0xc0b7a4,limit:1500)}
                } else if s.tidalBoundary(x) {
                    for side:Float in [-1,1]{stripe(x+side*0.161-0.064,x+side*0.161+0.064,0.055,0xe9c269,period:6.7,span:3.64,limit:1800)}
                } else if i==s.lanes/2 && s.way == .both {stripe(x-0.098,x+0.098,0.045,0xf1cc71,limit:1600)}
                else{stripe(x-0.071,x+0.071,0.036,paint,period:8,span:3.5,limit:1400)}
            }
        }
        if bridge {
            stripe(-s.half,s.half,-0.84,0x6f7372)
            for sign:Float in [-1,1] {
                let e=s.half*sign
                stripe(e,e,0.24,0x9e9f99,bottom:-0.85)
                stripe(e-sign*0.38,e,0.25,0xc4c2b7)
                for h:Float in [0.44,0.84,1.18] {
                    stripe(e,e,h,0x838886,bottom:h-0.08,limit:1750)
                    stripe(e-sign*0.112,e,h,0xb1b5b4,limit:1320)
                }
                stripe(e,e,1.18,0x626968,bottom:0.25,period:1.72,span:0.085,limit:670)
                let g=e-sign*1.22
                stripe(g,g,-0.83,0x575f61,bottom:-1.34)
                stripe(g-sign*0.48,g+sign*0.12,-1.34,0x797f7c)
            }
        }
        return first..<profile.count
    }
}
extension Geometry {
    /// Compact envelopes are independent of the camera. GPU object shaders submit
    /// only visible tiers and facade details whose projection still covers a pixel.
    mutating func cityBlock(_ l:Lot,hour:Int)->Bool {
        guard !l.damaged,hour-l.born>=3,l.campus?.sockets.isEmpty != false else{return false}
        let use=l.kind
        let base=Land.sample(floor,l.center)+0.115
        let seed=hashF(l.id+27),v=hashF(l.id*211)
        let type:UInt32
        switch use {
        case .cottage,.rowhouse,.eco:type=1
        case .office,.tech,.finance,.corporate,.hotel,.bank:type=2
        case .warehouse,.works,.maintenance,.garbage:type=3
        case .power,.solar,.wind,.waterworks,.stadium,.garage,.airport,.port,.treatment,.park:
            return false
        case .kindergarten,.school,.middleSchool,.seniorHigh,.fire,.police,.station,.post,.shelter,.telecom,.clinic,.university,.heating,.transformer:type=4
        case .leisure,.organic,.retail,.department:type=5
        default:type=0
        }
        let n=l.customization?.floors ?? (use.floors>=12 ? Int(Float(use.floors)*(0.78+v*v*1.06)):use.floors)
        let height=Float(n)*3.28+(type==3 ? 3.28:0)
        let w:Float=type==1 ? 12.45+seed*2.32:type==3 ? 19.4:15.2+v*3.6
        let d:Float=type==1 ? 10.9+v*1.9:type==3 ? 17.9:14.95+seed*3.3
        let lobby=type==1 || type==3 || height<8 ? 0:min(height-3.28,Float(1+l.id%2)*3.28)
        let taper=height>43 && seed>0.32
        let shoulder=taper ? Float(max(3,n*2/3))*3.28:height
        let retreat:Float=taper ? 1.2+v*1.54:0
        let finish:UInt32=type==2 ? UInt32(4+l.id%3):type==3 ? 3:UInt32(l.id%3)
        let color:UInt32=l.tint>100 ? UInt32(clamping:l.tint):0
        let envelope=Envelope(base:V4(xyz(l.center,base),0),plan:V4(l.tangent.x,l.tangent.y,w,d),
            profile:V4(height,lobby,shoulder,retreat),finish:SIMD4(finish,type,UInt32(truncatingIfNeeded:l.id),color))
        cityMesh.stock.append(envelope)
        if type==1 || (type==0 && l.id%3==0) {
            let p=l.center+l.tangent*9.7+perp(l.tangent)*(idSign(l.id)*9.45)
            forest.append(V4(xyz(p,Land.sample(floor,p)-0.18),4.5+3.5*seed))
        }
        return true
    }
    func idSign(_ id:Int)->Float {id%2==0 ? 1:-1}
    mutating func avenue(_ r:Road,_ net:Network,_ land:Land)->Bool {
        let s=r.section
        if !cityMesh.active || s.hasBRT || roadside.stops.contains(where:{$0.road==r.id}) || r.ring || r.hasTunnel || s.kind == .rail || s.kind == .slip || s.profile == .bridge || s.profile == .quay || s.barrier {return false}
        let physical=net.fitted(r)
        let nodes=(net.byRoad[r.id] ?? []).map{net.junctions[$0]}
        if nodes.contains(where:{$0.ramp || BoundaryMap.pair($0) != nil}) {return false}
        let excluded=nodes.reduce(into:Set<Int>()){$0.formUnion($1.hiddenSegments(r.id,last:physical.count-1))}
        var sweep=RoadRibbon(r,net,physical,excluded,fine:false)
        sweep.splitCurbs(r,cache.estates)
        let path=sweep.path,hidden=sweep.hidden,norm=sweep.normals
        finishEnds(r,physical,net,land)
        let surface=cityMesh.strips(s)
        var gates=[CurbApron.flat:surface]
        var span:Range<Int>?
        lanePaint(r,nodes:nodes,ribbon:sweep,physical:physical)
        let light=s.lampFooting
        var accumulated:Float=0,lastLight:Float = -13,lastTree:Float = -6
        for i in 1..<path.count {
            let a=path[i-1],b=path[i],start=accumulated
            accumulated+=distance(a,b)
            if hidden.contains(i){continue}
            let normal=norm[i-1],end=norm[i]
            let middle=(a+b)*0.5
            let bridge=r.onBridge(sweep.source(i),middle,land)
            if bridge && span==nil {span=cityMesh.strips(s,bridge:true)}
            let cuts:CurbApron=bridge || cache.estates.cuts.isEmpty ? .flat:
                CurbApron(road:r.id,section:s,estates:cache.estates,a:a.plane,b:b.plane,na:normal,nb:end)
            if gates[cuts]==nil {gates[cuts]=cityMesh.strips(s,slope:cuts)}
            let range=bridge ? (span ?? surface):(gates[cuts] ?? surface)
            let spec=SIMD4(UInt32(range.lowerBound),UInt32(range.count),UInt32(ceil(s.half+17)),UInt32(r.id))
            cityMesh.roadways.append(SpanGeometry(a:V4(a,start),b:V4(b,accumulated),
                flank:V4(normal.x,normal.y,end.x,end.y),shape:spec))
            let p=(a+b)/2
            let axis=unit(normal+end)
            if !bridge {
                let run=accumulated-start
                let rise=p.y-land.h(p.plane)
                if rise>0.7 {fillLength+=run}
                for sign:Float in [-1,1] {
                    let edge=s.half*sign
                    let toe=p.plane+axis*(edge+sign*4)
                    let water=land.depth(toe)
                    let delta=land.h(toe)-p.y
                    let bank=water>0.1 && delta<0
                    if bank {
                        let h=min(delta-0.92,-0.69),top:Float=0.26
                        quad(a+xyz(normal*edge,h),b+xyz(end*edge,h),b+xyz(end*edge,top),a+xyz(normal*edge,top),0x968878)
                        let lip=edge-sign*0.59
                        quad(a+xyz(normal*edge,top),a+xyz(normal*lip,top),b+xyz(end*lip,top),b+xyz(end*edge,top),0xbdb9ae)
                        quayLength+=run
                    }else if delta>0.72 && !cache.estates.close(toe,within:4.18) && !cache.estates.entrance(toe,road:r.id,margin:run*0.46) {
                        cutWall(a+xyz(normal*edge,0),b+xyz(end*edge,0),normal*sign,end*sign,land)
                        wallLength+=run
                    }else if delta < -0.85 && rise>0.59 && !cache.estates.close(toe,within:5.8) {
                        let toe=edge+sign*max(3,1.87*rise)
                        let start=a.plane+normal*toe,finish=b.plane+end*toe
                        quad(a+xyz(normal*edge,-0.04),b+xyz(end*edge,-0.04),xyz(finish,floor.height(finish)-0.12),xyz(start,floor.height(start)-0.12),0x658256)
                    }
                }
            }
            if s.lamps && accumulated-lastLight>29 && !hidden.contains(i-1) {
                lastLight=accumulated
                let anchor=p+xyz(axis*light.offset,0.14)
                if !light.double && cache.estates.entrance(anchor.plane,road:r.id){continue}
                let height:Float=s.kind == .avenue ? 8.4:6.1
                cityMesh.lampPosts.append(AvenueLight(base:V4(anchor,height),direction:V4(axis.x,axis.y,light.double ? 1:0,1)))
                lamps.append(anchor+xyz(-axis*1.9,height))
                if light.double {lamps.append(anchor+xyz(axis*1.9,height))}
            }else if !bridge && s.trees && accumulated-lastTree>15 {
                for f:Float in [-1,1] {
                    let q=p+xyz(axis*f*(s.half-0.82),-0.09)
                    if !cache.estates.entrance(q.plane,road:r.id) && !cache.estates.accessOnly(q.plane,2) {forest.append(V4(q,5.3+hashF(i+r.id*711)*2.8))}
                }
                lastTree=accumulated
            }
        }
        return true
    }
}
extension Geometry {
    func checkElevation()->(failed:Int,points:Int,worst:Float,position:V3) {
        var failed=0,count=0,worst:Float = -1,position=V3.zero
        for strip in cityMesh.roadways {
            let a=V2(strip.flank.x,strip.flank.y),b=V2(strip.flank.z,strip.flank.w)
            let radius=Float(strip.shape.z)-18
            for t:Float in [0.15,0.50,0.85] {
                for k:Float in [-0.87,-0.54,0,0.54,0.87]{
                    let p=lerp(strip.a.xyz3,strip.b.xyz3,t)+xyz(lerp(a,b,t)*radius*k,0)
                    let delta=floor.height(p.plane)-p.y
                    count+=1
                    if delta>0 {failed+=1}
                    if delta>worst {worst=delta;position=p}
                }
            }
        }
        return (failed,count,worst,position)
    }
}
