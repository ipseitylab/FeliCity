import simd
import Foundation
import FelicityContracts

/// Street-facing parcel. Z points from the back yard toward the street.
struct Plot:Sendable {
    let center,x,z,half:V2
    init(center:V2,axis:V2,half:V2){self.center=center;x=axis;z=perp(axis);self.half=half}
    init(_ lot:Lot){
        center=lot.center;x=lot.tangent;z=perp(x);half=lot.footprint*0.5
    }
    var corners:[V2] {
        let u=x*half.x,v=z*half.y
        return [center-u-v,center+u-v,center+u+v,center-u+v]
    }
    func contains(_ p:V2,extra:Float=0)->Bool {
        let d=p-center
        return abs(dot(d,x))<=half.x+extra && abs(dot(d,z))<=half.y+extra
    }
    func distanceToBoundary(_ p:V2)->Float {
        let d=p-center
        let outside=abs(V2(dot(d,x),dot(d,z)))-half
        return max(outside.x,outside.y)
    }
    func extent(_ u:V2)->Float {abs(dot(x,u))*half.x+abs(dot(z,u))*half.y}
    func overlaps(_ other:Plot,clearance:Float=1)->Bool {
        let d=other.center-center
        for axis in [x,z,other.x,other.z] {
            if abs(dot(d,axis))>=extent(axis)+other.extent(axis)+clearance {return false}
        }
        return true
    }
    func touches(_ a:V2,_ b:V2,margin:Float)->Bool {
        let v=(b-a)*0.5,d=a+v-center
        let n=perp(unit(v))
        if abs(dot(d,x))>half.x+abs(dot(v,x))+margin || abs(dot(d,z))>half.y+abs(dot(v,z))+margin {return false}
        return abs(dot(d,n))<=extent(n)+margin
    }
    func obstructed(by net:Network,except road:Int=0)->Bool{
        let reach=Int(ceil((length(half)+64)/32))
        let key=Network.key(center)
        for y in -reach...reach {for x in -reach...reach {
            guard let row=net.cells[key+x+y*2048] else{continue}
            for s in row {
                let delta:Float=s.road==road ? 0.06:0.92
                if touches(s.a.plane,s.b.plane,margin:s.half+delta) {return true}
            }
        }}
        return false
    }
}

