import Foundation
import simd
import FelicityContracts

enum SitingMode:String,CaseIterable,Sendable {case automaticFront,streetFront,freeOrientation}
struct CampusPlacement:Sendable,Equatable {
    var unit:CampusUnit
    var mode:SitingMode = .automaticFront
    var bearing:Float=0
    var clinic:Specialty = .generalCare
    var faculty:Subject = .engineeringCourse
    func form(in group:Campus,id:Int,at p:V2,district:Int,hour:Int)->Lot {
        var lot=unit.asset.makeLot(id:id,at:p,road:0,district:district,born:hour)
        lot.wing=CampusWing(campus:group.id,unit:unit,clinic:unit.department ? clinic:nil,faculty:unit.faculty ? faculty:nil)
        lot.precinct=group.kind.precinct
        if unit == .residenceHall {lot.parking=nil}
        if unit == .motorCourt {lot.parking=ParkingModule(type:.surfaceLot)}
        if unit == .carPark {lot.parking=ParkingModule(type:.parkingDeck)}
        return lot
    }
}
extension ParcelIndex {
    func nearby(_ center:V2,range:Float,in lots:[Lot])->[Int] {
        let reach=max(2,Int(ceil((range+max(68,largestRadius))/48))),k=Self.key(center)
        var close=[Int]()
        for dy in -reach...reach {for dx in -reach...reach {
            if let row=cells[k+dx+4096*dy] {close+=row.filter{lots.indices.contains($0)}}
        }}
        return close
    }
}
/// The survey is immutable. Sharing one snapshot avoids repeatedly copying
/// the full town and street network into every short-lived validation result.
final class CampusSurvey:Sendable {
    let town:Town
    let land:Land
    let net:Network
    let streets:StreetGraph
    let parcels:ParcelIndex
    let group:Campus
    init(town:Town,land:Land,net:Network,streets:StreetGraph,parcels:ParcelIndex,group:Campus){
        self.town=town;self.land=land;self.net=net;self.streets=streets;self.parcels=parcels;self.group=group
    }
    func propose(_ p:V2,_ settings:CampusPlacement,district:Int,move previous:Lot?=nil)->BuildingProposal {
        let component=settings.unit
        var site=previous ?? settings.form(in:group,id:town.nextID,at:p,district:district,hour:town.hour)
        site.center=p;site.wing?.approach=nil
        var charge=previous==nil ? component.price:0
        func result(_ issue:String?=nil)->BuildingProposal {
            BuildingProposal(lot:site,issue:issue,cost:charge,base:site.buildingGrade(land,on:streets)+0.16)
        }
        guard group.kind.modules.contains(component),group.area.contains(p) else{return result("outsideCampus")}
        guard previous != nil || town.lots.count<Town.lotLimit else{return result("capacity")}
        guard let i=street(at:p) else{return result("campusDrive")}
        let closest=streets.nodes[i]
        guard let style=streets.styles[closest.road] else{return result("campusDrive")}
        let radial=p-closest.xyz.plane
        let side:Float=dot(radial,closest.normal)<0 ? -1:1
        site.road=closest.road;site.index=closest.index
        let setback=style.half+site.footprint.y/2+2.67
        let front=settings.mode == .streetFront || (settings.mode == .automaticFront && length(radial)<setback+7)
        if settings.mode == .freeOrientation {
            let angle=settings.bearing*Float.pi/180
            site.tangent=V2(cos(angle),sin(angle))
        }else{site.tangent=perp(closest.normal)*side}
        if front {site.center=closest.xyz.plane+closest.normal*(side*setback)}
        site.district=town.jurisdiction(site.center,fallback:district)
        let outline=Plot(site)
        guard group.area.encloses(outline) else{return result("outsideCampus")}
        if outline.obstructed(by:net,except:site.road) {return result("assetRoad")}
        let h=land.h(site.center)
        guard h>0.2,land.depth(site.center)<0.14,
              outline.corners.allSatisfy({land.h($0)>0.15 && land.depth($0)<0.19}) else{return result("assetWater")}
        if !outline.corners.allSatisfy({abs(land.h($0)-h)<5.8}) {return result("assetSlope")}
        if town.metro?.stations.values.contains(where:{$0.servesHouse && $0.plot.overlaps(outline)})==true ||
            group.flights?.pavements.contains(where:{$0.plot.overlaps(outline)})==true {return result("plotOccupied")}
        let near=parcels.nearby(p,range:min(362,length(radial)+length(site.footprint)+62),in:town.lots)
        var obstacles=[Plot]()
        let skip=previous?.id
        for k in near where town.lots[k].id != skip {
            let l=town.lots[k],plot=Plot(l)
            if outline.overlaps(plot) {return result("plotOccupied")}
            if let path=l.wing?.approach,path.intersects(outline) {return result("driveOccupied")}
            obstacles.append(plot)
        }
        if !front {
            obstacles+=town.rapid.stations.values.filter{$0.servesHouse && distance($0.home,p)<420}.map(\.plot)
            obstacles+=group.flights?.pavements.map(\.plot) ?? []
            guard let path=access(for:site,street:i,avoiding:obstacles) else{return result("campusDrive")}
            site.wing?.approach=path
            if let p=path.first,let key=streets.closest(p.plane,limit:71) {
                let node=streets.nodes[key]
                if site.road==node.road {site.index=node.index}
            }
            if previous==nil {charge+=Int64(path.metres)*2840}
        }
        if !town.unlimited && town.balance<charge {return result("funds")}
        return result()
    }
    func street(at p:V2)->Int? {
        func legal(_ i:Int)->Bool {
            guard !streets.structures.contains(i),let s=streets.styles[streets.nodes[i].road] else{return false}
            return s.kind != .rail && s.kind != .freeway && s.kind != .slip && s.profile != .bridge
        }
        if let k=streets.closest(p,limit:290),legal(k){return k}
        let key=LaneTopology.key(p)
        var at:Int?,best:Float=290*290
        for y in -7...7 {for x in -7...7 {
            for i in streets.lanes.coordinateIndex[key+x+4096*y] ?? [] where legal(i) {
                let d=distance_squared(p,streets.nodes[i].xyz.plane)
                if d<best {best=d;at=i}
            }
        }}
        return at
    }
    /// A local visibility graph routes the last stretch around the footprints
    /// of buildings. A selected street remains the only public-road endpoint.
    private func access(for lot:Lot,street:Int,avoiding obstacles:[Plot])->[V3]? {
        let node=streets.nodes[street]
        guard let style=streets.styles[node.road] else{return nil}
        let n=node.normal*(dot(lot.center-node.xyz.plane,node.normal)>0 ? 1:-1)
        let facing=perp(lot.tangent),layout=lot.drivePlan
        let z=layout.d
        let offset=layout.through ? 0:layout.aisle
        let gate=lot.center+lot.tangent*offset+facing*z
        let gap=distance(node.xyz.plane,gate)-style.half
        let reach=clamp(gap*0.26,4.62,8.9)
        let approach=gate+facing*reach
        let limit=length(lot.footprint)+64
        let barriers=obstacles+[Plot(lot)]
        let clearance:Float=3.9
        let middle=(node.xyz.plane+approach)*0.5
        let bound=length(node.xyz.plane-approach)/2+limit
        let local=barriers.filter{distance($0.center,middle)<bound+length($0.half)}
        let vis=local.filter{box in
            let maxWidth=max(node.xyz.x,approach.x)-min(node.xyz.x,approach.x)+2*limit
            let maxDepth=max(node.xyz.z,approach.y)-min(node.xyz.z,approach.y)+2*limit
            return box.overlaps(Plot(center:middle,axis:[1,0],half:[maxWidth/2,maxDepth/2]))
        }
        let rightHeight=land.h(lot.center)+0.268
        let axis=perp(n)
        var controls=[V2]()
        func candidate(_ u:V2)->Bool{
            land.depth(u)<0.19 && land.territory.owns(u,margin:3) && !net.occupied(u,except:node.road,extra:3.2)
        }
        // A buried service entrance should not emerge through the rear wall.
        if obstacles.contains(where:{$0.touches(gate,approach,margin:3.4)}){return nil}
        if gap<12 && dot(n,facing)<(-0.88) {
            let endpoint=node.xyz.plane+n*style.half+axis*dot(gate-node.xyz.plane,axis)
            if distance(endpoint,gate)>0.6 {controls=[endpoint,gate]}
        }
        if controls.isEmpty {
            let primary=dot(approach-node.xyz.plane,axis)
            let lateral=clamp(primary,-18,18)
            let source=node.xyz.plane+n*style.half
            var starts=[V2]()
            for shift:Float in [lateral,0,12,-12,26,-26,45,-45,70,-70] {
                let q=source+axis*shift
                guard let hit=net.nearest(q,limit:style.half+1.54),hit.road==node.road,hit.dist>style.half-1.72,
                      candidate(q+n*4),!vis.contains(where:{$0.contains(q,extra:3.55)}) else{continue}
                starts.append(q)
            }
            if starts.isEmpty || !candidate(approach){return nil}
            guard let result=visibility(starts:starts,end:approach,barriers:vis,clearance:clearance) else{return nil}
            controls=result+[gate]
        }
        guard let start=controls.first,let hit=net.nearest(start,limit:style.half+2.3),hit.road==node.road else{return nil}
        let center=hit.point.plane+n*(style.half-0.12)
        controls[0]=center
        let curve=Self.smoothPath(controls)
        if curve.count<2 || curve.count>128 {return nil}
        var path=[V3]()
        var chain:Float=0
        let metres=zip(curve,curve.dropFirst()).reduce(Float.zero){$0+distance($1.0,$1.1)}
        let originY=hit.point.y+(style.walk ? 0.192:0.023)
        for i in curve.indices {
            let q=curve[i]
            if i>0 {chain+=distance(curve[i-1],q)}
            guard candidate(q),!obstacles.contains(where:{$0.contains(q,extra:3.39)}) else{return nil}
            let raw=land.h(q)+0.189
            var y=mixF(originY,rightHeight,chain/max(0.001,metres))
            if metres>33 {y=mixF(y,raw,smooth(min(chain,metres-chain)/20))}
            if let p=path.last {
                if abs(y-p.y)>distance(q,p.plane)*0.19+0.086 {return nil}
            }
            path.append(xyz(q,y))
        }
        return path
    }
    private func visibility(starts:[V2],end:V2,barriers:[Plot],clearance:Float)->[V2]? {
        func open(_ a:V2,_ b:V2)->Bool {
            !barriers.contains{$0.touches(a,b,margin:clearance)}
        }
        for start in starts.prefix(2) where open(start,end) {return [start,end]}
        var options=starts+[end]
        let final=starts.count
        let byImpact=barriers.filter{$0.touches(starts[0],end,margin:22)}
        for b in byImpact.prefix(18) {
            let corners=Plot(center:b.center,axis:b.x,half:b.half+6.08).corners
            for c in corners where !barriers.contains(where:{$0.contains(c,extra:clearance)}) {options.append(c)}
        }
        var prior=[Int:Int](),cost=[Int:Float](),openSet=Set<Int>()
        for j in starts.indices {cost[j]=distance(starts[0],starts[j])*0.83;openSet.insert(j)}
        func score(_ i:Int)->Float{(cost[i] ?? .infinity)+distance(options[i],end)}
        var closed=Set<Int>()
        while let k=openSet.min(by:{a,b in score(a)==score(b) ? a<b:score(a)<score(b)}) {
            if k==final {
                var path=[end],back=k
                while let j=prior[back] {path.append(options[j]);back=j}
                return path.reversed()
            }
            openSet.remove(k);closed.insert(k)
            for j in final..<options.count where !closed.contains(j) && k != j {
                let w=cost[k]!+distance(options[k],options[j])+2.1
                if w<(cost[j] ?? .infinity) && open(options[k],options[j]) {
                    cost[j]=w;prior[j]=k;openSet.insert(j)
                }
            }
        }
        return nil
    }
    static func smoothPath(_ raw:[V2])->[V2] {
        guard let first=raw.first else{return []}
        var result=[first]
        func add(_ point:V2){
            let a=result.last!,d=distance(point,a)
            guard d>0.03 else{return}
            let n=Int(ceil(d/4.2))
            for i in 1...n {result.append(lerp(a,point,Float(i)/Float(n)))}
        }
        for i in 1..<(raw.count-1) {
            let a=raw[i-1],b=raw[i],c=raw[i+1]
            let reach=min(distance(a,b)*0.36,distance(c,b)*0.36,5.2)
            let start=b+unit(a-b)*reach,exit=b+unit(c-b)*reach
            add(start)
            for j in 1...5 {
                let t=Float(j)/5
                add(lerp(lerp(start,b,t),lerp(b,exit,t),t))
            }
        }
        add(raw.last!)
        return result
    }
}
extension Array where Element==V3 {
    var metres:Float {zip(self,dropFirst()).reduce(Float.zero){$0+simd_distance($1.0,$1.1)}}
    func intersects(_ plot:Plot)->Bool {
        zip(self,dropFirst()).contains{plot.touches($0.0.plane,$0.1.plane,margin:3.67)}
    }
}
extension Town {
    mutating func addWing(_ proposal:BuildingProposal)throws {
        if let why=proposal.issue {throw Violation(why)}
        let lot=proposal.lot
        guard let wing=lot.wing,wing.valid,lot.id==nextID,lots.count<Self.lotLimit,
              let c=estates.first(where:{$0.id==wing.campus}),c.area.encloses(Plot(lot)),
              c.kind.modules.contains(wing.unit),members(c.id).count<256 else{throw Violation("invalidCampus")}
        try pay(proposal.cost);lots.append(lot);nextID+=1
    }
}
