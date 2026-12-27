import Foundation
import simd
import FelicityContracts

/// Structural deltas never rewind an entire harbour. Later wages, catches,
/// vessel wear and the owners of in-flight shipments remain live on undo.
enum HarborWork:Sendable {
    case platform(Wharf,add:Bool,gate:OutsideLink?)
    case line(Sailing?,Sailing?)
    case group([Sailing])
    static let directLength:Float=845
    static func directPrice(_ ships:Int)->Int64{
        Int64(ships)*Int64(directLength*18+SeaHull.oceanCarrier.length*38000)
    }
    var isService:Bool {
        switch self {case .line,.group:true;default:false}
    }
    case span(OpeningBridge?,OpeningBridge?)
    case specialization(Int,SeafoodRole?,SeafoodRole?)
    var price:Int64 {
        switch self {
        case let .group(ships):return Self.directPrice(ships.count)
        case let .platform(part,add,_):return add ? part.kind.cost:0
        case let .line(a,b):
            guard let b else{return 0}
            return Int64(b.course.length*18+(a==nil ? b.hull.length*38000:0))
        case let .span(a,b):
            guard let b else{return 0}
            return Int64(b.radius*b.halfWidth*(a==nil ? 18450:6050))
        case .specialization:return 0
        }
    }
    var bytes:Int {
        func size(_ s:Sailing?)->Int {
            guard let s else{return 0}
            return s.course.points.count*12+s.course.waypoints.count*8+(s.course.passages.count+(s.course.fixed?.count ?? 0))*32+512
        }
        if case let .group(s)=self{return s.reduce(0){$0+size($1)}}
        if case let .line(a,b)=self{return size(a)+size(b)}
        return 768
    }
    func apply(to town:inout Town,reverse:Bool)throws {
        var h=town.waterfront
        var links=town.gateways ?? []
        var role:(Int,SeafoodRole?)?
        var release:Int?
        var deepPort:(Int,Bool)?
        switch self {
        case let .group(ships):
            guard (1...7).contains(ships.count) else{throw Violation("pickBerth")}
            var proposed=town
            for ship in ships {
                try HarborWork.line(nil,ship).apply(to:&proposed,reverse:reverse)
            }
            town=proposed
            return
        case let .platform(w,add,gate):
            guard let p=town.lots.firstIndex(where:{$0.id==w.port && $0.kind == .port}) else{throw Violation("harborPickPort")}
            if add != reverse {
                guard h.parts.count<Harbor.maxWharves,w.valid,!h.parts.contains(where:{$0.id==w.id || $0.plot.overlaps(w.plot,clearance:0.15)})
                    else{throw Violation("plotOccupied")}
                if let gate {
                    guard links.count<128,!links.contains(where:{$0.id==gate.id}) else{throw Violation("capacity")}
                    links.append(gate)
                }
                h.parts.append(w);h.serial=max(h.serial,w.id+1)
            }else{
                guard let i=h.parts.firstIndex(where:{$0.id==w.id}),!h.services.contains(where:{$0.berth==w.id}) else{throw Violation("berthBusy")}
                if let gate {
                    guard !town.exchange.incoming.contains(where:{$0.port==gate.id}) else{throw Violation("berthBusy")}
                    links.removeAll{$0.id==gate.id}
                }
                h.parts.remove(at:i)
            }
            if w.kind == .oceanTerminal {deepPort=(p,h.has(.oceanTerminal,at:w.port))}
            if w.kind == .fishingDock || w.kind == .netFarm {
                let catches=h.has(.fishingDock,at:w.port) || h.has(.netFarm,at:w.port)
                role=(p,catches ? .fishLanding:nil)
            }
        case let .line(a,b):
            let old=reverse ? b:a,target=reverse ? a:b
            var updated=target
            if let old {
                guard let at=h.services.firstIndex(where:{$0.id==old.id}) else{throw Violation("invalidHarbor")}
                let current=h.services[at]
                guard !current.atSea,current.payload==0,
                      !town.exchange.incoming.contains(where:{$0.sea?.line==old.id}) else{throw Violation("berthBusy")}
                h.services.remove(at:at)
                if let target {
                    var next=current
                    next.course=target.course;next.distance=0;next.elapsed=0;next.hold=nil
                    updated=next
                }
            }
            if let s=updated {
                guard h.services.count<Harbor.maxSailings,s.valid else{throw Violation("capacity")}
                h.services.append(s);h.serial=max(h.serial,s.id+1)
            }
        case let .span(a,b):
            let old=reverse ? b:a,target=reverse ? a:b
            if let old {
                guard let span=h.span(old.id),span.state == .roadOpen,span.requests==0,
                      !h.services.contains(where:{$0.course.passages.contains(where:{$0.road==span.id})}) else{throw Violation("berthBusy")}
                h.bridges.removeAll{$0.id==old.id};release=old.id
            }
            if let span=target {
                guard h.bridges.count<Harbor.maxSpans,span.valid else{throw Violation("capacity")}
                h.bridges.append(span);release=span.id
            }
        case let .specialization(id,a,b):
            let selected=reverse ? a:b
            guard let i=town.lots.firstIndex(where:{$0.id==id}),selected?.supports(town.lots[i].kind) != false,
                  town.lots[i].kind != .port,town.lots[i].industry?.individual != true else{throw Violation("seafoodPick")}
            role=(i,selected)
        }
        guard h.valid else{throw Violation("invalidHarbor")}
        if let deepPort {town.lots[deepPort.0].intermodal=deepPort.1 ? true:nil}
        if let release{town.lift[release]=nil}
        if let role {town.lots[role.0].seafood=role.1}
        town.gateways=links.isEmpty && town.gateways==nil ? nil:links
        town.harbor=h.empty && h.serial==1 && h.grounds.isEmpty && h.records==HarborBooks() ? nil:h
    }
}
extension City {
    mutating func buildPort(_ work:HarborWork)throws->Edit {
        var next=town
        try work.apply(to:&next,reverse:false)
        try next.validatePortLinks()
        try next.pay(work.price)
        let edit=Edit(port:work,delta:next.balance-town.balance)
        town=next
        return edit
    }
    func marineGate(_ dock:Wharf)throws->OutsideLink? {
        guard dock.kind.hull?.freight==true,
              let site=town.lots.first(where:{$0.id==dock.port && $0.kind == .port}) else{return nil}
        let current=town.gateways ?? []
        guard !current.contains(where:{$0.terminal==dock.port && $0.mode == .seaLane}) else{return nil}
        guard site.road>0,current.count<128 else{throw Violation("gateFacility")}
        return OutsideLink(id:(current.map(\.id).max() ?? 0)+1,mode:.seaLane,road:site.road,far:false,terminal:site.id,quayManaged:true)
    }

