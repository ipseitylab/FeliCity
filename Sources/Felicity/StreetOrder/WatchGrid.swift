import simd
import Foundation

extension StreetGraph {
    struct StationSample {
        var position:V3,normal:V2,station:Float,node:Int
        var axis:V2 {-perp(normal)}
        var grade:Float
        var structure:Bool
    }
    /// Locate by chainage, independent of editor sample spacing or road direction.
    func roadDatum(_ road:Int,_ coordinate:Float)->StationSample? {
        guard let first=first[road],let n=size[road],n>=2 else{return nil}
        var a=first,b=first+n-1
        while b-a>1 {
            let mid=(a+b)/2
            if lanes.station[mid]<coordinate {a=mid}else{b=mid}
        }
        let step=max(0.001,lanes.station[b]-lanes.station[a])
        let t=clamp((coordinate-lanes.station[a])/step,0,1)
        let normal=unit(lerp(nodes[a].normal,nodes[b].normal,t))
        let p=lerp(nodes[a].xyz,nodes[b].xyz,t)
        return StationSample(position:p,normal:normal,station:coordinate,node:t>0.5 ? b:a,
            grade:(nodes[b].xyz.y-nodes[a].xyz.y)/step,structure:structures.contains(a) || structures.contains(b))
    }
}
extension Section {
    /// Choose the first mountable strip outside the motor lanes on the
    /// selected side. Keep the base out of shoulders and cycle tracks even
    /// on asymmetric, reverse-only and double-frontage sections.
    func cameraMount(side:Float)->Float? {
        guard custom else {return side*(kind == .freeway ? half+0.22:asphalt*0.5+(walk ? 0.29:0.21))}
        let ranges=layout
        let motor=ranges.filter{$0.strip.kind == .drive || $0.strip.kind == .bus}
        guard let edge=motor.map({side*$0.center+$0.strip.width/2}).max() else{return nil}
        var mount=half+0.21
        for r in ranges where r.strip.kind == .sidewalk || r.strip.kind == .green {
            let inside=side*r.center-r.strip.width/2
            guard inside>=edge-0.004,r.strip.width>=0.5 else{continue}
            mount=min(mount,inside+min(0.34,r.strip.width*0.5))
        }
        return side*mount
    }
}
struct PatrolPoint:Sendable,Codable,Equatable {
    var road:Int
    var position:V3
    var axis:V2
    var ward:Int = -1
    var camera=false
    static func survey(_ g:StreetGraph)->[Self] {
        var list=[Self]()
        for run in g.lanes.runs {
            guard let s=g.styles[run.road],s.kind != .rail,s.kind != .slip,
                  s.profile != .tunnel,run.hi-run.lo>14,run.length>0 else{continue}
            let n=max(1,Int(ceil((run.hi-run.lo)/144)))
            let side:Float=s.way == .reverse ? -1:1
            guard let mount=s.cameraMount(side:side) else{continue}
            for k in 0..<n {
                let d=run.lo+(run.hi-run.lo)*(Float(k)+0.5)/Float(n)
                let m=d.truncatingRemainder(dividingBy:run.length)
                guard let q=g.roadDatum(run.road,m) else{continue}
                let bevel=g.blends[run.road]?.sample(m)
                let x=bevel?.offset(mount) ?? mount
                let seat:Float=s.walk || s.custom ? 0.135:0.08
                list.append(PatrolPoint(road:run.road,position:q.position+xyz(q.normal*x,seat),axis:q.axis*side))
            }
        }
        return list
    }
}
struct WatchBudget:Sendable,Codable,Equatable {
    var cameras=0,beats=0,flights=0
    var lenses:Int64 {Int64(cameras)*728}
    var patrol:Int64 {beats>0 ? 4200+Int64(beats)*276+Int64(flights)*2840*24:0}
    var daily:Int64 {lenses+patrol}
    mutating func include(_ other:Self){cameras+=other.cameras;beats+=other.beats;flights+=other.flights}
}
struct WatchGrid:Sendable,Codable {
    var posts=[PatrolPoint]()
    var roadIndex=[Int:[Int]]()
    var beats=[Int]()
    var wards=[WatchBudget]()
    var global=WatchBudget()
    func local(_ id:Int?)->WatchBudget {
        if let id {return wards.indices.contains(id) ? wards[id]:WatchBudget()}
        var all=global
        for item in wards {all.include(item)}
        return all
    }
    func zone(on road:Int,near p:V3)->Int? {
        guard let indices=roadIndex[road],let i=indices.min(by:{
            distance_squared(posts[$0].position,p)<distance_squared(posts[$1].position,p)
        }) else{return nil}
        return posts[i].ward
    }
    func hasView(_ road:Int,at p:V3)->Bool {
        roadIndex[road]?.contains{ i in
            let q=posts[i]
            return q.camera && abs(q.position.y-p.y)<12 && distance_squared(q.position,p)<=86*86
        } ?? false
    }
    init(_ t:Town,graph:StreetGraph) {
        let n=t.districts.count
        wards=Array(repeating:WatchBudget(),count:n)
        var buildings=[Int:[Int]]()
        for (i,l) in t.lots.enumerated() where wards.indices.contains(l.district) {
            buildings[ParkingIndex.bin(l.center),default:[]].append(i)
        }
        for var post in graph.cameraPosts {
            let key=ParkingIndex.bin(post.position.plane)
            var zone=t.jurisdiction(post.position.plane,fallback:-1)
            if !wards.indices.contains(zone) {
                var best:Float=80*80
                for y in -1...1 {for x in -1...1 {
                    for j in buildings[key+x+y*4096] ?? [] {
                        let l=t.lots[j],d=distance_squared(l.center,post.position.plane)
                        if d<best {best=d;zone=l.district}
                    }
                }}
            }
            let law=t.cyclePolicy(zone)
            guard law.cameras || law.airWatch else{continue}
            var expense=WatchBudget()
            post.ward=zone;post.camera=law.cameras
            if law.cameras {expense.cameras+=1}
            if law.airWatch {beats.append(posts.count);expense.beats+=1}
            if wards.indices.contains(zone) {wards[zone].include(expense)}else{global.include(expense)}
            roadIndex[post.road,default:[]].append(posts.count)
            posts.append(post)
        }
    }
}
extension Town {
    mutating func surveyStreets(_ graph:StreetGraph,beginHour:Bool=false) {
        let enabled=([council?.cycles]+districts.map(\.cycles)).contains{$0?.cameras==true || $0?.airWatch==true}
        guard enabled else{watch=nil;return}
        var grid=WatchGrid(self,graph:graph)
        if !beginHour,let old=watch {
            for i in grid.wards.indices where old.wards.indices.contains(i) && grid.wards[i].beats>0 {
                grid.wards[i].flights=old.wards[i].flights
            }
            if grid.global.beats>0 {grid.global.flights=old.global.flights}
        }
        watch=grid
    }
    func lawPresence(_ id:Int)->Float {
        business?.result(id).police ?? 0
    }
}
extension City {
    /// Extra municipal flights are based at staffed stations and respect
    /// the selected aircraft, wind, range, roofs, turnback and fleet cap.
    mutating func flyTrafficPatrol(_ graph:StreetGraph) {
        guard let grid=town.watch,!grid.beats.isEmpty,traffic.reservedCount<Traffic.cap else{return}
        let model=VehicleModel.patrolQuad
        var busy=Set(traffic.running.compactMap{$0.driver?.patrolBase})
        let limit=clamp(1+grid.beats.count/22,1,14)
        if busy.count>=limit{return}
        var sky:UrbanSky?,spent=[Int]()
        for l in town.lots where (l.kind == .police || l.kind == .policeHQ) && l.inService && l.workers>0 {
            guard !busy.contains(l.id),town.models(.airPatrol,at:l).contains(model) else{continue}
            let start=(l.id &* 71 &+ town.hour &* 347)%grid.beats.count
            var selected:PatrolPoint?
            for offset in 0..<min(grid.beats.count,96) {
                let i=grid.beats[(start+offset)%grid.beats.count]
                let station=grid.posts[i],span=distance(l.center,station.position.plane)
                if span>46 && model.canDepart(town.environment,span:span) {
                    selected=station;break
                }
            }
            guard let target=selected else{continue}
            let pad=l.landing(0,at:l.buildingGrade(land,on:graph)+0.16)
            if sky==nil {sky=UrbanSky(town.lots,land)}
            let flight=sky!.roundTrip(pad,target.position,model:model,terrain:land,patrol:true)
            if traffic.add(flight,origin:l.id,to:l.id,kind:model.vehicleIndex,rate:model.airCruise,
                           color:FleetPaint.policeService.color,model:model,look:.policeService) {
                let i=traffic.running.count-1
                traffic.running[i].driver?.patrolBase=l.id
                busy.insert(l.id);spent.append(target.ward)
                if busy.count>=limit {break}
            }
        }
        for zone in spent {
            if grid.wards.indices.contains(zone) {town.watch?.wards[zone].flights+=1}
            else {town.watch?.global.flights+=1}
        }
    }
}

