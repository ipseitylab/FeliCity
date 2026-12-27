import Foundation
import simd

extension StreetGraph {
    /// Dense lane IDs may be unchanged when a curb moves. Compare the
    /// geometry actually used by the two path builders, including sidewalk
    /// portals and extra mid-block boundaries which only one road owns.
    func displacedRoutes(since old:StreetGraph)->Set<Int> {
        var touched=Set<Int>()
        for (id,a) in old.first {
            guard let b=first[id],let n=size[id],old.size[id]==n,let lhs=old.styles[id],let rhs=styles[id],
                  lhs.half==rhs.half,lhs.count==rhs.count,lhs.kind==rhs.kind,
                  lhs.sidewalk(-1)==rhs.sidewalk(-1),lhs.sidewalk(1)==rhs.sidewalk(1),
                  lhs.crosswalk==rhs.crosswalk,lhs.ending==rhs.ending,
                  let runs=lanes.byRoad[id],let prior=old.lanes.byRoad[id],runs.count==prior.count
            else{touched.insert(id);continue}
            if lhs != rhs && (0..<lhs.count).contains(where:{
                lhs.offset($0) != rhs.offset($0) || lhs.sign($0) != rhs.sign($0) ||
                lhs.role($0) != rhs.role($0) || lhs.widthOfLane($0) != rhs.widthOfLane($0)
            }) {touched.insert(id);continue}
            for (j,k) in zip(runs,prior) {
                let x=lanes.runs[j],y=old.lanes.runs[k]
                if x.lo != y.lo || x.hi != y.hi || x.footSides != y.footSides {
                    touched.insert(id);break
                }
            }
            if touched.contains(id) {continue}
            for j in 0..<n {
                let x=old.nodes[a+j],y=nodes[b+j]
                if distance_squared(x.xyz,y.xyz)>0.0001 || distance_squared(x.normal,y.normal)>0.0001 {
                    touched.insert(id);break
                }
            }
        }
        return touched
    }

    /// A multilayer interchange has multiple centre lines at the same XY.
    /// Keep the old layer and travel direction when its ID still exists, and
    /// allow an adjacent replacement fragment to take over after a split.
    func refitNode(_ point:V3,road:Int,for user:RoadUser,heading:V2?=nil)->Int? {
        let key=LaneTopology.key(point.plane)
        var best=Float.infinity,winner:Int?
        for y in -2...2 {for x in -2...2 {
            guard let ids=lanes.coordinateIndex[key+4096*y+x] else{continue}
            for i in ids {
                let n=nodes[i]
                guard let style=styles[n.road],(style.kind == .rail)==user.isRail else{continue}
                if user == .pedestrian && !style.pedestrian {continue}
                let d=n.xyz-point
                if length_squared(d.plane)>max(42,style.half+18)*max(42,style.half+18) {continue}
                let mismatch=heading.map{abs(dot($0,n.normal))} ?? 0
                let score=length_squared(d.plane)+d.y*d.y*6+mismatch*mismatch*90-(road==n.road ? 30:0)
                if score<best {winner=i;best=score}
            }
        }}
        return winner
    }

    func refitLane(_ index:Int,near point:V3,facing:V2,profile:TravelProfile,
                   rules:[Int:Control],blocked:Set<Int>)->Int? {
        let node=nodes[index],normal=node.normal
        let offset=dot((point-node.xyz).plane,normal)
        let direction=dot(facing,-perp(normal))
        guard abs(direction)>0.35 else{return nil}
        var best=Float.infinity,winner:Int?
        for run in lanes.corridors(index,road:node.road) {
            for id in lanes.runs[run].lanes {
                let l=lanes.lanes[id]
                if Float(l.sign)*direction<0 || !lanes.hasPassage(id,profile,rules,blocked) {continue}
                let d=abs(l.offset-offset)
                if d<best {winner=l.number;best=d}
            }
        }
        return winner
    }
}

