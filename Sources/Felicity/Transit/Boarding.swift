import Foundation
import simd
import FelicityContracts

extension TransitKind {
    var usesStopPost:Bool {self == .bus || self == .brt || self == .trolley || self == .coach}
}
extension Section {
    /// Select a curbside service lane where possible. Neither a cycle path
    /// nor a lane that can change direction provides a permanent bus berth.
    func busLane(_ direction:Int,mode:TransitKind = .bus)->Int? {
        if mode == .brt {return brtBerth(direction)?.index}
        guard kind != .freeway,kind != .rail,kind != .slip else{return nil}
        let slots=(0..<count).filter{sign($0)==direction && !reversible($0)}
        let order=direction>0 ? Array(slots.reversed()):slots
        guard let index=order.first(where:{role($0) == .bus || role($0) == .drive}),
              widthOfLane(index)>=2.84 else{return nil}
        if custom {
            let rim=offset(index)*Float(direction)+widthOfLane(index)*0.5
            let outward=layout.filter{$0.center*Float(direction)>rim}.sorted{$0.center*Float(direction)<$1.center*Float(direction)}
            for piece in outward {
                switch piece.strip.kind {
                case .sidewalk,.parking,.green,.shoulder:return index
                case .nonMotor:continue
                default:return nil
                }
            }
        }
        return index
    }

    func boardingStrip(_ index:Int,_ direction:Int)->StripRange? {
        let sign=Float(direction)
        let rim=offset(index)*sign+widthOfLane(index)*0.5
        return layout.filter{$0.center*sign>rim && $0.strip.kind != .nonMotor}
            .min{sign*$0.center<sign*$1.center}
    }

