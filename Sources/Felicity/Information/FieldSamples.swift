import Foundation
import simd

struct DistrictWindow:Equatable {
    let mode:ServiceLayer
    let origin:V2
    let span:Float
    let revision:UInt64
    let reading:Int
    let selection:V2?
    let breeze:V2
    init(_ mode:ServiceLayer,_ city:City,revision:UInt64,selection:V2?=nil) {
        self.selection=mode.chain ? selection:nil
        let air=city.town.environment
        breeze=mode.wind ? air.wind*air.velocity:.zero
        let camera=city.rig.camera
        self.mode=mode;self.revision=revision
        let target=max(1,camera.range)*(camera.pitch<0.55 ? 7:5.3)
        let side=clamp(exp2(ceil(log2(target))),512,32768)
        span=side
        let step=side*0.125
        let x=(camera.focus.x/step).rounded()*step
        let z=(camera.focus.z/step).rounded()*step
        origin=simd_clamp(V2(x,z)-side/2,V2(repeating:-16384),V2(repeating:16384-side))
        if mode.radio || mode == .smartDevices {
            reading=city.town.hour*3600+(city.town.reports?.connectivity?.sampledSecond ?? 0)
        }else if mode == .trafficLoad {
            reading=city.town.hour
        }else if mode == .transit {
            reading=PassengerAccess.scheduleKey(city.town)
        }else{
            reading=mode.roads || mode == .parkingSpace ? Int(city.traffic.simulationTime*2):city.town.hour
        }
    }
    var transform:V4 {V4(origin.x,origin.y,1/span,Float(mode.rawValue))}
}