extension PatrolPoint {
    var valid:Bool {
        (1..<1_000_000_000).contains(road) && abs(position.x)<17_000 && abs(position.z)<17_000 &&
        abs(position.y)<1000 && abs(length_squared(axis)-1)<0.015 && (-1..<128).contains(ward)
    }
}
extension WatchGrid {
    mutating func indexStations(_ zones:[CyclePolicy],global policy:CyclePolicy)->Bool {
        guard wards.count==zones.count,posts.count<=Plan.maxSamples else{return false}
        roadIndex=[:];beats=[]
        var cameras=0
        for (i,p) in posts.enumerated() {
            guard p.valid,p.ward == -1 || zones.indices.contains(p.ward) else{return false}
            let rule=p.ward == -1 ? policy:zones[p.ward]
            guard p.camera==rule.cameras else{return false}
            if rule.airWatch {beats.append(i)}
            if p.camera {cameras+=1}
            roadIndex[p.road,default:[]].append(i)
        }
        guard (wards+[global]).allSatisfy({(0...Plan.maxSamples).contains($0.cameras) &&
            (0...Plan.maxSamples).contains($0.beats) && (0...Traffic.cap).contains($0.flights)}) else{return false}
        let counts=local(nil)
        return cameras==counts.cameras && beats.count==counts.beats
    }
}