extension Move {
    func stillUses(_ roads:Set<Int>)->Bool {
        if roads.isEmpty {return false}
        if roads.contains(road) {return true}
        let begin=alignment.count==route.count ? max(0,cursor-1):0
        if alignment.dropFirst(begin).contains(where:roads.contains) {return true}
        return guide?.gates.dropFirst(driver?.gate ?? 0).contains{
            roads.contains($0.source.road) || roads.contains($0.target.road)
        }==true
    }
    /// Keep a public service's sequence and never issue a second boarding or
    /// fare when its platform or approach is re-laid under a running vehicle.
    func rerunLine(_ line:Line,graph:StreetGraph,town:Town,land:Land)->Move? {
        let reverse=driver?.departure?.back ?? line.stops.first.flatMap{first in
            line.stops.last.map{distance_squared(first,route[0].plane)>distance_squared($0,route[0].plane)}
        } ?? false
        guard line.enabled,let trip=line.journey(graph,town,land,reverse:reverse,model:model),trip.points.count>1 else{return nil}
        let stops=trip.stops.sorted(),served=clamp(driver?.stopIndex ?? 0,0,stops.count)
        let lo=served==0 ? 0:stops[served-1],hi=served==stops.count ? trip.points.count-1:stops[served]
        var offset:Float=0,best=Float.infinity,progress:Float=0
        let pos=position,heading=dir
        for j in 1..<trip.points.count {
            let a=trip.points[j-1],v=trip.points[j]-a,d=simd_length(v)
            if j>lo && j<=hi && d>0.005 {
                let u=clamp(dot(pos-a,v)/(d*d),0,1)
                let cost=distance_squared(a+u*v,pos)+max(0,1-dot(unit(v.plane),heading))*9
                if cost<best {progress=offset+d*u;best=cost}
            }
            offset+=d
        }
        guard offset>0.1,best<46*46 else{return nil}
        var adjusted=trip;adjusted.stops=Set(stops.dropFirst(served))
        return refitted(adjusted,at:min(offset-0.05,progress),body:line.body)
    }
    func refitted(_ path:Journey,at meters:Float=0,body:TransitBody?=nil)->Move? {
        guard (2...8192).contains(path.points.count) else{return nil}
        var move=self
        move.route=path.points;move.alignment=path.segments;move.guide=path.guide
        move.length=path.points.metres
        guard move.length>0.05 else{return nil}
        move.driver?.borrowed=nil;move.driver?.weave=nil;move.driver?.yieldingAtKerb=nil
        move.cursor=1;move.distance=0;move.distanceCarry=nil;move.progress=0;move.wait=0
        move.stops=path.stops;move.stopMetres=nil;move.road=path.roads.first ?? road
        if operation != nil,let stock=model {move.operation=OperatingCurve(path,stock:stock,speed:cruise,stockBody:body)}
        move.driver?.granted=false;move.driver?.stageStop=nil;move.driver?.through=nil
        move.driver?.gate=0;move.driver?.leg=0;move.driver?.modify{$0.steeringAxis=nil;$0.gearPause=nil;$0.previousPosition=nil;$0.previousDir=nil;$0.joint=nil}
        if meters>0 {
            move.rate=1
            _=move.advance(meters)
            move.rate=rate
            guard move.cursor<move.route.count else{return nil}
            if move.alignment.indices.contains(move.cursor-1) {move.road=move.alignment[move.cursor-1]}
            if let guide=path.guide {
                var gate=0,leg=0
                while gate<guide.gates.count && guide.gates[gate].exit<move.distance {gate+=1}
                while leg+1<guide.segments.count && guide.segments[leg].end<move.distance {leg+=1}
                move.driver?.gate=gate;move.driver?.leg=leg
                if guide.gates.indices.contains(gate),guide.gates[gate].line<=move.distance {move.driver?.granted=true}
            }
        }
        return move
    }
}


extension Move {
    /// Rebuild only the unserved legs of a round trip. Do not skip a school
    /// pickup, a quoted passenger leg or a delivery receipt to get home.
    func remainingTrip(_ g:StreetGraph,_ town:Town,_ options:TravelProfile,
                       _ counts:[Int:Int],_ blocked:Set<Int>)->Journey? {
        guard !options.prohibited,let start=g.refitNode(position,road:road,for:roadUser,heading:dir) else{return nil}
        var goals=stops.filter{$0>=cursor-1 && route.indices.contains($0)}.sorted()
        if goals.last != route.count-1 {goals.append(route.count-1)}
        var combined=Journey(points:[],roads:[],seconds:0)
        var from=start,spot=position
        for (k,index) in goals.enumerated() {
            let end=route[index],endRoad=alignment.indices.contains(index) ? alignment[index]:0
            let isStop=stops.contains(index)
            let target:Int?
            if let job=driver?.cab {
                let phase=(driver?.stopIndex ?? 0)+k
                target=phase==0 ? job.from:phase==1 ? job.to:job.stand
            }else if let party=driver?.street,party.roundTrip {
                target=isStop ? party.stop:destination
            }else if driver?.taskID != nil || driver?.cargoID != nil || driver?.deliveryID != nil || driver?.hire != nil {
                target=nil
            }else{target=index==route.count-1 ? driver?.parking?.garage ?? destination:nil}
            let site=target.flatMap{id in id>0 ? town.lots.first{$0.id==id}:nil}
            guard let to=site.flatMap(g.address) ?? g.refitNode(end,road:endRoad,for:roadUser) else{return nil}
            let goal=site?.curbPoint ?? end.plane
            let walk=kind==4 || (kind==9 && guide?.segments.isEmpty==true)
            let leg:Journey?
            if walk {
                func side(_ node:Int,_ at:V2)->Int? {
                    let v=g.nodes[node]
                    let across=dot(at-v.xyz.plane,v.normal)
                    let sign=across>0 ? 1:-1
                    return abs(across)>0.65 && (g.styles[v.road]?.sidewalk(sign) ?? 0)>0.15 ? sign:nil
                }
                leg=g.footpath(from,to,rules:town.rules,startSide:side(from,spot.plane),endSide:side(to,goal),
                               cycle:kind==9,closures:blocked)
            }else{
                var policy=options
                if k==0 {policy.originLane=g.refitLane(from,near:spot,facing:dir,profile:policy,rules:town.rules,blocked:blocked)}
                if index==route.count-1,let ticket=driver?.parking,ticket.key<0 {
                    if ticket.unmarked==true {
                        guard let stop=g.layBy(ticket.key) else{return nil}
                        policy.finishOn=stop
                    }else{
                        guard let bay=g.curbs.marked(ticket.key,near:ticket.position.plane),
                              let stop=g.parallelAnchor(bay,car:model ?? .cirrus,profile:policy,rules:town.rules,blocked:blocked)
                        else{return nil}
                        policy.finishOn=stop
                    }
                }
                let curb=site != nil && !roadUser.isRail && kind != 9
                if curb {
                    leg=g.curbTrip(from,to,from:k==0 ? nil:spot.plane,to:goal,profile:policy,town:town,usage:counts,closed:blocked)
                }else{
                    leg=g.drive(from,to,profile:policy,control:town.rules,usage:counts,wear:town.wear,closures:blocked)
                }
            }
            guard let leg,!leg.points.isEmpty else{return nil}
            if combined.points.isEmpty {combined=leg}else{combined.join(leg)}
            if isStop {combined.stops.insert(combined.points.count-1)}
            from=to;spot=combined.points.last ?? end
        }
        guard combined.stops.count==stops.count else{return nil}
        return combined
    }
}