/// A compact tiled list on a view-independent world grid. Pan and zoom
/// reuse the same field until the focus leaves its current neighbourhood.
struct FieldSamples {
    static let divisions=32
    static let pixels=768
    struct Stroke {
        let segment:V4
        let style:V4
    }
    var shapes=[Stroke]()
    var cells=Array(repeating:[UInt32](),count:divisions*divisions)
    var slots:[SIMD2<UInt32>] {
        var n:UInt32=0
        return cells.map{a in
            let span=SIMD2(n,UInt32(a.count));n+=span.y;return span
        }
    }
    let window:DistrictWindow
    let spacing:Float
    init(_ key:DistrictWindow) {
        window=key;spacing=key.span/Float(Self.pixels)
    }
    mutating func add(_ a:V2,_ b:V2,radius:Float,value:Float,kind:Float,altitude:Float=0) {
        let r=max(radius,spacing*1.18)
        let n=Self.divisions
        let factor=Float(n)/window.span
        let lo=(simd_min(a,b)-window.origin-r-spacing)*factor
        let hi=(simd_max(a,b)-window.origin+r+spacing)*factor
        if simd_reduce_min(hi)<0 || simd_reduce_max(lo)>=Float(n) {return}
        let index=UInt32(shapes.count)
        let origin=window.origin
        let p=(a-origin)/spacing,q=(b-origin)/spacing
        shapes.append(Stroke(segment:V4(p.x,p.y,q.x,q.y),style:V4(r/spacing,clamp(value,0,1),kind,altitude)))
        for y in max(0,Int(lo.y))...min(n-1,Int(hi.y)) {
            for x in max(0,Int(lo.x))...min(n-1,Int(hi.x)) {cells[y*n+x].append(index)}
        }
    }
    mutating func buildings(_ town:Town) {
        let key=window.mode
        if key == .bikeHire {
            for b in town.cycling?.bays ?? [] {
                add(b.center,b.center,radius:211,value:b.quality,kind:2)
                add(b.center,b.center,radius:16,value:b.quality,kind:3)
            }
            return
        }
        let values=town.services?.values ?? []
        for (i,l) in town.lots.enumerated() {
            if l.born+3>town.hour {continue}
            let p=l.center
            if let (radius,power)=key.reach(l),power>0 {
                add(p,p,radius:radius,value:power,kind:key.radio ? 2:1)
            }
            guard l.active else{continue}
            if key.radio && l.delivery?.network?.handsets==0 {continue}
            if key == .attainment && (l.settlement?.schooling?.adults ?? 0)==0 {continue}
            if key.stage != nil && l.residents==0 {continue}
            let rating=key.quality(l,values.indices.contains(i) ? values[i]:Catchment())
            let dimensions=l.footprint
            let offset=l.tangent*max(0,(dimensions.x-dimensions.y)/2)
            add(p-offset,p+offset,radius:max(12,dimensions.y*0.69),value:rating,kind:3)
        }
    }
}
/// Score the two carriageways independently from physical occupancy,
/// measured speed versus the posted limit, and stationary queue time.
struct FlowSample {
    var fill:Float=0,ratio:Float=0,delay:Float=0
    var count=0
    mutating func add(_ m:Move,limit:Float){
        ratio+=min(1,m.rate/max(1,limit));delay=max(delay,m.wait)
        fill+=m.dimensions.x+1.25;count+=1
    }
    func quality(length:Float)->Float {
        if count==0{return 1}
        let v=ratio/Float(count)
        let used=min(1,fill/max(length,1))
        let blocked=smooth((delay-6)/41)
        let slow=(1-v)*min(1,0.45+used*2)
        return clamp(1-0.5*slow-0.5*used-0.46*blocked,0,1)
    }
}
extension FieldSamples {
    mutating func roads(_ t:Town,_ graph:StreetGraph,traffic:Traffic,flow:[LinkMeter]=[]) {
        let lanes=graph.lanes
        let notices=graph.policies(t).incidents
        // Volume is an hourly count for the entire corridor. Only the live
        // congestion layer can distinguish the two carriageways.
        if window.mode == .trafficLoad && flow.count != lanes.runs.count {return}
        let peak=window.mode == .trafficLoad ? flow.reduce(Int32(1)){max($0,$1.counts.x)}:1
        var scores=Array(repeating:FlowSample(),count:window.mode == .congestion ? 2*lanes.runs.count:0)
        for m in traffic.running where window.mode == .congestion && m.kind<=2 && (m.driver?.dwell ?? 0)==0 {
            guard let k=m.currentLane,lanes.lanes.indices.contains(k) else{continue}
            let lane=lanes.lanes[k]
            let key=lane.corridor*2+(lane.sign>0 ? 1:0)
            scores[key].add(m,limit:lanes.speed(lane,control:t.rules[lane.road]))
        }
        for (j,r) in lanes.runs.enumerated() {
            guard let section=graph.styles[r.road],section.kind != .rail else{continue}
            let middle=lanes.centroids[j]
            let d=abs(middle-window.origin-window.span/2)
            if simd_reduce_max(d)>window.span/2+(r.end-r.start)+section.half {continue}
            for sign in [-1,1] {
                var first:Int?,minOffset:Float=1000,maxOffset:Float = -1000
                var channels=0
                for i in r.lanes {
                    let lane=lanes.lanes[i]
                    if lane.sign != sign || !(lane.role == .drive || lane.role.busway) {continue}
                    first=i;channels+=1
                    minOffset=min(minOffset,lane.offset);maxOffset=max(maxOffset,lane.offset)
                }
                guard let index=first else{continue}
                let cap:Float=t.incidents[r.road] != nil ? 0:notices.slow.contains(index) ? 0.36:1
                let rate:Float
                if window.mode == .roadSurface {rate=min(cap,1-(t.wear[r.road] ?? 0))}
                else if window.mode == .trafficLoad {rate=sqrt(Float(flow[j].counts.x)/Float(peak))}
                else {
                    let sensor=scores[j*2+(sign>0 ? 1:0)]
                    rate=min(cap,sensor.quality(length:(r.hi-r.lo)*Float(channels)))
                }
                let offset=(minOffset+maxOffset)/2,radius=max(2.24,(maxOffset-minOffset)/2+1.8)
                let lane=lanes.lanes[index]
                var p=graph.lanePoint(lane,at:r.start,offset:offset)
                let steps=max(1,Int(ceil((r.end-r.start)/max(16,spacing*1.3))))
                for k in 1...steps {
                    let q=graph.lanePoint(lane,at:mixF(r.start,r.end,Float(k)/Float(steps)),offset:offset)
                    add(p.plane,q.plane,radius:radius,value:rate,kind:4,altitude:(p.y+q.y)/2)
                    p=q
                }
            }
        }
    }
}
