import Foundation
import simd
import FelicityContracts

/// The same map edge is used by terrestrial gateways and passenger tracks.
/// Stop six metres inside the survey so the last point can be selected.
enum RegionalApproach {
    static let edge=WorldScale.half-6
    static func limit(_ point:V2,_ heading:V2)->V2 {
        let direction=unit(heading)
        var metres=Float.infinity
        for i in 0...1 where abs(direction[i])>0.0001 {
            let bound=direction[i]>0 ? edge:-edge
            metres=min(metres,max(0,(bound-point[i])/direction[i]))
        }
        guard metres.isFinite else{return point}
        return simd_clamp(point+direction*metres,V2(repeating:-edge),V2(repeating:edge))
    }
    static func toEdge(_ p:V2)->Bool {simd_reduce_max(abs(p))>=edge-0.25}
    static func outward(_ p:V2)->V2 {
        abs(p.x)>abs(p.y) ? V2(p.x>0 ? 1:-1,0):V2(0,p.y>0 ? 1:-1)
    }
    static func survey(_ control:[V2],step:Float=18)->[V2] {
        var path=[control[0]]
        for (a,b) in zip(control,control.dropFirst()) {
            let count=max(1,Int(ceil(distance(a,b)/step)))
            for k in 1...count {path.append(k==count ? b:lerp(a,b,Float(k)/Float(count)))}
        }
        return path
    }
    /// Prefer a continuation out of the built-up area. The local tangent
    /// prevents hooks at skewed or rotated settlement edges.
    static func road(to plan:Plan,local:Set<Int>,start:V2,land:Land,preferred:Int?)->(end:V2,height:Float?,heading:V2) {
        var best=Float.infinity,winner:(V2,Float?,V2)?
        var center=V2.zero,count:Float=0
        for r in plan.roads where local.contains(r.id) && r.connector==nil {
            center+=r.path[0].plane+r.path.last!.plane;count+=2
        }
        if count>0 {center/=count}
        for r in plan.roads where local.contains(r.id) && r.connector==nil {
            for tail in [true,false] {
                let p=tail ? r.path.last!:r.path[0]
                let q=tail ? r.path[r.path.count-2]:r.path[1]
                let direction=r.ring ? perp(unit((p-q).plane)):unit((p-q).plane)
                let target=limit(p.plane,direction),run=distance(target,p.plane)
                if run<1 {continue}
                let placement=dot(p.plane-center,direction)
                let facing=dot(unit(p.plane-center),direction)
                var rank=run*0.03-placement*0.9-facing*500+(r.section.kind == .street ? 240:0)
                rank += (tail ? 100:0) - (preferred==r.id ? 5000:0)
                if run<120 || abs(land.h(p.plane)-p.y)>4 || land.depth(p.plane)>0.5 {rank+=50_000}
                if r.ring || r.section.way != .both {rank+=60_000}
                if rank>=best {continue}
                // An existing through road at this terminal already fills
                // the continuation. Join the far end of that road instead.
                if plan.roads.contains(where:{candidate in
                    guard candidate.id != r.id else{return false}
                    for end in [true,false] {
                        let t=end ? candidate.path.last!:candidate.path[0]
                        let v=end ? candidate.path[candidate.path.count-2]:candidate.path[1]
                        if distance_squared(p,t)<0.1 && dot(unit((v-t).plane),direction)>0.90 {return true}
                    }
                    return false
                }) {continue}
                best=rank;winner=(p.plane,p.y,direction)
            }
        }
        if let winner {return winner}
        // Closed loops and continuations can occupy both tangents. A lateral
        // entrance anchored at the actual deck is preferable to an isolated road.
        if let r=plan.roads.first(where:{local.contains($0.id) && $0.connector==nil}) {
            let i=r.path.count/2,p=r.path[i],normal=perp(unit((p-r.path[i-1]).plane))
            return (p.plane,p.y,dot(normal,p.plane)>0 ? -normal:normal)
        }
        // A blank map still has a usable interchange approach in view of its
        // start. Sample for a dry, low-gradient landing on islands and ridges.
        for d:Float in [164,240,345,85,550,780,1100] {
            for i in 0..<24 {
                let angle=Float(i)*Float.pi/12
                let u=V2(-cos(angle),sin(angle)),p=start+u*d
                guard simd_reduce_max(abs(p))<edge-180 else{continue}
                let h=land.h(p)
                let wet=max(0,land.depth(p))
                var score=wet*55+d*0.047+abs(land.h(p+u*70)-h)*2+abs(land.h(p-u*40)-h)
                for k:Float in [125,375,900,1900] {
                    let q=p+u*k
                    if LandDistance.toEdge(q)>0 {score+=min(30,land.depth(q))+abs(land.h(q)-h)*0.08}
                }
                if score<best {best=score;winner=(p,nil,u)}
            }
        }
        return winner ?? (.zero,nil,V2(-1,0))
    }
}
private enum LandDistance {
    static func toEdge(_ p:V2)->Float {WorldScale.half-simd_reduce_max(abs(p))}
}
extension Road {
    static let civicStreetGroup=399_998
    var regionMaintained:Bool {(399_999...400_047).contains(group)}
    private var borderCandidate:Bool {!ring && connector==nil && section.canServeBorder}
    fileprivate var boundaryEnd:Bool? {
        guard borderCandidate else{return nil}
        if let gateEnd {return gateEnd}
        if RegionalApproach.toEdge(path[0].plane) {return false}
        if RegionalApproach.toEdge(path.last!.plane) {return true}
        return nil
    }
    // Upgrading inside the reserve can split it across several roads.
    // Every piece stays protected, but only the outer one is a gateway.
    var gateEnd:Bool? {
        if isGate(tail:false) {return false}
        if isGate(tail:true) {return true}
        return nil
    }
    func isGate(tail:Bool)->Bool {
        guard let border,(tail ? border.tail:border.head)>0,let p=tail ? path.last:path.first else{return false}
        return RegionalApproach.toEdge(p.plane)
    }
    mutating func protectBorder(head:Bool=true){
        let length=Chainage(path).length
        var reserve=border ?? BorderReserve()
        if head {reserve.head=min(96,max(0,length-reserve.tail))}
        else {reserve.tail=min(96,max(0,length-reserve.head))}
        border=reserve
    }
}
extension Plan {
    /// Rank the connected road networks by served lots, then local streets.
    /// Use real turning links so a bridge or rail crossing cannot join islands.
    private func settlement(_ network:Network,preferred:Int?,lots:[Lot])->Set<Int> {
        let drive=roads.filter{$0.section.canServeBorder}
        let ids=Set(drive.map(\.id))
        var edges=[Int:Set<Int>]()
        for node in network.junctions {
            for link in node.links {
                let a=link.from.road,b=link.to.road
                guard a != b,ids.contains(a),ids.contains(b) else{continue}
                edges[a,default:[]].insert(b);edges[b,default:[]].insert(a)
            }
        }
        var demand=[Int:Int]()
        for lot in lots {demand[lot.road,default:0]+=1}
        var visited=Set<Int>(),best=Set<Int>(),weight=(0,0,0)
        let streets=Set(drive.filter{!$0.regionMaintained && $0.boundaryEnd==nil && $0.connector==nil}.map(\.id))
        for road in drive where !visited.contains(road.id) {
            var queue=[road.id],group=Set<Int>(),served=0
            while let id=queue.popLast() {
                guard visited.insert(id).inserted else{continue}
                group.insert(id);served+=demand[id,default:0]
                if let neighbors=edges[id] {queue.append(contentsOf:neighbors)}
            }
            let rank=(served,group.intersection(streets).count,group.contains(preferred ?? 0) ? 1:0)
            if rank>weight {weight=rank;best=group}
        }
        return best
    }

