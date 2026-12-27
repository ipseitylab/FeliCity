import Foundation
import simd
import FelicityContracts

/// Even/odd winding with half-open edges. A point on an edge belongs to the
/// parcel. Self intersections are rejected before an area can reach the ledger.
struct Boundary:Codable,Equatable,Sendable {
    var ring:[V2]
    var low:V2{ring.reduce(V2(repeating:16384)){simd_min($0,$1)}}
    var high:V2{ring.reduce(V2(repeating:-16384)){simd_max($0,$1)}}
    var area:Double {
        guard let origin=ring.first else{return 0}
        var sum=0.0
        for i in 1..<ring.count{sum+=Double(cross2(ring[i-1]-origin,ring[i]-origin))}
        return abs(sum)*0.5
    }
    static func intersects(_ a:V2,_ b:V2,_ c:V2,_ d:V2)->Bool{
        func turn(_ p:V2,_ q:V2,_ r:V2)->Int {
            let v=cross2(q-p,r-p)
            if abs(v)<0.01{return 0}
            return v>0 ? 1:-1
        }
        func on(_ p:V2,_ q:V2,_ r:V2)->Bool {dot(p-r,q-r)<=0}
        let u=turn(a,b,c),v=turn(a,b,d),x=turn(c,d,a),y=turn(c,d,b)
        return u*v<0 && x*y<0 || (u==0 && on(a,b,c)) || (v==0 && on(a,b,d)) ||
            (x==0 && on(c,d,a)) || (y==0 && on(c,d,b))
    }
    var valid:Bool{
        let n=ring.count
        guard (3...128).contains(n),ring.allSatisfy({abs($0.x)<16384 && abs($0.y)<16384}),area>9 else{return false}
        for i in 0..<n {
            let a=ring[i],b=ring[(i+1)%n]
            if distance_squared(a,b)<1 {return false}
            for k in (i+1)..<n where (k+1)%n != i && k != i+1 {
                if Self.intersects(a,b,ring[k],ring[(k+1)%n]) {return false}
            }
        }
        return true
    }
    func contains(_ p:V2)->Bool {
        guard var prev=ring.last else{return false}
        var inside=false
        for v in ring {
            if abs(cross2(v-prev,p-prev))<=0.01 && dot(p-prev,p-v)<=0{return true}
            if (v.y>p.y) != (prev.y>p.y) && p.x<(prev.x-v.x)*(p.y-v.y)/(prev.y-v.y)+v.x {inside.toggle()}
            prev=v
        }
        return inside
    }
    func within(_ bounds:Territory)->Bool {valid && ring.allSatisfy(bounds.allows)}
    static func disc(at p:V2,radius:Float)->Self {
        let points=(0..<32).map{k in let angle=Float(k)*Float.pi/16;return p+V2(cos(angle),sin(angle))*radius}
        return Self(ring:points)
    }
}
extension SpecialUse {
    var extractionChoices:[Precinct] {
        switch self {
        case .agricultural:[.farms,.ranching,.vegetableFields,.cottonFields]
        case .forestry:[.forestry]
        case .quarry:[.quarry,.stoneWorks,.coalMines]
        case .oilExtraction:[.drilling]
        default:[]
        }
    }
}
struct PlanningArea:Codable,Equatable,Sendable {
    var id:Int
    var outline:Boundary
    var district:Int
    var base:Use
    var specialization:SpecialUse?
    var extraction:Precinct?
    var growth=true
    var edition:BuildingEdition?
    var production:ProductionDistrict?
    var yardLimit:IndustrialYard?
    var pattern:ResidentialPattern?
    var roadCursor:Int=0
    var credits:Float=0
    var placed:Int=0
    var valid:Bool {
        (1...1_000_000_000).contains(id) && (0..<Town.districtLimit).contains(district) && outline.valid &&
        (extraction.map{specialization?.extractionChoices.contains($0)==true} ?? true) &&
        (yardLimit.map{$0.fits(BuildingAsset(base,edition ?? .local))} ?? true) &&
        specialization?.individual != true &&
        (pattern != .housingCourt || base.primary == .residential) &&
        base.primary != .civic && (specialization==nil || specialization?.primary==base.primary) &&
        (0...1_200_000).contains(roadCursor) && (0...20).contains(credits) && (0...100_000_000).contains(placed)
    }
}
enum ZoneTool:String,Sendable,CaseIterable {
    case singleParcel,streetSide,zoneBrush,zonePolygon,streetBlock
}
struct PlanningSelection:Sendable {
    var pattern:ResidentialPattern = .openStreet
    var production=ProductionDistrict()
    var fillYards=true,customYard=false
    var yardSize=IndustrialYard()
    func manualYard(_ asset:BuildingAsset)->IndustrialYard? {
        asset.use == .works && customYard && asset.specialization != .spaceport ? yardSize:asset.standardYard
    }
    func limit(_ base:Use)->IndustrialYard? {base.primary == .industrial && fillYards ? yardSize:nil}
    var programTab=false,inspectProduction=false
    var focus:SpecialUse?
    var extraction:Precinct?
    var commodity:Precinct? {extraction.flatMap{focus?.extractionChoices.contains($0)==true ? $0:nil}}
    var method:ZoneTool = .singleParcel
    var selected:Int?
    var active=true
    var scale:BuildingEdition?
    var outline=[V2]()
    var show=false
}
extension Town {
    var regions:[PlanningArea]{areas ?? []}
    func region(at point:V2)->PlanningArea? {
        regions.last(where:{$0.outline.contains(point)})
    }
    mutating func regulate(_ area:PlanningArea,land:Land)throws->([Lot],[Lot]) {
        guard area.valid,districts.indices.contains(area.district),area.outline.within(land.territory)
            else{throw Violation("invalidArea")}
        guard regions.count<256,!regions.contains(where:{$0.id==area.id}) else{throw Violation("capacity")}
        let selected=lots.indices.filter{
            lots[$0].wing==nil && lots[$0].leisureSite==nil && lots[$0].industry?.individual != true && lots[$0].seafood==nil && lots[$0].kind.primary==area.base.primary && area.outline.contains(lots[$0].center)
        }
        let old=selected.map{lots[$0]}
        try permit(area.specialization)
        if !selected.isEmpty{try designate(selected,as:area.specialization)}
        if let resource=area.extraction {
            for i in selected {lots[i].precinct=resource;lots[i].output=resource.resource}
        }
        if area.sector != nil {
            var mix=DistrictSupply()
            for i in selected {
                let next=mix.next(area,quotes:exchange.quotes)
                lots[i].output=next.product
                mix.include(lots[i])
            }
        }
        try commission(selected,program:area.production)
        for i in selected {lots[i].areaID=area.id}
        var parcels=regions
        var active=area
        if active.production?.family != nil {active.placed+=selected.filter{lots[$0].kind == .works}.count}
        parcels.append(active);areas=parcels
        return (old,selected.map{lots[$0]})
    }
    /// Evaluate a bounded rotating set of street frontages every six hours.
    /// Empty or saturated districts retain their designation for future roads.
    mutating func developSites(_ net:Network,_ graph:StreetGraph,land:Land)->Int {
        guard var list=areas,!list.isEmpty,hour%6==0,!graph.nodes.isEmpty else{return 0}
        let n=graph.nodes.count
        let first=lots.count
        var supply=[Int:DistrictSupply]()
        let balanced=Set(list.filter{$0.balancesIndustry}.map(\.id))
        if !balanced.isEmpty {
            for lot in lots {
                guard let id=lot.areaID,balanced.contains(id) else{continue}
                supply[id,default:DistrictSupply()].include(lot)
            }
        }
        var probes=0
        var parcels:ParcelIndex?
        let start=(hour/6)%list.count
        for r in 0..<list.count {
            let j=(start+r)%list.count
            if !list[j].growth {continue}
            var area=list[j]
            let lo=area.outline.low,hi=area.outline.high
            let later=list.dropFirst(j+1)
            let demand=exchange.demand?.byUse[area.specialization?.target ?? area.base] ?? 0.45
            // Pause even banked starts during a glut. Keep the small-area
            // allowance at normal demand but taper it as demand dries up.
            guard demand>0 else{continue}
            area.credits=min(16,area.credits+min(5,Float(area.outline.area/8000))*demand+min(0.16,demand))
            if area.credits>=1 {
                var candidates=0
                let size=min(2048,n)
                for _ in 0..<size {
                    if area.credits<1 || candidates>=12 || probes>=12_288 || lots.count-first>=18 {break}
                    let k=area.roadCursor%n
                    let node=graph.nodes[k]
                    area.roadCursor=(k+1)%n
                    let p=node.xyz.plane
                    probes+=1
                    if p.x<lo.x-60 || p.y<lo.y-60 || p.x>hi.x+60 || p.y>hi.y+60 {continue}
                    guard let s=graph.styles[node.road],s.kind != .rail,s.kind != .freeway else{continue}
                    for sign:Float in [-1,1] where area.credits>=1 && candidates<12 && lots.count-first<18 {
                        let a=p+node.normal*sign*(s.half+14)
                        guard area.outline.contains(a) else{continue}
                        if list.indices.dropFirst(j+1).contains(where:{list[$0].outline.contains(a)}){continue}
                        candidates+=1
                        // The same oriented footprint, frontage, ground and
                        // boundary checks used for hand placement. Add to
                        // the spatial index as each new lot is committed.
                        if parcels==nil {parcels=ParcelIndex(lots)}
                        let allocation=area.balancesIndustry ? supply[area.id,default:DistrictSupply()].allocation(in:area):nil
                        let choices:[BuildingEdition]
                        if let chosen=area.edition {choices=[chosen]}
                        else if allocation != nil {choices=[.local]}
                        else {
                            let h=hashF(nextID &* 619 &+ j &* 701)
                            choices=h<0.273 ? [.regional,.district,.local]:h<0.752 ? [.district,.local]:[.local]
                        }
                        let next=area.balancesIndustry ? supply[area.id,default:DistrictSupply()].next(area,quotes:exchange.quotes):nil
                        for variant in choices {
                            let project=BuildingAsset(next?.use ?? area.base,variant)
                            var plan=proposal(a,asset:project,district:area.district,net:net,streets:graph,
                                              land:land,parcels:parcels,boundary:area.outline,free:true,pattern:area.pattern)
                            if !plan.valid || later.contains(where:{$0.outline.intersects(Plot(plan.lot))}) {continue}
                            if cycling?.obstructs(plan.lot)==true {continue}
                            if area.yardLimit != nil {
                                plan.lot=fitYard(plan.lot,at:a,area:area,later:later,allocation:allocation,net:net,streets:graph,land:land,parcels:parcels)
                            }
                            do{try plan.lot.specialize(next?.use == .warehouse ? nil:area.specialization,hour:hour)}catch{continue}
                            if let resource=area.extraction {
                                plan.lot.precinct=resource
                                plan.lot.output=resource.resource
                            }
                            area.production?.apply(&plan.lot,step:area.placed)
                            if let next {plan.lot.output=next.product}
                            plan.lot.areaID=area.id
                            if area.balancesIndustry {supply[area.id,default:DistrictSupply()].include(plan.lot)}
                            lots.append(plan.lot);parcels?.add(plan.lot)
                            nextID+=1
                            area.credits-=1;area.placed+=1
                            break
                        }
                    }
                }
            }
            list[j]=area
            if probes>=12288 || lots.count-first>=18 {break}
        }
        areas=list
        return lots.count-first
    }
}
