import Foundation
import simd

extension Airfield {
    /// Split at centreline crossings and T junctions. A painted stand or
    /// runway supplies no capacity until there is an unbroken taxi route.
    mutating func survey() {
        board=[]
        let ways=pavements.filter{$0.kind == .taxiStrip}
        let strips=pavements.filter{$0.kind == .runwayStrip}
        guard !ways.isEmpty && !strips.isEmpty else{return}
        var nodes=[V3](),marks=[Int:[Int]](),links=[Int:[(to:Int,id:Int)]]()
        func node(_ q:V3)->Int {
            if let k=nodes.firstIndex(where:{distance_squared(q,$0)<0.0625}){return k}
            nodes.append(q);return nodes.count-1
        }
        func add(_ q:V3,_ line:Airside)->Int? {
            let hit=line.projection(q.plane)
            if distance(hit.plane,q.plane)>1.01 || abs(q.y-hit.y)>0.39{return nil}
            let i=node(q)
            marks[line.id,default:[]].append(i);return i
        }
        for i in ways.indices {
            let first=ways[i]
            _=add(first.a,first);_=add(first.b,first)
            for j in 0..<i {
                let second=ways[j],det=cross2(first.axis,second.axis)
                if abs(det)<0.001 {
                    for p in [first.a,first.b] {_=add(p,second)}
                    for p in [second.a,second.b] {_=add(p,first)}
                    continue
                }
                let meet=cross2(second.a.plane-first.a.plane,second.axis)/det
                if meet < -0.1 || meet>first.span+0.1 {continue}
                let q=lerp(first.a,first.b,clamp(meet/first.span,0,1))
                if add(q,second) != nil {_=add(q,first)}
            }
        }
        var entries=[Int:Int](),departures=[Int:[Airside]]()
        for p in stands {
            for lane in ways {
                if let i=add(p.a,lane) {entries[p.id]=i}
            }
        }
        for strip in strips {
            for lane in ways {
                var points=[lane.a,lane.b,strip.a,strip.b]
                let det=cross2(strip.axis,lane.axis)
                if abs(det)>0.001 {
                    let into=cross2(lane.a.plane-strip.a.plane,lane.axis)/det
                    if into>0 && into<strip.span {points.append(lerp(strip.a,strip.b,into/strip.span))}
                }
                for q in points {
                    let threshold=strip.projection(q.plane)
                    if distance(q,threshold)>1.08 {continue}
                    guard max(distance(threshold,strip.a),distance(threshold,strip.b))>=600,let i=add(threshold,lane) else{continue}
                    departures[i,default:[]].append(strip)
                }
            }
        }
        for lane in ways {
            let keys=Set(marks[lane.id] ?? []).sorted{a,b in
                let u=dot(nodes[a].plane,lane.axis),v=dot(nodes[b].plane,lane.axis)
                return u==v ? a<b:u<v
            }
            for (a,b) in zip(keys,keys.dropFirst()){
                links[a,default:[]].append((b,lane.id));links[b,default:[]].append((a,lane.id))
            }
        }
        for gate in stands {
            guard let first=entries[gate.id] else{continue}
            var prior=[Int:(Int,Int)](),dist=[first:Float(0)],queue=Set([first])
            while let k=queue.min(by:{a,b in dist[a]==dist[b] ? a<b:dist[a]!<dist[b]!}) {
                queue.remove(k)
                for leg in links[k] ?? [] {
                    let cost=dist[k]!+distance(nodes[k],nodes[leg.to])
                    if cost<(dist[leg.to] ?? .infinity){
                        dist[leg.to]=cost
                        prior[leg.to]=(k,leg.id)
                        queue.insert(leg.to)
                    }
                }
            }
            var best:Float = -.infinity,chosen:Int?,runway:Airside?,end:V3?
            for k in departures.keys.sorted() {
                guard k != first,let over=dist[k] else{continue}
                for r in departures[k]! {
                    let far=distance(nodes[k],r.a)>distance(nodes[k],r.b) ? r.a:r.b
                    let score=distance(nodes[k],far)-over*0.15
                    if score>best {best=score;chosen=k;runway=r;end=far}
                }
            }
            guard var k=chosen,let r=runway,let last=end else{continue}
            var path=[nodes[k]],lanes=[r.id]
            while k != first && path.count<254 {
                guard let (prev,key)=prior[k] else{break}
                k=prev;path.append(nodes[k])
                if lanes.last != key {lanes.append(key)}
            }
            if k != first {continue}
            lanes.append(gate.id);path.append(lerp(gate.a,gate.b,0.5))
            // Do not force an eight-point fillet at every perpendicular
            // stand along a straight taxiway. Preserve genuine slopes and turns.
            var reduced=[V3]()
            for point in path.reversed() {
                if reduced.count>=3 {
                    let back=reduced[reduced.count-2],mid=reduced[reduced.count-1]
                    let along=point-back
                    let t=dot(mid-back,along)/max(0.0001,length_squared(along))
                    if t>0,t<1,distance(lerp(back,point,t),mid)<0.025 {reduced.removeLast()}
                }
                reduced.append(point)
            }
            let route=GroundRoute(stand:gate.id,strip:r.id,truck:gate.kind.freight,
                                  links:lanes.reversed(),waypoints:reduced,end:last)
            if route.valid {board.append(route)}
        }
    }
    func route(_ line:AirService)->GroundRoute? {
        let occupied=Set(aircraft.flatMap(\.ground.links))
        return board.first{leg in
            fits(line.type,leg) &&
            !leg.links.contains(where:occupied.contains)
        }
    }
    func issue(_ line:AirService)->String? {
        if !tower {return "needTower"}
        if line.type.cargo ? cargo==nil:passenger==nil {return line.type.cargo ? "needFreight":"needTerminal"}
        if line.terminalID != nil && assignedTerminal(line)==nil {return line.type.cargo ? "needFreight":"closedCheckIn"}
        if line.type != .regionalJet && !hangar {return "needHangar"}
        if !board.contains(where:{$0.truck==line.type.cargo}){return "needTaxiway"}
        if !board.contains(where:{$0.truck==line.type.cargo && $0.available>=line.type.runway}){return "shortRunway"}
        if !board.contains(where:{fits(line.type,$0)}){return line.type.cargo ? "heavyStandNeeded":"wideStandNeeded"}
        if line.type.designed && line.sector>line.type.spec.range {return "flightOutOfRange"}
        return nil
    }
}
struct AirPose {
    var origin:V3,dir:V2,grade:Float,speed:Float
}
extension Sortie {
    static func depart(_ line:AirService,on route:GroundRoute,now:Double)->Sortie? {
        let path=route.waypoints
        guard path.count>=3,line.type.runway<=route.available else{return nil}
        var points=[path[0]],clock=[Float(0)]
        func add(_ p:V3,_ speed:Float) {
            let d=distance(p,points.last!)
            if d<0.05{return}
            points.append(p);clock.append(clock.last!+d/speed)
        }
        let first=unit((path[1]-path[0]).plane),exit=unit((path[2]-path[1]).plane)
        let turnRadius=min(13,distance(path[0],path[1])*0.49)
        let start=path[1]-xyz(first*turnRadius,0),end=path[1]-xyz(exit*turnRadius,0)
        add(start,2.81)
        for k in 1...9 {
            let t=Float(k)/9
            add(lerp(lerp(start,path[1],t),lerp(path[1],end,t),t),2.13)
        }
        let pushed=points.count-1
        let toRunway=path+[route.end]
        for i in 1..<path.count {
            let corner=path[i],next=toRunway[i+1]
            if i==1 {add(corner,3.15);continue}
            let prior=path[i-1]
            let radius=min(24,min(distance(prior,corner),distance(corner,next))*0.415)
            let a=lerp(corner,prior,radius/max(0.1,distance(prior,corner)))
            let b=lerp(corner,next,radius/max(0.1,distance(corner,next)))
            add(a,7.3)
            for j in 1...8 {
                let t=Float(j)/8
                add(lerp(lerp(a,corner,t),lerp(corner,b,t),t),5.3)
            }
        }
        let threshold=points.last!,d=unit((route.end-threshold).plane)
        let dist=distance(threshold,route.end)
        let rotation=min(dist*0.887,line.type.runway*0.79)
        let takeoff=line.type.rotation
        var speed:Float=5
        for i in 1...88 {
            let travel=(dist+5200)*pow(Float(i)/88,1.55)
            let v=min(takeoff*1.65,takeoff*sqrt(travel/rotation))
            let climb=max(0,travel-rotation)
            let grade=climb*0.115*smooth(climb/132)
            let point=xyz(threshold.plane+d*travel,mixF(threshold.y,route.end.y,clamp(travel/dist,0,1))+grade)
            add(point,(speed+v)*0.5);speed=v
        }
        let item=Sortie(carrier:line.id,type:line.type,color:line.paint,began:now,times:clock,points:points,
                        pushed:pushed,ground:route,turn:max(22,Float(line.sector)/19))
        return item.valid ? item:nil
    }
    func position(at now:Double)->AirPose? {
        guard let outward=times.last else{return nil}
        let elapsed=Float(now-began)
        if elapsed<0 || elapsed>length || (elapsed>outward && elapsed<outward+turn){return nil}
        let back=elapsed>outward
        let t=back ? length-elapsed:elapsed
        // An arriving plane turns nose-first from the taxiway into its
        // stand. Reversing the pushback path here would overshoot the
        // centreline and flip its heading before reaching the jet bridge.
        if back,pushed+2<points.count {
            let k=pushed+1
            let gate=points[0],corner=points[k],next=points[k+1]
            let run=distance(corner,next)
            let radius=min(18,min(distance(gate,corner)*0.65,run*0.87))
            let f=radius/max(0.001,run)
            let window=mixF(times[k],times[k+1],f)
            if radius>0.05,t<=window,window>0 {
                let start=lerp(corner,next,f)
                let c=lerp(gate,corner,0.58),d=lerp(corner,start,0.18)
                let progress=clamp(t/window,0,1),s=progress*progress
                let p=lerp(gate,c,s),q=lerp(c,d,s),r=lerp(d,start,s)
                let u=lerp(p,q,s),v=lerp(q,r,s),tangent=u-v
                let contact=lerp(u,v,s)
                return AirPose(origin:contact,dir:unit(tangent.plane),
                               grade:tangent.y/max(0.001,simd_length(tangent.plane)),
                               speed:6*progress*simd_length(tangent)/window)
            }
        }
        var a=0,b=times.count-1
        while a+1<b {
            let i=(a+b)/2
            if times[i]>t{b=i}else{a=i}
        }
        let m=(t-times[a])/(times[b]-times[a])
        let point=lerp(points[a],points[b],m)
        let before=max(0,a-1),after=min(points.count-1,b+1)
        var delta=points[b]-points[a]
        if back {
            delta = -delta
        }else if a<pushed {delta = -delta}
        else if before>=pushed {delta=points[after]-points[before]}
        return AirPose(origin:point,dir:unit(delta.plane),grade:delta.y/max(0.05,simd_length(delta.plane)),
                       speed:distance(points[a],points[b])/(times[b]-times[a]))
    }
}
