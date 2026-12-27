import Foundation
import simd

/// A portal is a sidewalk end at a junction. Crossing edges exist only where a
/// crossing is marked. Turning a corner stays on the kerb, without cutting through lanes.
struct FootNetwork: Sendable {
    struct Portal:Hashable,Sendable {
        let run:Int,edge:Int,side:Int
        // The two sidewalk ends have edge ±1. A kerb island can only be
        // reached through its adjoining corner and crosswalk.
        var crossingOnly:Bool {edge==0}
    }
    struct Side:Hashable,Sendable {
        let joint:Int,road:Int,along:Int,side:Int
    }
    struct Point:Sendable {var key:Portal,position:V3,road:Int,meters:Float}
    struct Edge:Sendable {
        let goal:Int
        var meters:Float
        var crossing:Int = -1
        var arm:ArmID?
        var curve:[V3]?
    }
    var points=[Point]()
    var links=[[Edge]]()
    var indices=[Portal:Int]()
    init(){}
    init(_ g:StreetGraph){
        var approaches=[Side:Int]()
        for i in g.lanes.runs.indices {
            let run=g.lanes.runs[i]
            guard let s=g.styles[run.road],s.kind != .rail else{continue}
            for side in [-1,1] where run.pedestrian(side) && s.sidewalk(side)>0.15 {
                for edge in [-1,1] {
                    let m=edge<0 ? run.lo:run.hi
                    let p=g.footPoint(i,m,side)
                    let k=Portal(run:i,edge:edge,side:side),index=points.count
                    indices[k]=index
                    points.append(Point(key:k,position:p,road:run.road,meters:m))
                    links.append([])
                    let joint=edge<0 ? run.from:run.to
                    if joint>=0 {approaches[Side(joint:joint,road:run.road,along:-edge,side:side)]=index}
                }
                let a=points.count-2,b=points.count-1
                links[a].append(.init(goal:b,meters:run.hi-run.lo))
                links[b].append(.init(goal:a,meters:run.hi-run.lo))
            }
        }
        for (j,cross) in g.lanes.junctions.enumerated() {
            let node=cross.node
            if node.returnPoint == .turningHead {continue}
            if let id=node.controlBoundary ? node.arms.first?.road:node.rampTies?.first?.host {
                for side in [-1,1] {
                    guard let a=approaches[Side(joint:j,road:id,along:-1,side:side)],
                          let b=approaches[Side(joint:j,road:id,along:1,side:side)] else{continue}
                    links[a].append(.init(goal:b,meters:0.01))
                    links[b].append(.init(goal:a,meters:0.01))
                }
                continue
            }
            let arms=node.arms.sorted{atan2($0.outward.y,$0.outward.x)<atan2($1.outward.y,$1.outward.x)}
            // Use the actual approach corridor, including after a lane
            // restriction splits a ramp. Do not add the landing to indices
            // or create a sidewalk along the slip road.
            if node.surfaceTerminal {
                for arm in arms {
                    let width=node.landing(arm)
                    guard width>0,let m=arm.mouth,
                          let run=g.lanes.byRoad[arm.road]?.first(where:{ index in
                              let passage=g.lanes.runs[index]
                              return (arm.along>0 ? passage.from:passage.to)==j
                          }) else{continue}
                    for side in [-1,1] {
                        let sideID=Side(joint:j,road:arm.road,along:arm.along,side:arm.along*side)
                        let lateral=Float(side)*(arm.style.half+width*0.54)
                        let p=xyz(m.center+perp(m.tangent)*lateral,node.center.y+0.255)
                        approaches[sideID]=points.count
                        let key=Portal(run:run,edge:0,side:sideID.side)
                        let corridor=g.lanes.runs[run]
                        points.append(Point(key:key,position:p,road:arm.road,meters:arm.along>0 ? corridor.lo:corridor.hi))
                        links.append([])
                    }
                }
            }
            func id(_ a:Arm,_ side:Int)->Int? {
                approaches[Side(joint:j,road:a.road,along:a.along,side:a.along*side)]
            }
            for (k,a) in arms.enumerated() {
                guard let start=id(a,1) else{continue}
                let b=arms[(k+1)%arms.count],u=a.mouth?.tangent ?? a.outward,v=b.mouth?.tangent ?? b.outward
                let p=points[start].position
                if node.hasCrossing(a),let far=id(a,-1) {
                    let q=points[far].position
                    let shift=xyz(u*((a.mouth?.lead ?? 0)+2.1),0)
                    let low=V3(0,0.115,0)
                    let path=[p,p-shift-low,q-shift-low,q]
                    let d=distance(p,q)+2*length(shift)
                    links[start].append(.init(goal:far,meters:d,crossing:j,arm:a.id,curve:path))
                    links[far].append(.init(goal:start,meters:d,crossing:j,arm:a.id,curve:path.reversed()))
                }
                guard let end=id(b,-1),start != end else{continue}
                let q=points[end].position
                let path:[V3]
                if node.paved {
                    let corner=KerbReturn(a,b,node:node,quality:1)
                    path=[p]+corner.points.map{xyz($0.middle,node.center.y+0.255)}+[q]
                }else{
                    let reach=min(distance(p,q)*0.49,node.span*1.05)
                    path=(0...12).map{f in
                        let t=Float(f)/12
                        return xyz(Alignment.cubic(p.plane,p.plane-u*reach,q.plane-v*reach,q.plane,t),mixF(p.y,q.y,t))
                    }
                }
                let d=zip(path,path.dropFirst()).reduce(Float(0)){$0+distance($1.0,$1.1)}
                links[start].append(.init(goal:end,meters:max(0.02,d),curve:path))
                links[end].append(.init(goal:start,meters:max(0.02,d),curve:path.reversed()))
            }
        }
    }
}
extension StreetGraph {
    func footPoint(_ key:Int,_ m:Float,_ side:Int)->V3 {
        let run=lanes.runs[key],s=styles[run.road]!
        let lateral=Float(side)*(s.half-s.sidewalk(side)*0.46)
        let lane=DrivingLane(corridor:key,road:run.road,number:0,sign:1,offset:lateral,limit:0,allowed:[],change:false,role:.sidewalk)
        return lanePoint(lane,at:m,offset:lateral)+V3(0,0.145,0)
    }
    func footpath(_ from:Int,_ to:Int,rules:[Int:Control]=[:],startSide:Int?=nil,endSide:Int?=nil,
                  cycle:Bool=false,closures:Set<Int>=[])->Journey? {
        guard nodes.indices.contains(from),nodes.indices.contains(to) else{return nil}
        let src=nodes[from],dst=nodes[to]
        if component[src.road] != component[dst.road] {return nil}
        let starts=lanes.corridors(from,road:src.road),destinations=lanes.corridors(to,road:dst.road)
        let speed:Float=cycle ? 3.4:1.42
        var distances=[Int:Float](),predecessor=[Int:(Int,Int)](),open=PathHeap<Int>()
        var winning=Float.infinity,end = -1,direct:(Int,Int)?
        func coord(_ run:Int,_ i:Int)->Float {
            let r=lanes.runs[run]
            return clamp(r.unwrap(lanes.station[i]),r.lo,r.hi)
        }
        for start in starts where !closures.contains(src.road) {
            for side in [-1,1] where startSide==nil || startSide==side {
                for direction in [-1,1] {
                    guard let port=walkways.indices[.init(run:start,edge:direction,side:side)] else{continue}
                    let anchor=walkways.points[port]
                    if destinations.contains(start) && (endSide==nil || endSide==side) {
                        let cost=abs(coord(start,from)-coord(start,to))/speed
                        if cost<winning {winning=cost;direct=(start,side)}
                    }
                    let cost=abs(coord(start,from)-anchor.meters)/speed
                    distances[port]=cost
                    open.push(port,cost:cost,remaining:0)
                }
            }
        }
        while let (estimate,cost,index)=open.pop() {
            if estimate>winning || distances.count>100000 {break}
            guard cost==distances[index] else{continue}
            let start=walkways.points[index],key=start.key
            if !key.crossingOnly && destinations.contains(key.run) && (endSide==nil || endSide==key.side) {
                let candidate=cost+abs(coord(key.run,to)-start.meters)/speed
                if candidate<winning {winning=candidate;end=index;direct=nil}
            }
            for (k,link) in walkways.links[index].enumerated() {
                let target=walkways.points[link.goal]
                if closures.contains(target.road){continue}
                var delay:Float=0
                if link.crossing>=0,let arm=link.arm {
                    let node=lanes.junctions[link.crossing].node
                    if !node.entry(arm).crosswalk {continue}
                    if let signal=node.program(rules) {
                        guard let wait=signal.expectedWait(arm,.through,pedestrian:true) else{continue}
                        delay=wait
                    } else {delay=1.2}
                }
                let next=cost+link.meters/speed+delay
                if next>=(distances[link.goal] ?? .infinity) {continue}
                distances[link.goal]=next;predecessor[link.goal]=(index,k)
                let bound=max(0,distance(target.position,dst.xyz)-25)/speed
                open.push(link.goal,cost:next,remaining:bound)
            }
        }
        guard winning.isFinite else{return nil}
        var path=Journey(points:[],roads:[],seconds:winning)
        var nav=Itinerary(user:cycle ? .cyclist:.pedestrian)
        func append(_ p:V3,_ road:Int) {
            if let q=path.points.last {
                let d=distance(q,p)
                if d<0.03 {return}
                nav.distance+=d
            }
            path.points.append(p);path.segments.append(road)
            if road != path.roads.last {path.roads.append(road)}
        }
        func follow(_ run:Int,_ side:Int,_ a:Float,_ b:Float) {
            let n=max(1,Int(ceil(abs(a-b)/4)))
            for i in 0...n {append(footPoint(run,mixF(a,b,Float(i)/Float(n)),side),lanes.runs[run].road)}
        }
        if let (run,side)=direct {follow(run,side,coord(run,from),coord(run,to))}
        else if end>=0 {
            var chain=[(Int,Int)](),index=end
            while let hop=predecessor[index] {chain.append(hop);index=hop.0}
            let a=walkways.points[index]
            follow(a.key.run,a.key.side,coord(a.key.run,from),a.meters)
            for (key,step) in chain.reversed() {
                let p=walkways.points[key],link=walkways.links[key][step],q=walkways.points[link.goal]
                if link.crossing>=0,let arm=link.arm,let curve=link.curve,curve.count==4 {
                    // Wait at the actual kerb. The two short paths between
                    // the corner portals and the stripe stay on the footway.
                    append(curve[0],p.road);append(curve[1],p.road)
                    let stop=nav.distance
                    append(curve[2],p.road)
                    nav.gates.append(.init(junction:link.crossing,link:-1,source:arm.end(0),target:arm.end(0),turn:.through,
                                           line:stop,exit:nav.distance,fee:0))
                    append(curve[3],p.road)
                }else if let curve=link.curve {for x in curve {append(x,p.road)}}
                else {follow(p.key.run,p.key.side,p.meters,q.meters)}
                if path.points.count>8192 {return nil}
            }
            let b=walkways.points[end]
            follow(b.key.run,b.key.side,b.meters,coord(b.key.run,to))
        }
        path.guide=nav
        return path.points.count>1 ? path:nil
    }
}
extension Journey {
    mutating func join(_ trip:Journey) {
        if stock==nil {stock=trip.stock}
        if let turn=returnLink(to:trip) {appendReturn(turn,to:trip)}
        let gap:Float
        if let a=points.last,let b=trip.points.first {gap=distance(a,b)} else {gap=0}
        let skip=(points.isEmpty || gap>0.01) ? 0:1
        let first=points.count-skip
        if let next=trip.guide {
            var current=guide ?? Itinerary(user:next.user)
            let offset=current.distance+gap
            for span in next.segments {
                current.segments.append(.init(entry:span.entry,exit:span.exit,start:span.start+offset,end:span.end+offset,shiftStart:span.shiftStart+offset,shiftEnd:span.shiftEnd+offset))
            }
            for var gate in next.gates {gate.line+=offset;gate.exit+=offset;current.gates.append(gate)}
            if let turns=next.turns {
                current.turns=(current.turns ?? [])+turns.map{$0.shifted(by:first,metres:offset)}
            }
            if let path=next.access {current.access=(current.access ?? [])+path.map{$0.shifted(offset)}}
            current.distance=offset+next.distance;guide=current
        }
        for s in trip.stops {stops.insert(first+s)}
        points.append(contentsOf:trip.points.dropFirst(skip))
        segments.append(contentsOf:trip.segments.dropFirst(skip))
        seconds+=trip.seconds
        for r in trip.roads where r != roads.last {roads.append(r)}
    }
}