/// One bounded spatial query per pointer event, also on large maps. Indices
/// refer only to the immutable town from which this index was constructed.
struct ParcelIndex:Sendable {
    var waterPlants=[Int]()
    private(set) var landmarks=[LeisureSite:Int]()
    private(set) var institutions=[Use:Int]()
    var cells=[Int:[Int]]()
    var count=0
    private(set) var largestRadius:Float=0
    static func key(_ point:V2)->Int {Int(floor(point.x/48))+4096*Int(floor(point.y/48))}
    init(){}
    init(_ lots:[Lot]){
        for l in lots {
            if l.kind == .waterworks || l.kind == .treatment || l.kind == .power {waterPlants.append(count)}
            add(l)
        }
    }
    mutating func add(_ lot:Lot){
        if let site=lot.leisureSite,site.unique {landmarks[site]=lot.id}
        if lot.kind.uniqueInstitution {institutions[lot.kind]=count}
        let center=lot.center
        largestRadius=max(largestRadius,length(lot.footprint)*0.5)
        cells[Self.key(center),default:[]].append(count);count+=1
    }
    func overlaps(_ plot:Plot,_ lots:[Lot],excluding:Int?=nil)->Bool {
        let k=Self.key(plot.center)
        let reach=max(1,Int(ceil((length(plot.half)+largestRadius+2)/48)))
        for y in -reach...reach {for x in -reach...reach {
            guard let items=cells[k+x+4096*y] else{continue}
            for i in items where lots.indices.contains(i) {
                if lots[i].id != excluding && plot.overlaps(Plot(lots[i])) {return true}
            }
        }}
        return false
    }
}
struct BuildingProposal:Sendable {
    var accessRoads=[Road]()
    var lot:Lot
    var issue:String?
    var cost:Int64
    var base:Float
    var valid:Bool {issue==nil}
}
extension Town {
    func proposal(_ p:V2,asset:BuildingAsset,district:Int,net:Network,streets:StreetGraph,land:Land,
                  parcels:ParcelIndex?=nil,boundary:Boundary?=nil,free:Bool=false,relocating:Lot?=nil,pattern:ResidentialPattern?=nil,yard:IndustrialYard?=nil)->BuildingProposal {
        let movingID=relocating?.id
        var lot=relocating ?? asset.makeLot(id:nextID,at:p,road:0,district:district,born:hour)
        guard abs(p.x)<=WorldScale.half,abs(p.y)<=WorldScale.half else{
            if !lot.center.x.isFinite || !lot.center.y.isFinite {lot.center = .zero}
            return BuildingProposal(lot:lot,issue:"tileBoundary",cost:0,base:0)
        }
        if movingID==nil && pattern == .housingCourt && lot.kind.primary == .residential {lot.pattern=pattern}
        let yard=asset.specialization == .spaceport ? asset.standardYard:yard
        if movingID==nil,let yard {
            guard yard.fits(asset) else{return BuildingProposal(lot:lot,issue:"invalidArea",cost:0,base:0)}
            lot.yard=yard
        }
        let cost=movingID==nil ? (lot.compound?.construction(asset.price) ?? asset.price)+(yard?.extraCost(asset) ?? 0):0
        var issue=siteIssue(p,lot:&lot,district:district,net:net,streets:streets,land:land,parcels:parcels,
                            boundary:boundary,relocating:movingID)
        if issue==nil && !free && !unlimited && balance<cost {issue="funds"}
        return BuildingProposal(lot:lot,issue:issue,cost:cost,base:lot.buildingGrade(land,on:streets)+0.16)
    }

    /// Map generation and player construction check the same parcel in place.
    /// Passing only the moving ID avoids copying whole lots on worker stacks.
    func siteIssue(_ p:V2,lot:inout Lot,district:Int,net:Network,streets:StreetGraph,land:Land,
                   parcels:ParcelIndex?,boundary:Boundary?=nil,relocating:Int?=nil)->String? {
        guard relocating != nil || (lots.count<Town.lotLimit && (1..<999_999_999).contains(nextID)),
              districts.indices.contains(district) else{return "capacity"}
        if let issue=institutionIssue(lot.kind,parcels:parcels,relocating:relocating) {return issue}
        if let site=lot.leisureSite,site.unique {
            let existing:Int?
            if let parcels,parcels.count==lots.count {existing=parcels.landmarks[site]}
            else {existing=lots.firstIndex{$0.leisureSite==site}.map{lots[$0].id}}
            if let existing,existing != relocating {return "landmarkLimit"}
        }
        guard let i=streets.closest(p,limit:max(64,lot.footprint.y*0.5+36),frontage:true) else{return "streetNeeded"}
        let n=streets.nodes[i]
        guard let style=streets.styles[n.road],style.kind != .rail,style.kind != .freeway,style.kind != .slip,style.profile != .bridge else{return "streetNeeded"}
        let side:Float=dot(p-n.xyz.plane,n.normal)<0 ? -1:1
        let facing=perp(n.normal)*side
        let center=n.xyz.plane+n.normal*side*(style.half+lot.footprint.y*0.5+2.6)
        lot.center=center;lot.tangent=facing;lot.road=n.road;lot.index=n.index
        lot.district=jurisdiction(center,fallback:district)
        lot.attachWater(land)
        if let zone=style.zoning,zone==0 || (zone==1 && side>0) || (zone==2 && side<0){return "streetNeeded"}
        let site=Plot(lot)
        let corners=site.corners
        guard boundary?.encloses(site) != false && corners.allSatisfy({land.territory.owns($0,margin:1.2)}) else{return "tileBoundary"}
        let level=land.h(center)
        guard level>0.4,land.depth(center)<0.13 else{return "assetWater"}
        for v in corners + [center+site.x*site.half.x,center-site.x*site.half.x,center+site.z*site.half.y,center-site.z*site.half.y] {
            guard land.depth(v)<0.13,land.h(v)>0.08 else{return "assetWater"}
            if abs(land.h(v)-level)>5.6 {return "assetSlope"}
        }
        if lot.leisureSite?.waterfront == true && !site.facesWater(land) {return "venueNeedsCoast"}
        if lot.compound != nil || lot.yard != nil || lot.leisureSite != nil || lot.fullSizeStadium==true {
            for x in stride(from:-site.half.x,through:site.half.x,by:6) {
                for z in stride(from:-site.half.y,through:site.half.y,by:6) {
                    let v=site.center+site.x*x+site.z*z
                    if land.depth(v)>=0.13 || land.h(v)<=0.08 {return "assetWater"}
                    if abs(land.h(v)-level)>5.6 {return "assetSlope"}
                }
            }
        }
        if site.obstructed(by:net,except:n.road) {return "assetRoad"}
        if let harbor {
            if harbor.parts.contains(where:{site.overlaps($0.plot)}){return "plotOccupied"}
            if let id=relocating,harbor.parts.contains(where:{$0.port==id && distance($0.center,center)>=860}) {return "harborPickPort"}
        }
        if metro?.stations.values.contains(where:{$0.servesHouse && $0.plot.overlaps(site)})==true {return "plotOccupied"}
        if let parcels,parcels.count==lots.count {
            if parcels.overlaps(site,lots,excluding:relocating) {return "plotOccupied"}
        }else if lots.contains(where:{$0.id != relocating && site.overlaps(Plot($0))}){
            return "plotOccupied"
        }
        if let campuses,!campuses.isEmpty {
            for c in campuses where c.flights?.pavements.contains(where:{$0.plot.overlaps(site)})==true {return "plotOccupied"}
            if lots.contains(where:{$0.id != relocating && $0.wing?.approach?.intersects(site)==true}) {return "driveOccupied"}
        }
        return nil
    }
}