    /// Reuse an isolated border stub by joining its inner end to a street.
    /// Do not run the join back over the street or through a steep vertical step.
    private func gap(from gate:Road,to local:Set<Int>)->(V3,V3)? {
        guard let far=gate.gateEnd else{return nil}
        let a=far ? gate.path[0]:gate.path.last!
        let back=unit(((far ? gate.path[1]:gate.path[gate.path.count-2])-a).plane)
        var best=Float.infinity,winner:(V3,V3)?
        for r in roads where local.contains(r.id) && !r.ring && r.connector==nil {
            for end in [false,true] {
                let b=end ? r.path.last!:r.path[0]
                let separation=distance(a.plane,b.plane)
                guard separation<best,separation>1,abs(a.y-b.y)<separation*0.12 else{continue}
                let heading=unit((b-a).plane)
                let ahead=unit(((end ? r.path[r.path.count-2]:r.path[1])-b).plane)
                guard dot(heading,back)<0.87,dot(heading,ahead) > -0.87 else{continue}
                best=separation;winner=(a,b)
            }
        }
        return winner
    }

    private mutating func firstApproach(land:Land,start:V2,preferred:Int?,lots:[Lot])throws->(road:Int,network:Network) {
        let existing=try Network(self,land:land)
        let local=settlement(existing,preferred:preferred,lots:lots)
        // Prefer an existing reserve. Do not lock every other player road that
        // happens to approach the edge when a valid connection already exists.
        let candidates=roads.indices.filter{roads[$0].boundaryEnd != nil}
        let connected=candidates.filter{local.isEmpty || local.contains(roads[$0].id)}
        let pool=connected.isEmpty ? candidates:connected
        let index=pool.first{roads[$0].gateEnd != nil} ?? pool.first
        if let index,let far=roads[index].boundaryEnd {
            if roads[index].gateEnd==nil {roads[index].protectBorder(head:!far)}
            if !connected.isEmpty {return (roads[index].id,existing)}
        }
        if let index,let (a,b)=gap(from:roads[index],to:local) {
            var joined=self
            try joined.addApproach(a.plane,b.plane,from:a.y,to:b.y,land:land)
            let net=try Network(joined,land:land)
            let id=roads[index].id
            if joined.settlement(net,preferred:preferred,lots:lots).contains(id) {
                self=joined
                return (id,net)
            }
        }
        let connection=RegionalApproach.road(to:self,local:local,start:start,land:land,preferred:preferred)
        let outside=RegionalApproach.limit(connection.end,connection.heading)
        let id=nextID
        try addApproach(outside,connection.end,from:nil,to:connection.height,land:land)
        let net=try Network(self,land:land)
        guard local.isEmpty || settlement(net,preferred:preferred,lots:lots).contains(id) else{throw Violation("invalidRoute")}
        return (id,net)
    }
    /// An edge road and an in-town dead end do not form an intercity route.
    /// Continue the main corridor to a different side, keeping authored ramps
    /// and any existing two-ended alignment. Use the lane graph, not just
    /// shared coordinates, to verify the actual movements in both directions.
    mutating func regionalAccess(land:Land,start:V2,preferred:Int?=nil,lots:[Lot]=[])throws->(road:Int,network:Network,graph:StreetGraph) {
        let primary=try firstApproach(land:land,start:start,preferred:preferred,lots:lots)
        guard let first=roads.first(where:{$0.id==primary.road}),let tail=first.gateEnd else{throw Violation("invalidRoute")}
        let edge=(tail ? first.path.last!:first.path[0]).plane
        let forward = -RegionalApproach.outward(edge)
        var graph=StreetGraph(self,primary.network)
        let component=graph.component[first.id]
        if graph.hasThroughRoad(in:component) {return (primary.road,primary.network,graph)}
        let corridor=roads.filter{$0.section.canServeBorder && !$0.ring && $0.connector==nil && graph.component[$0.id]==component}
        // A single imported line can span the whole survey. Gate identity
        // includes the end, even when the two ends have the same road ID.
        for r in corridor {
            for end in [false,true] where !r.isGate(tail:end) {
                let p=(end ? r.path.last!:r.path[0]).plane
                guard RegionalApproach.toEdge(p),RegionalApproach.outward(p) != -forward,
                      let base=graph.first[r.id],let i=roads.firstIndex(where:{$0.id==r.id}) else{continue}
                roads[i].protectBorder(head:!end)
                if roads[i].isGate(tail:end) {
                    graph.roadGates.insert(base+(end ? r.path.count-1:0))
                    if graph.hasThroughRoad(in:component) {return (primary.road,primary.network,graph)}
                }
            }
        }
        // Rank free terminals facing away from the first gate. On a blank
        // map the best candidate is the inner end of the starter road.
        var options=[(score:Float,anchor:V3,exit:V2)]()
        for r in corridor {
            for end in [false,true] {
                let p=end ? r.path.last!:r.path[0]
                if RegionalApproach.toEdge(p.plane) {continue}
                let q=end ? r.path[r.path.count-2]:r.path[1]
                let tangent=unit((p-q).plane)
                let facing=dot(tangent,forward)
                if facing < -0.2 {continue}
                let outer=RegionalApproach.limit(p.plane,tangent)
                if RegionalApproach.outward(outer) == -forward || distance(outer,p.plane)<120 {continue}
                let score=dot(p.plane-start,forward)+facing*4200+(r.id==preferred ? 1200:0)
                    - (r.section.way == .both ? 0:35_000) - (r.section.kind == .slip ? 35_000:0)
                    - (abs(land.h(p.plane)-p.y)>4 ? 1800:0)
                options.append((score,p,outer))
            }
        }
        options.sort{$0.score>$1.score}
        var attempts=0
        for option in options {
            let p=option.anchor,heading=unit(option.exit-p.plane)
            if corridor.contains(where:{r in
                for end in [false,true] {
                    let q=end ? r.path.last!:r.path[0]
                    if distance_squared(p,q)>0.1 {continue}
                    let neighbor=end ? r.path[r.path.count-2]:r.path[1]
                    if dot(heading,unit((neighbor-q).plane))>0.90 {return true}
                }
                return false
            }) {continue}
            attempts+=1
            var trial=self
            try trial.addApproach(option.exit,p.plane,from:nil,to:p.y,land:land)
            let net=try Network(trial,land:land)
            let streets=StreetGraph(trial,net)
            if streets.hasThroughRoad(in:streets.component[first.id]) {
                self=trial
                return (primary.road,net,streets)
            }
            if attempts>=3 {break}
        }
        // A direction-restricted import or a closed network may have no
        // free terminal. Join a new two-way axis at an existing road sample
        // without opening a forbidden turn or changing the original lanes.
        let inner=tail ? first.path[0]:first.path.last!
        let neighbor=tail ? first.path[1]:first.path[first.path.count-2]
        let lateral=perp(unit((inner-neighbor).plane))
        for direction in [lateral,unit(lateral+forward*0.68)] {
            var trial=self
            let a=RegionalApproach.limit(inner.plane,direction),b=RegionalApproach.limit(inner.plane,-direction)
            guard min(distance(a,inner.plane),distance(b,inner.plane))>100 else{continue}
            try trial.addApproach(a,inner.plane,from:nil,to:inner.y,land:land)
            try trial.addApproach(b,inner.plane,from:nil,to:inner.y,land:land)
            let net=try Network(trial,land:land)
            let streets=StreetGraph(trial,net)
            if streets.hasThroughRoad(in:streets.component[first.id]) {
                self=trial
                return (primary.road,net,streets)
            }
        }
        throw Violation("invalidRoute")
    }
    mutating func ensureApproach(land:Land,start:V2,preferred:Int?=nil)throws->Int {
        try regionalAccess(land:land,start:start,preferred:preferred).road
    }
    mutating func addApproach(_ a:V2,_ b:V2,from:Float?,to:Float?,land:Land)throws {
        let line=RegionalApproach.survey([a,b])
        var section=Section.preset(.freeway)
        section.walk=false;section.trees=false;section.lamps=false
        section.stacking = .independent;section.crossDesign = .crossStraight
        for lane in 0..<section.lanes {section.configure(lane,LaneControl(limit:100))}
        var approach=Road(id:nextID,path:Alignment.grade(line,section,land,from:from,to:to),section:section,group:399_999)
        approach.surveyWorks(land)
        if from==nil {approach.protectBorder()}
        roads.append(approach);nextID+=1
        try validate()
    }
    func gatesWithBoundary(_ original:[OutsideLink],priorNextID:Int?=nil)->[OutsideLink] {
        // A missing reference in the archive may have the very same ID as
        // the newly built highway. Its flags do not belong to the new road.
        let valid=Set(roads.filter{$0.id<(priorNextID ?? nextID) && $0.section.canServeBorder && ($0.border==nil || $0.gateEnd != nil)}.map(\.id))
        let borders=Dictionary(uniqueKeysWithValues:roads.compactMap{r -> (Int,Bool)? in
            guard let far=r.gateEnd else{return nil}
            return (r.id,far)
        })
        let both=Set(roads.filter{$0.isGate(tail:true) && $0.isGate(tail:false)}.map(\.id))
        var seen=Set<Int>()
        var result=original.compactMap{link->OutsideLink? in
            guard link.mode == .highwayGate else{return link}
            guard valid.contains(link.road) else{return nil}
            guard let end=borders[link.road] else{return link}
            var gate=link
            if !both.contains(gate.road) {gate.far=end}
            return seen.insert(2*gate.road+(gate.far ? 1:0)).inserted ? gate:nil
        }
        var used=Set(original.map(\.id))
        var next=(used.max() ?? 0)+1
        for r in roads where borders[r.id] != nil {
            for far in [false,true] where r.isGate(tail:far) && !seen.contains(2*r.id+(far ? 1:0)) {
                if next>1_000_000_000 {next=1}
                while used.contains(next) {next+=1}
                let id=next
                used.insert(id);next+=1
                let corridor=[r.path[0].plane,r.path.last!.plane]
                let directions=(0..<r.section.count).filter{r.section.role($0) == .drive}.map{r.section.sign($0)}
                result.append(OutsideLink(id:id,mode:.highwayGate,road:r.id,far:far,
                                          corridor:far ? Array(corridor.reversed()):corridor,
                                          inbound:directions.contains(far ? -1:1),
                                          export:directions.contains(far ? 1:-1)))
            }
        }
        return result
    }
}
extension StreetGraph {
    func hasThroughRoad(in group:Int?)->Bool {
        let ends=roadGates.filter{component[nodes[$0].road]==group}.sorted()
        for (i,from) in ends.enumerated() {
            for to in ends.dropFirst(i+1) {
                if RegionalApproach.outward(nodes[from].xyz.plane)==RegionalApproach.outward(nodes[to].xyz.plane) {continue}
                if route(from,to) != nil && route(to,from) != nil {return true}
            }
        }
        return false
    }
}
extension City {
    /// Use at player entry points. Raw construction canvases and unit-test
    /// fixtures can remain empty until the player starts a city.
    @discardableResult mutating func provideRegionalRoad()throws->Network {
        try prepareHighways().network
    }
    mutating func prepareHighways(founding:Bool=false)throws->(network:Network,graph:StreetGraph) {
        let prior=plan,priorNextID=plan.nextID
        var access:(network:Network,graph:StreetGraph)
        // A game with an established stream can be saved halfway through
        // rebuilding a corridor. Keep its border terminals and wait for a
        // legal route instead of constructing a shortcut on reload.
        if traffic.regional != nil,plan.roads.reduce(0,{n,r in
            n+(r.isGate(tail:false) ? 1:0)+(r.isGate(tail:true) ? 1:0)
        })>=2 {
            let network=try Network(plan,land:land)
            access=(network,StreetGraph(plan,network))
        }else{
            let fresh=try plan.regionalAccess(land:land,start:rig.camera.focus.plane,lots:town.lots)
            access=(fresh.network,fresh.graph)
        }
        if founding {
            try Task.checkCancellation()
            var routes=Set<Int>()
            for m in traffic.running {routes.formUnion(m.alignment)}
            for m in traffic.departures ?? [] {routes.formUnion(m.alignment)}
            access=try plan.foundGovernment(near:rig.camera.focus.plane,in:&town,land:land,
                                            network:access.network,streets:access.graph,preserving:routes)
        }
        town.gateways=plan.gatesWithBoundary(town.gateways ?? [],priorNextID:priorNextID)
        guard OutsideLink.withinCapacity(town.gateways) else{throw Violation("capacity")}
        town.networkUpkeep=plan.upkeep
        if prior != plan {town.exchange.invalidatePaths()}
        if priorNextID != plan.nextID,traffic.reservedCount>0 {
            // Appending a road can renumber dense indices even on the
            // opposite side of town. Keep unaffected emergency runs and
            // scheduled departures, refitting only the changed approaches.
            let previous=StreetGraph(prior,try Network(prior,land:land))
            var changed=access.graph.displacedRoutes(since:previous)
            traffic.joinDepartures()
            traffic.rebind(from:previous.lanes,to:access.graph.lanes)
            traffic.reconcileClocks(access.graph.lanes)
            traffic.queues=nil
            // Lane remapping uses a negative index to signal that a
            // movement disappeared. Never persist that temporary marker.
            for m in traffic.running {
                guard let guide=m.guide else{continue}
                if guide.gates.contains(where:{$0.junction<0}) ||
                    guide.segments.contains(where:{$0.entry<0 || $0.exit<0}) {changed.insert(m.road)}
            }
            if !changed.isEmpty {
                traffic.revalidate(access.graph,town,roads:changed,land:land,refit:changed,preserveStaging:true)
            }
            traffic.separateDepartures()
        }
        traffic.primeHighways(access.graph,town:town)
        return (access.network,access.graph)
    }
    static func playable(sample:Bool,sandbox:Bool=false)throws->City {
        try startingLayout(sample:sample,sandbox:sandbox).city
    }
    static func startingLayout(sample:Bool,sandbox:Bool=false)throws->CityGenerator.Prepared {
        if sample {return try roadSample(sandbox:sandbox)}
        guard let valley=try MapCatalogue.bundled().first(where:{$0.id=="org.felicity.valley"}) else{throw Violation("invalidSurvey")}
        return try CityGenerator.startSurvey(SurveySheet(valley),sandbox:sandbox,backdrop:nil,seedTraffic:true)
    }
    private static func roadSample(sandbox:Bool)throws->CityGenerator.Prepared {
        var city=try start(sample:true)
        if sandbox {city.town=Town(sandbox:true)}
        let links=try city.prepareNewCity()
        return .init(city:city,network:links.network,graph:links.graph)
    }
}
