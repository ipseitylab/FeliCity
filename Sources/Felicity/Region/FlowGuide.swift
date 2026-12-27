import Foundation
import simd

/// A short streamline either side of an intake. The trace samples both sides
/// of a four-metre cell edge, so a thin ridge cannot connect two water bodies.
struct FlowGuide:Sendable {
    struct Port:Sendable {
        var point:V3
        var role:WaterRole
        var risk:Bool
    }
    let site:V3
    let tap:V3?
    let role:WaterRole
    var current=WaterHeading()
    var concentration:Float=0,depth:Float=0
    var upper=[V3](),lower=[V3](),ports=[Port]()
    var danger:Bool {ports.contains{$0.risk} || (role.withdrawal && concentration>0.04)}
    var span:Float=0
    var version:UInt64=0
    var automatic=true
    init(land:Land,site point:V2,role:WaterRole,fitting:V2?=nil,reach:Float=420,
         lots:[Lot]=[],utilities:[Int]=[],excluding:Int?=nil) {
        self.site=xyz(point,land.surface(point)+0.75);self.role=role
        let origin=fitting ?? land.shorePoint(point,role:role,reach:min(1190,max(160,reach)))
        guard let location=origin else {tap=nil;return}
        func at(_ p:V2)->V3 {xyz(p,land.surface(p)+0.24)}
        self.tap=at(location)
        span=clamp(reach,75,640)
        let f=land.fluid(location)
        depth=f.x;concentration=f.w/max(0.001,f.x)
        guard depth>0.055 else{return}
        current=land.waterHeading(location)
        if current.source != .slackWater {
            upper=Self.trace(land,location,-1,span)
            lower=Self.trace(land,location,1,span)
        }
        func add(_ p:V2,_ other:WaterRole) {
            let d=distance(p,location)
            if d>span+48 || land.depth(p)<0.055 {return}
            let opposed=role.withdrawal != other.withdrawal && role != .flowStudy && other != .flowStudy
            let path=role.withdrawal ? upper:lower
            let risk=opposed && ((d<24 && Self.wet(land,from:location,to:p)) || path.contains{
                distance_squared($0.plane,p)<40*40 && Self.wet(land,from:$0.plane,to:p)
            })
            if ports.count<48 {ports.append(Port(point:at(p),role:other,risk:risk))}
            else if risk,let i=ports.lastIndex(where:{!$0.risk}) {ports[i]=Port(point:at(p),role:other,risk:true)}
        }
        for i in utilities where lots.indices.contains(i) {
            let l=lots[i],e=l.engineer
            if l.id != excluding,let p=e.tap,let candidate=e.waterRole(l.kind),candidate != .flowStudy {add(p,candidate)}
        }
        for work in land.devices where work.operating {
            if work.type == .drainPump {add(work.midpoint,.riverIntake)}
            if work.type == .pollutingOutlet {add(work.midpoint,.riverOutfall)}
        }
    }
    /// A short cross-stream warning radius must not jump a weir or a strip
    /// of dry ground. In the 4 m core the solver only exchanges flux through
    /// faces. At a diagonal corner at least one connecting cell must be wet.
    static func wet(_ land:Land,from a:V2,to b:V2)->Bool {
        let n=max(1,Int(ceil(distance(a,b)*0.5)))
        let delta=(b-a)/Float(n)
        var p=a
        for k in 1...n {
            let q=k==n ? b:a+delta*Float(k)
            if land.depth(q)<0.055 {return false}
            if RegionalGrid.inCore(p) && RegionalGrid.inCore(q) {
                let i=Land.index(p),j=Land.index(q)
                if abs(i-j)>1 && abs(i-j) != Land.n &&
                    land.water[i/Land.n*Land.n+j%Land.n].x<0.055 &&
                    land.water[j/Land.n*Land.n+i%Land.n].x<0.055 {return false}
            }
            p=q
        }
        return true
    }
    static func trace(_ land:Land,_ origin:V2,_ side:Float,_ meters:Float)->[V3] {
        var points=[xyz(origin,land.surface(origin)+0.32)]
        var p=origin
        var axis=land.waterHeading(origin).axis*side
        guard length_squared(axis)>0.49 else{return points}
        let steps=clamp(Int(meters/5),10,128),pitch=meters/Float(steps)
        for _ in 0..<steps {
            let direction=land.waterHeading(p)
            if direction.source == .slackWater {break}
            let next=direction.axis*side
            if dot(next,axis) < -0.15 {break}
            let ideal=unit(next*0.75+axis*0.25)
            let normal=perp(ideal)
            var best:V2?,score:Float = -.infinity
            for offset:Float in [0,0.28,-0.28,0.62,-0.62,1.1,-1.1] {
                let v=unit(ideal+normal*offset)
                let q=p+v*pitch
                if simd_reduce_max(abs(q))>=WorldScale.half {continue}
                let depth=land.depth(q)
                if depth<0.09 {continue}
                // Prefer deeper water only near a bank. In open water
                // the measured tangent remains authoritative.
                let value=min(1,depth*0.38)-abs(offset)*0.23
                if value>score && wet(land,from:p,to:q) {best=q;score=value}
                if score>0.99 {break}
            }
            guard let q=best else{break}
            if points.count>6 && points.dropLast(5).contains(where:{distance_squared(q,$0.plane)<pitch*pitch}){break}
            axis=unit(q-p);p=q
            points.append(xyz(p,land.surface(p)+0.32))
        }
        return points
    }
}

extension Studio {
    var waterRole:WaterRole? {
        if tool == .terrain && hydraulics.placing {
            switch hydraulics.type {
            case .pollutingOutlet:return .riverOutfall
            case .drainPump:return .riverIntake
            default:return .flowStudy
            }
        }
        if engineer.tap,let i=siteIndex {
            let site=city.town.lots[i]
            return site.engineer.waterRole(site.kind)
        }
        guard showBuilding else{return nil}
        if movingSite != nil,let site=draft.building?.lot {return site.engineer.waterRole(site.kind)}
        guard use == .waterworks || use == .treatment || use == .power || use == .port else{return nil}
        return (selectedAsset.plant ?? Engineering()).waterRole(use)
    }
    func flowGuide(_ work:Draft)->FlowGuide? {
        guard let role=waterRole else{return nil}
        let lot=work.building?.lot
        let p=work.cursor ?? city.rig.camera.focus.plane
        let span=clamp(city.rig.camera.range*0.77,86,640)
        let spot=engineer.tap || tool == .terrain ? p:lot?.center ?? p
        let wet=city.land.depth(p)>0.08
        let fitting=engineer.tap || tool == .terrain ? (wet ? p:nil):lot?.engineer.tap
        var guide=FlowGuide(land:city.land,site:spot,role:role,fitting:fitting,reach:span,
                            lots:city.town.lots,utilities:built.geometry.cache.parcels.waterPlants,excluding:lot?.id ?? siteID)
        guide.automatic=(lot?.engineer.automaticWater ?? false) && !engineer.tap
        guide.version=waterRevision
        return guide
    }
    func updateWaterGuide(_ now:Double) {
        guard let role=waterRole else {
            if draft.flow != nil {draft.flow=nil}
            return
        }
        if let last=draft.flow,last.role==role,
           (now-lastFlowUpdate<0.32 || (waterRevision==last.version && abs(last.span-clamp(city.rig.camera.range*0.77,86,640))<23)) {return}
        lastFlowUpdate=now
        draft.flow=flowGuide(draft)
    }
}