    func berthShift(_ index:Int,_ direction:Int,mode:TransitKind)->Float {
        let side:Float=mode == .brt && brtBerth(direction)?.left==true ? -1:1
        let apron:Float=custom ? 0:verge
        // 1.24 m half-body plus door travel and a narrow gap to the platform.
        return side*Float(direction)*clamp(widthOfLane(index)/2+apron-1.46,0,1.15)
    }
}
struct BusCall:Codable,Sendable,Equatable {
    var road:Int
    var station:Float
    var forward:Int
    var problem:StopIssue?
    var entrances:[TransitEntrance]?
    var valid:Bool {(entrances?.count ?? 0)<=2 && (entrances?.allSatisfy(\.valid) ?? true) && road>0 && road<1_000_000_000 && (0...250000).contains(station) && (forward==1 || forward == -1)}
    func berth(_ graph:StreetGraph,reversing:Bool,mode:TransitKind = .bus)->(node:Int,at:LanePosition)? {
        let dir=reversing ? -forward:forward
        guard problem==nil,let s=graph.styles[road],let index=s.busLane(dir,mode:mode),let start=graph.first[road],
            let count=graph.size[road],count>=2,station>=0,station<=graph.lanes.station[start+count-1]+0.16 else{return nil}
        var l=start,r=start+count-1
        while r-l>1 {
            let mid=(l+r)/2
            if graph.lanes.station[mid]<station {l=mid}else{r=mid}
        }
        let key=abs(graph.lanes.station[l]-station)<abs(graph.lanes.station[r]-station) ? l:r
        guard let corridor=graph.lanes.byRoad[road]?.first(where:{k in
            let run=graph.lanes.runs[k]
            let m=run.unwrap(station)
            return m>=run.lo-0.15 && m<=run.hi+0.15
        }) else{return nil}
        let run=graph.lanes.runs[corridor]
        guard let lane=run.lanes.first(where:{i in
            let slot=graph.lanes.lanes[i]
            return slot.number==index && slot.sign==dir && slot.allowed.allows(mode.permission)
        }) else{return nil}
        let shift=s.berthShift(index,dir,mode:mode)
        return (key,LanePosition(lane:lane,station:clamp(run.unwrap(station),run.lo,run.hi),berthShift:shift))
    }
}
struct StopPost:Sendable {
    struct Service:Sendable {var line,ordinal,paint:Int;var inbound=false}
    var road,side:Int
    var origin:V3
    var front:V2
    var canopy:Bool
    var services:[Service]
    var rapid:RapidPlatform?
    var grade:Float=0
    var coverScale:Float=1
    var island:Float?
}
struct BusPlatforms {
    struct Survey {
        let road:Road
        let axis:Chainage
        let progress:[Float]
        let offset:SectionBlend
        let limits:[ClosedRange<Float>]
        init?(_ r:Road,_ net:Network) {
            guard r.section.hasBRT || r.section.busLane(1) != nil || r.section.busLane(-1) != nil else{return nil}
            road=r
            let path=net.fitted(r),nodes=(net.byRoad[r.id] ?? []).map{net.junctions[$0]}
            let chain=Chainage(path)
            axis=chain
            var m:[Float]=[0]
            for i in 1..<path.count {m.append(m[i-1]+distance(path[i],path[i-1]))}
            progress=m
            offset=SectionBlend(r,nodes,station:chain.stations,physical:path)
            var avoid=[ClosedRange<Float>]()
            for n in nodes where !n.continuous {
                guard let a=n.arms.first(where:{$0.road==r.id}) else{continue}
                let i=clamp(Int(a.pos),0,path.count-2)
                let at=chain.station(i,clamp(a.pos-Float(i),0,1))
                // A long taper on a different arm (e.g. the outward highway)
                // does not occupy platform space on this road.
                let padding=n.arms.compactMap{$0.road==r.id ? $0.mouth?.reach:nil}.max() ?? n.span
                let radius:Float=n.ramp ? 29:padding+11
                avoid.append((at-radius)...(at+radius))
            }
            for b in r.openings ?? [] {avoid.append((b.station-b.width/2-10)...(b.station+b.width/2+10))}
            limits=avoid
        }
        func position(_ call:BusCall)->Float {
            var a=0,b=progress.count-1
            while b>a+1 {
                let k=(a+b)/2
                if progress[k]<call.station {a=k}else{b=k}
            }
            let t=clamp((call.station-progress[a])/max(progress[b]-progress[a],0.001),0,1)
            return axis.station(a,t)
        }
        func clear(_ m:Float,rapid:Bool)->Bool {
            let extra:Float=rapid ? 15:0
            guard min(m,axis.length-m)>=9+extra,!limits.contains(where:{m>=$0.lowerBound-extra && m<=$0.upperBound+extra}),
                  offset.sample(m)?.shift.active != true else{return false}
            let k=axis.index(m),type=road.span(at:k)
            if !rapid {return type==nil}
            if type == .tunnel {return false}
            let a=axis.point(m-16),b=axis.point(m+16)
            if abs(a.y-b.y)>1.24 || distance((a.plane+b.plane)*0.5,axis.point(m).plane)>0.7 {return false}
            return (-4...4).allSatisfy{i in
                let at=m+Float(i)*4
                return road.span(at:axis.index(at))==type && offset.sample(at)?.shift.active != true
            }
        }
        func snap(_ xy:V2,travel:V2,mode:TransitKind = .bus,network:Network?=nil)->(BusCall,V2)? {
            let rules=road.section
            let ideal=axis.closest(xy)
            let heading=dot(axis.tangent(ideal),travel)>=0 ? 1:-1
            let rapid=mode == .brt
            let forward=rules.busLane(heading,mode:mode) != nil ? heading:-heading
            let reach:Float=rapid ? 25:10
            guard rules.busLane(forward,mode:mode) != nil,axis.length>=reach*2+3 else{return nil}
            var choices=[clamp(ideal,reach,axis.length-reach)]
            for range in limits where ideal>=range.lowerBound-reach && ideal<=range.upperBound+reach {
                let gap:Float=rapid ? 15.5:0.5
                choices.append(range.lowerBound-gap);choices.append(range.upperBound+gap)
            }
            if rapid {for d:Float in [6,12,18,24,30,36,42] {choices.append(ideal-d);choices.append(ideal+d)}}
            for m in choices.sorted(by:{abs($0-ideal)<abs($1-ideal)}) {
                let k=axis.index(m)
                if !clear(m,rapid:rapid) {continue}
                let point=axis.point(m)
                let station=mixF(progress[k],progress[k+1],axis.position(m)-Float(k))
                if distance_squared(xy,point.plane)<=46*46 {
                    if rapid,let network,!hasLanding(m,forward:forward,network:network) {continue}
                    return (.init(road:road.id,station:station,forward:forward),point.plane)
                }
            }
            return nil
        }
        func post(_ m:Float,dir:Int,line:Line,number:Int)->StopPost? {
            post(m,dir:dir,mode:line.mode,code:ServiceCode(line:line.id,ordinal:number,paint:line.paint))
        }
        func post(_ m:Float,dir:Int,mode:TransitKind,code:ServiceCode)->StopPost? {
            let s=road.section
            let rapid=mode == .brt
            guard let lane=s.busLane(dir,mode:mode),clear(m,rapid:rapid) else{return nil}
            let sign=Float(dir)
            let tangent=axis.tangent(m)*sign,right=perp(tangent)
            let slope=(axis.point(m+5).y-axis.point(m-5).y)*0.1*sign
            if rapid,let berth=s.brtBerth(dir) {
                let side=berth.left ? -sign:sign
                let rim=s.offset(lane)+side*s.widthOfLane(lane)*0.5
                let px=offset.sample(m)?.offset(rim) ?? rim
                let point=axis.point(m)+xyz(axis.normal(m)*px,0.19)
                var platform=RapidPlatform(raised:road.span(at:axis.index(m)) == .bridge,left:berth.left,
                           width:berth.platform.strip.width,reach:s.half-px*side)
                platform.shared=s.brtBerth(-dir).map{abs($0.platform.center-berth.platform.center)<0.05} ?? false
                platform.overpass=platform.raised && (berth.left || s.layout.contains{
                    $0.strip.kind.active && ($0.center-berth.platform.center)*side>0
                })
                return StopPost(road:road.id,side:dir,origin:point,front:tangent,canopy:true,services:[code],
                                rapid:platform,grade:slope)
            }
            let rim=s.offset(lane)*sign+s.widthOfLane(lane)*0.5
            var inset:Float=0.54,room:Float=0,island:Float?
            if s.custom {
                // Extend the waiting area over the reserved parking bay or
                // paved shoulder. Keep the cycle route continuous behind it.
                if let refuge=s.boardingStrip(lane,dir) {
                    if refuge.strip.kind != .sidewalk {island=refuge.center}
                    inset=refuge.center*sign-refuge.strip.width/2-rim+min(0.56,refuge.strip.width*0.5)
                    room=refuge.strip.width
                }else{inset=s.half-rim+0.46}
            }else if s.walk {inset=s.verge+0.47;room=2}
            let px=offset.sample(m)?.offset(sign*(rim+inset)) ?? sign*(rim+inset)
            let point=axis.point(m)+xyz(right*(px*sign),0.13)
            return StopPost(road:road.id,side:dir,origin:point,front:tangent,canopy:room>=1.98,services:[code],grade:slope,
                            coverScale:clamp((room-0.56)/1.91,0.68,1),island:island)
        }
        typealias ServiceCode=StopPost.Service
    }
    let index:[Int:Road]
    var profiles=[Int:Survey]()
    init(_ roads:[Road]) {
        index=Dictionary(uniqueKeysWithValues:roads.map{($0.id,$0)})
    }
    mutating func survey(_ road:Int,_ net:Network)->Survey? {
        if let cached=profiles[road]{return cached}
        guard let r=index[road],let s=Survey(r,net) else{return nil}
        profiles[road]=s
        return s
    }
    mutating func snap(_ p:V2,travel:V2,net:Network,mode:TransitKind = .bus)->(BusCall,V2)? {
        var nearby=Set<Int>()
        net.around(p){if !$0.covered {nearby.insert($0.road)}}
        var winner:(BusCall,V2)?,best=Float.infinity
        for id in nearby.sorted() {
            guard let s=survey(id,net),let v=s.snap(p,travel:travel,mode:mode,network:net) else{continue}
            let d=distance_squared(p,v.1)
            if d<best {best=d;winner=v}
        }
        return winner
    }
}
extension Line {
    mutating func attachPosts(on plan:Plan,network:Network)throws {
        guard mode.usesStopPost else{return}
        guard stops.count>=2 && stops.count<=32 else{throw Violation("lineHint")}
        var table=BusPlatforms(plan.roads)
        var bindings=[BusCall](),points=[V2]()
        for i in stops.indices {
            let travel=stops[min(stops.count-1,i+1)]-stops[max(0,i-1)]
            guard let (ref,anchor)=table.snap(stops[i],travel:travel,net:network,mode:mode),
                  !zip(bindings,points).contains(where:{$0.road==ref.road && $0.forward==ref.forward && distance_squared($1,anchor)<13*13})
            else{throw Violation(mode == .brt ? "rapidClearance":"busClearance")}
            if mode == .brt,points.contains(where:{distance_squared($0,anchor)<65*65}) {throw Violation("rapidHeadway")}
            if mode == .brt,body != .brtExpress,let section=table.index[ref.road]?.section,
               [1,-1].contains(where:{section.brtBerth($0)?.left==true}) {throw Violation("rapidDualDoors")}
            var call=ref
            if mode == .brt {call.entrances=table.survey(call.road,network)?.entrances(at:call,network:network)}
            bindings.append(call);points.append(anchor)
        }
        callsAt=bindings;stops=points;brokenRoute=nil;legMetres=nil;direction=nil
    }
}
extension RoadsidePlan {
    mutating func refreshBus(_ lines:[Line],_ plan:Plan,_ network:Network) {
        stops.removeAll(keepingCapacity:true)
        guard lines.contains(where:{$0.mode.usesStopPost}) else{return}
        var table=BusPlatforms(plan.roads)
        var matching=[Int:[Int]]()
        for line in lines where line.mode.usesStopPost && line.enabled {
            for i in line.through {
                let previous=line.stops[max(0,i-1)],next=line.stops[min(line.stops.count-1,i+1)]
                let binding=line.callsAt.flatMap{$0.indices.contains(i) ? $0[i]:nil}
                guard let call=binding ?? table.snap(line.stops[i],travel:next-previous,net:network,mode:line.mode)?.0,
                      call.problem != .postRemoved,let profile=table.survey(call.road,network),
                      call.station<=profile.progress.last!+0.16 else{continue}
                let m=profile.position(call)
                for dir in [call.forward,-call.forward] where line.runs(back:dir != call.forward) {
                    guard var post=profile.post(m,dir:dir,line:line,number:i+1) else{continue}
                    guard post.connectLanding(network) else{continue}
                    post.services[0].inbound=dir != call.forward
                    let key=call.road*4+(dir>0 ? 1:0)+(post.rapid != nil ? 2:0)
                    let length:Float=post.rapid != nil ? 36:7.8
                    if let j=matching[key]?.first(where:{distance_squared(stops[$0].origin,post.origin)<length*length}) {
                        if !stops[j].services.contains(where:{$0.line==line.id}) {
                            stops[j].services.append(contentsOf:post.services)
                        }
                    }else{
                        matching[key,default:[]].append(stops.count)
                        stops.append(post)
                    }
                }
            }
        }
    }
}
extension Studio {
    func updateStopPosts() {
        city.checkBays(built)
        city.traffic.updateKerbs(city.town,built.streets)
        var signs=built.geometry.roadside
        signs.refreshBus(city.town.lines,city.plan,built.net)
        let prior=built.geometry.roadside.stops
        let places=signs.stops
        let moved=prior.count != places.count || zip(prior,places).contains{
            $0.road != $1.road || $0.origin != $1.origin || $0.rapid?.landing != $1.rapid?.landing
        }
        if moved {
            var view=built.net
            view.refreshed=true
            view.affectedRoads=Set(prior.map(\.road)+places.map(\.road))
            do {built.geometry=try Geometry(city,net:view,reusing:built.geometry)}
            catch {built.geometry.roadside=signs;toast(local(error))}
        }else{built.geometry.roadside=signs}
        draftID &+= 1;revision &+= 1
    }
    func placeBusStop(_ p:V2){
        if let edit=transit.relocating,let i=transitIndex,city.town.lines[i].stops.indices.contains(edit) {
            do {
                var line=city.town.lines[i]
                try line.relocate(edit,to:p,plan:city.plan,network:built.net,graph:built.streets,town:city.town,land:city.land)
                try commitService(.relocate(id:line.id,before:.init(city.town.lines[i]),after:.init(line)))
            }catch {toast(local(error))}
            return
        }
        let mode=lineType
        var table=BusPlatforms(city.plan.roads)
        guard let (_,point)=table.snap(p,travel:p-(stops.last ?? p),net:built.net,mode:mode) else{
            toast(mode == .brt ? "rapidClearance":"busClearance");return
        }
        if mode == .brt,stops.contains(where:{distance_squared(point,$0)<65*65}) {toast("rapidHeadway");return}
        if stops.contains(where:{distance_squared(point,$0)<169}) {toast("busClearance");return}
        stops.append(point)
    }
}

struct BerthApproach {
    let from,to,length:Float
    func shift(at progress:Float)->Float {
        // Centre the nose and tail on the straight portion before the
        // vehicle halts. Blend over a fixed distance, independent of samples.
        if length<=32,from==to {return from}
        let room=min(30,length*(from != 0 && to != 0 ? 0.5:1))
        let hold=min(8,room*0.36)
        func weight(_ d:Float)->Float {
            let f=clamp((room-d)/max(room-hold,0.01),0,1)
            return f*f*f*(10+f*(6*f-15))
        }
        return from*weight(progress)+to*weight(length-progress)
    }
}