extension Studio {
    var selectedAsset:BuildingAsset {
        if let site=library.leisureSite,site.plan.use==use,planning.focus==nil {return BuildingAsset(site)}
        return use == .telecom ? BuildingAsset(use,transmitter.grade,radio:transmitter):BuildingAsset(use,edition,branch:planning.focus)
    }
    var showBuilding:Bool {tool == .city && (action == .site || movingSite != nil || estateBuilding) && !showAtlas && !showMaps && !busy}
    func projectSite(_ p:V2)->BuildingProposal {
        if let id=movingSite,let target=city.town.relocation(id,at:p,land:city.land,net:built.net,graph:built.streets,index:built.geometry.cache.parcels) {return target}
        if estateBuilding,let current=activeEstate {return blueprint(p,current)}
        var result=city.town.proposal(p,asset:selectedAsset,district:district,net:built.net,
                                     streets:built.streets,land:city.land,parcels:built.geometry.cache.parcels,pattern:planning.housingStyle(use),yard:planning.manualYard(selectedAsset))
        if let special=selectedAsset.specialization {
            do{try result.lot.specialize(special,hour:city.town.hour)}catch{result.issue="zoneMismatch"}
            result.cost+=special.premium
            if let key=special.unlock,!city.town.allows(key) {result.issue="zoneLocked"}
            if !city.town.unlimited && city.town.balance<result.cost {result.issue="funds"}
        }
        if let production=planning.production.applicable(to:use,branch:planning.focus) {
            production.apply(&result.lot,step:0)
            result.cost+=production.equipment?.investment ?? 0
            if !city.town.unlimited && city.town.balance<result.cost {result.issue="funds"}
        }
        if let permit=detailing.permit,permit.asset==selectedAsset {permit.apply(&result.lot)}
        result.base=result.lot.buildingGrade(city.land,on:built.streets)+0.16
        return result
    }
}