    func marineWork(_ w:Wharf,net:Network)throws->HarborWork {
        guard w.valid,let port=town.lots.first(where:{$0.id==w.port && $0.kind == .port}),distance(w.center,port.center)<860 else{throw Violation("harborPickPort")}
        let h=town.waterfront
        guard w.plot.corners.allSatisfy({land.territory.allows($0)}),!w.plot.obstructed(by:net),
              !town.lots.contains(where:{w.plot.overlaps(Plot($0),clearance:0.65)}),
              !h.parts.contains(where:{$0.plot.overlaps(w.plot,clearance:0.15)}) else{throw Violation("plotOccupied")}
        if w.kind.onLand {
            guard w.plot.corners.allSatisfy({land.depth($0)<0.28 && abs(land.h($0)-w.origin.y)<5}) else{throw Violation("harborDry")}
            if w.kind == .railGantry {
                guard let hit=railSiding(near:w.center),hit.dist<39,abs(dot(hit.tangent,w.axis))>0.95 else{throw Violation("railSiding")}
            }
        }else if w.kind.offshore {
            let depth:Float=w.kind == .netFarm ? 2.2:0.4
            guard (w.plot.corners+[w.center]).allSatisfy({ShippingLane.water($0,land)>=depth}) else{throw Violation("shallowChannel")}
        }else{
            let at=w.origin.plane
            guard land.depth(at)<0.38,abs(land.h(at)-land.surface(w.edge))<6.4,
                  ShippingLane.water(w.edge,land)>0.52 else{throw Violation("shoreNeeded")}
            if w.kind == .oceanTerminal {
                guard !h.has(.oceanTerminal,at:w.port) else{throw Violation("oneMarshalling")}
                try w.verifyDeepWater(land)
            }else if let hull=w.kind.hull {
                guard ShippingLane.sounding(w.start,w.axis,hull:hull,land:land)>=hull.minimumDepth else{throw Violation("shallowChannel")}
            }
        }
        for s in h.services {
            let line=s.course.points
            for i in 1..<line.count where w.plot.touches(line[i-1],line[i],margin:s.hull.beam*0.5+1.1){throw Violation("channelBlocked")}
            for p in [line.first!,line.last!] where w.plot.distanceToBoundary(p)<s.hull.length*0.52 {throw Violation("channelSpace")}
        }
        return .platform(w,add:true,gate:try marineGate(w))
    }

    func removeQuay(_ w:Wharf)->HarborWork {
        let last=w.kind.hull?.freight==true && !town.waterfront.parts.contains{$0.id != w.id && $0.port==w.port && $0.kind.hull?.freight==true}
        let gate=last ? town.gateways?.first{$0.quayManaged==true && $0.terminal==w.port}:nil
        return .platform(w,add:false,gate:gate)
    }
    func railSiding(near p:V2)->Hit? {
        Plan(roads:plan.roads.filter{$0.section.kind == .rail},nextID:plan.nextID).nearest(p,limit:85)
    }

    /// Place a real-size, level quay on the first dry/wet boundary. Rotation
    /// is a local correction to the sampled offshore normal, in degrees.
    func wharf(at p:V2,kind:WharfKind,port:Int,bearing:Float,automatic:Bool)->Wharf {
        let h=town.waterfront,offset=bearing * .pi/180
        let dock=town.lots.first{$0.id==port}
        var axis=V2(1,0),origin=p
        if automatic,let dock {
            axis=kind.onLand ? dock.tangent:unit(p-dock.center)
            if length_squared(axis)<0.5 {axis=V2(1,0)}
        }
        if !kind.onLand && !kind.offshore && automatic {
            var score=Float.infinity
            for i in 0..<32 {
                let a=Float(i)*Float.pi/16,d=V2(cos(a),sin(a))
                let behind=p-d*21,front=p+d*27
                let cost=land.h(front)-land.h(behind)-min(8,land.depth(front))*2+min(8,land.depth(behind))*3
                if cost<score {score=cost;axis=d}
            }
        }
        axis=axis*cos(offset)+perp(axis)*sin(offset)
        if kind == .railGantry,let r=railSiding(near:p),automatic {
            axis=r.tangent
            let side:Float=dot(perp(axis),p-r.point.plane)>0 ? 1:-1
            origin=r.point.plane+perp(axis)*side*22
        }
        if kind.onLand || kind.offshore {
            origin-=axis*kind.size.x*0.5
        }else if automatic {
            var best=Float.infinity
            for j in -32...32 {
                let here=p+axis*Float(j*2)
                if land.depth(here)>0.21 || land.depth(here+axis*4)<0.18 {continue}
                let score=abs(Float(j))
                if score<best {best=score;origin=here-axis*2.2}
            }
        }
        let edge=origin+axis*kind.size.x
        let level:Float=kind == .oceanTerminal ? land.surface(edge)+5.7:kind.onLand ? land.h(p)+0.2:max(kind.offshore ? -999:land.h(origin)+0.14,land.surface(edge)+(kind == .netFarm ? 0.29:1.62))
        return Wharf(id:h.serial,port:port,kind:kind,origin:xyz(origin,level),axis:axis,stock:kind == .netFarm ? 76:0)
    }

    func routeShip(from w:Wharf,via:[V2],net:Network,slot:Int=0)throws->HarborWork {
        guard let hull=w.kind.hull else{throw Violation("pickBerth")}
        guard (0..<w.slots).contains(slot) else{throw Violation("pickBerth")}
        let h=town.waterfront,old=h.services.first{$0.berth==w.id && $0.bay==slot}
        var course=try ShippingLane(start:w.start(slot),direction:w.axis,via:via,hull:hull)
        try course.survey(hull,land:land,net:net,harbor:h,berth:w.id)
        guard course.valid else{throw Violation("invalidRoute")}
        var s=Sailing(id:old?.id ?? h.serial,berth:w.id,hull:hull,course:course,level:land.surface(w.start(slot)))
        if w.slots>1 {s.socket=slot;s.interval=88;s.apron=1}
        return .line(old,s)
    }

    /// Parallel departures are a single undoable purchase. Existing manual
    /// services are left in place. One obstructed channel cancels the batch.
    func directServices(_ w:Wharf,net:Network)throws->HarborWork {
        guard w.kind == .oceanTerminal else{throw Violation("pickBerth")}
        var proposed=self,newShips=[Sailing]()
        for bay in 0..<w.slots {
            if town.waterfront.services.contains(where:{$0.berth==w.id && $0.bay==bay}){continue}
            let far=w.start(bay)+w.axis*HarborWork.directLength
            let work=try proposed.routeShip(from:w,via:[far],net:net,slot:bay)
            guard case let .line(nil,s?)=work else{throw Violation("pickBerth")}
            try work.apply(to:&proposed.town,reverse:false)
            newShips.append(s)
        }
        guard !newShips.isEmpty else{throw Violation("berthBusy")}
        return .group(newShips)
    }

    func bridgeWork(at p:V2,design:SpanDesign,radius:Float,net:Network)throws->HarborWork {
        guard let hit=net.nearest(p,limit:50),let r=plan.roads.first(where:{$0.id==hit.road}),
              ShippingLane.water(hit.point.plane,land)>0.55 else{throw Violation("marinePickBridge")}
        let b=try OpeningBridge(r,design:design,at:hit,radius:radius,net:net)
        return .span(town.waterfront.span(b.id),b)
    }

    /// A road alteration can change piers or the location of the opening.
    /// Re-survey only at topology changes, never during per-frame navigation.
    mutating func surveyPorts(_ net:Network)throws {
        guard var h=town.harbor,!h.empty else{return}
        for b in h.bridges {
            guard let r=plan.roads.first(where:{$0.id==b.id}),b.fits(r) else{throw Violation("spanTooShort")}
        }
        for w in h.parts {
            guard !w.plot.obstructed(by:net) else{throw Violation("plotOccupied")}
            if w.kind == .railGantry,railSiding(near:w.center)==nil {throw Violation("railSiding")}
        }
        for i in h.services.indices {
            let s=h.services[i]
            var route=s.course
            do {try route.survey(s.hull,land:land,net:net,harbor:h,berth:s.berth)}
            catch let issue as Violation where issue.description=="shallowChannel" {
                route=s.course;route.blocked = .shallowChannel
            }
            h.services[i].course=route
        }
        town.harbor=h
        try town.validatePortLinks()
    }
}
