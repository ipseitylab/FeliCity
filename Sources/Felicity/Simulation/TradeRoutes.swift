import Foundation
import simd
import CivicCore

enum ExternalMode:String,CaseIterable,Codable,Sendable {
    case highwayGate,passengerRail,freightTerminal,seaLane,airCorridor,powerTie,pipeTie
    var throughput:Int {
        switch self {
        case .highwayGate:520
        case .passengerRail:920
        case .freightTerminal:1900
        case .seaLane:3100
        case .airCorridor:340
        case .powerTie:36000
        case .pipeTie:1200
        }
    }
    var goods:Bool {self == .highwayGate || self == .freightTerminal || self == .seaLane || self == .airCorridor}
}
struct OutsideLink:Codable,Equatable,Sendable {
    /// Reserve room for the map's 48 possible highways and a generated
    /// through road. Repairing a full player roster must not evict a port or
    /// a railway, or leave a repaired city unable to save again.
    static func withinCapacity(_ list:[OutsideLink]?)->Bool {
        guard let list,list.count>128 else{return true}
        return list.count<=128+48+3 && list.lazy.filter{$0.mode != .highwayGate}.count<=128
    }
    var id:Int,mode:ExternalMode,road:Int,far:Bool
    var corridor:[V2]?
    var terminal:Int?
    var quayManaged:Bool?
    var railGate:Int?
    var capacity=100,inbound=true,export=true,enabled=true
    var lastIn=0,lastOut=0
    var valid:Bool {
        (1...1_000_000_000).contains(id) && ((1...1_000_000_000).contains(road) || (road==0 && (corridor?.count ?? 0)>=2)) && (0...300).contains(capacity)
        && ((corridor?.count ?? 0)<=64 && corridor?.allSatisfy({abs($0.x)<=16384 && abs($0.y)<=16384}) != false)
        && (0...1_000_000_000).contains(terminal ?? 0) && min(lastIn,lastOut)>=0 && max(lastIn,lastOut)<=Int32.max
        && (railGate.map{(1...1_000_000).contains($0) && road==0 && mode == .passengerRail} ?? true)
    }
    func node(_ g:StreetGraph)->Int? {
        guard let start=g.first[road],let count=g.size[road],count>0 else{return nil}
        return far ? start+count-1:start
    }
    var limit:Int {enabled ? (railGate != nil ? min(lastIn,mode.throughput*capacity/100):road>0 ? mode.throughput*capacity/100:0):0}
}
struct FreightPolicy:Codable,Equatable,Sendable {
    var tariff=3
    var exportDuty=1
    var exports=true
    var localFirst=true
    var protectedStock=24
    var transportRate=16
    var valid:Bool {
        (0...35).contains(tariff) && (0...35).contains(exportDuty) && (8...160).contains(protectedStock)
            && (0...120).contains(transportRate)
    }
}
struct TradeConditions:Sendable {
    var hour:Int
    var fiscal=FiscalPolicy()
    var tax=10
    var meanTax:Float=9
    var registration:Float=0
    var legalCertainty:Float=0
    var referenceRate=565
    // Annual basis points. Unsecured working capital adds a 3–8 pp spread.
    var loanRate:Int {referenceRate+300+Int(((1-clamp(legalCertainty,0,1))*500).rounded())}
    var population=0
    var actual=false
    var stationPayroll:Int64=0
    var rules=[Int:Control]()
    var links=[OutsideLink]()
    var roads:ServiceRoads
    var fleet=FleetSelection()
    var precinctRanks=[Precinct:Int]()
    var month=0
    var marine=[Int:[SeaCapacity]]()
    var air=[Int:[AirCapacity]]()
    var fishing=Set<Int>()
    var portals=[Int:Int]()
    var soil:[Float]?
    var deposits=SurfaceAtlas()
    var geology:ResourceSurvey?
    init(hour:Int,graph:StreetGraph,lots:[Lot]){
        self.hour=hour
        roads=ServiceRoads(graph,closures:[],volumes:[:],wear:[:])
        population=lots.reduce(0){$0+$1.residents}
        actual=false
    }
    init(_ graph:StreetGraph,_ town:Town,households:Bool){
        registration=town.business?.facilities.registry ?? 0
        legalCertainty=town.business?.city.law ?? 0
        referenceRate=town.creditTerms
        fleet=town.pool
        hour=town.hour;fiscal=town.fiscalPolicy ?? FiscalPolicy();tax=town.tax
        meanTax=Float(town.districts.reduce(0){$0+$1.tax})/Float(max(1,town.districts.count))
        stationPayroll=town.screeners?.payroll ?? 0
        actual=households;rules=town.rules;population=town.population;roads=ServiceRoads(graph,town)
        links=town.gateways ?? []
        if let h=town.harbor {
            fishing=Set(h.parts.filter{$0.kind == .fishingDock || $0.kind == .netFarm}.map(\.port))
            marineQuota(town)
        }
        airQuota(town)
        month=(hour/(24*30))%12
        for p in Precinct.allCases where p.resource != nil {precinctRanks[p]=town.market.stars(p)}
        for i in links.indices {
            if links[i].railGate != nil {continue}
            links[i].lastIn=0;links[i].lastOut=0
            let link=links[i]
            if let terminal=link.terminal {
                guard let l=town.lots.first(where:{$0.id==terminal}),l.active,l.reliability>0.15 else{continue}
                let k=graph.corridor(l)
                if k>=0 {portals[link.id]=k}
            } else if let at=link.node(graph),let k=graph.routing.address(at) {
                portals[link.id]=k
            }
        }
    }
}
struct FreightQuota {
    var link:OutsideLink
    var corridor:Int
    var inbound:Int,outbound:Int
    var routes:[SeaCapacity]?
    var air:[AirCapacity]?
}
struct CargoOrder {
    var item:Product
    var site:Int
    var wanted:Int
    var reserve:Int
}
struct OfferIndex {
    var list=[Product:[Int]]()
    var bins=[Product:[Int:[Int]]]()
    var available=[Product:Int]()
    private var amount=[Int]()
    private var clearance=[Product:[Int:Int]]()
    func units(_ item:Product,at i:Int)->Int {clearance[item]?[i] ?? amount[i]}
    mutating func ship(_ item:Product,count:Int,from i:Int) {
        if clearance[item]?[i] != nil {clearance[item]?[i]?-=count}
        else {amount[i]-=count}
        available[item,default:0]-=count
    }
    static func cell(_ p:V2)->Int {Int(floor(p.x/448))+Int(floor(p.y/448))*128}
    init(_ lots:[Lot],policy:FreightPolicy) {
        amount=Array(repeating:0,count:lots.count)
        for i in lots.indices {
            let l=lots[i]
            guard l.trading && l.active && l.reliability>0.09,l.enterprise?.solvent != false else{continue}
            let item=l.product
            let key=Self.cell(l.center)
            // Retooling keeps stock and in-flight title intact. Surplus from
            // a former line is sold to other businesses at a clearance price.
            if !l.stock.isEmpty {
                let inputs=l.linkedInputs
                for (part,n) in l.stock where n>0 && part != item && !inputs.contains(part) {
                    list[part,default:[]].append(i)
                    bins[part,default:[:]][key,default:[]].append(i)
                    clearance[part,default:[:]][i]=n
                    available[part,default:0]+=n
                }
            }
            let n=(l.stock[item] ?? 0)-(l.isBuffer ? policy.protectedStock/3:0)
            if n<=0 || l.storefront || item.fixedSite {continue}
            list[item,default:[]].append(i)
            bins[item,default:[:]][key,default:[]].append(i)
            amount[i]=n;available[item,default:0]+=n
        }
    }
    func candidates(for request:CargoOrder,lots:[Lot],streets:StreetGraph,policy:FreightPolicy)->[Int] {
        guard let source=list[request.item],available[request.item,default:0]>0 else{return []}
        let site=lots[request.site],item=request.item
        var picks=[(Float,Int)]()
        let group=streets.component[site.road]
        func consider(_ i:Int) {
            let l=lots[i],n=units(item,at:i)
            if n<=0 || i==request.site || (!item.digital && streets.component[l.road] != group) || site.isBuffer && l.isBuffer{return}
            let d=distance(l.center,site.center)
            var score=d+Float(max(0,request.wanted-n))*6
            if site.owner>0 && l.owner==site.owner {score*=0.72}
            if l.product != item {score*=0.61}
            else if l.isBuffer {score*=0.78}
            if l.district != site.district {
                if site.procurement == .districtContracts {score+=1450}
                else if policy.localFirst {score+=225}
            }
            if picks.count<5 || score<picks.last!.0 {
                let whereTo=picks.firstIndex{$0.0>score || $0.0==score && $0.1>i} ?? picks.count
                picks.insert((score,i),at:whereTo)
                if picks.count>5 {picks.removeLast()}
            }
        }
        if source.count>19,let groups=bins[item] {
            let base=Self.cell(site.center)
            for z in -1...1 {for x in -1...1 {
                if let candidates=groups[base+z*128+x] {for k in candidates {consider(k)}}
            }}
        }
        if picks.isEmpty {for i in source {consider(i)}}
        return picks.map{$0.1}
    }
}
struct ShippingDesk {
    var table:CarrierIndex.Table?
    let stations:[Int]
    let indices:[Int:Int]
    let calendar:TradeConditions
    let bypass:UInt32
    var power=[Int:UInt32]()
    var gates=[FreightQuota]()
    var policy:FreightPolicy
    init(_ lots:[Lot],graph g:StreetGraph,conditions c:TradeConditions,policy:FreightPolicy) {
        self.policy=policy
        bypass=c.fleet.accessMask(.freightDuty)
        var map=[Int:Int](),addresses=[Int](),needs=[Int32]()
        map.reserveCapacity(lots.count);addresses.reserveCapacity(lots.count)
        for i in lots.indices {
            let l=lots[i],key=g.corridor(l)
            addresses.append(key);map[l.id]=i
            if l.fleet?.enabled[.freightDuty] != nil {power[i]=c.fleet.accessMask(.freightDuty,lot:l)}
            if key>=0 && (l.storefront || l.isBuffer || l.provision && !l.recipe.isEmpty) {
                needs.append(Int32(key))
            }
        }
        stations=addresses;indices=map;calendar=c
        for link in c.links where link.enabled && link.mode.goods {
            guard let target=c.portals[link.id],c.roads.flows.indices.contains(target),
                c.roads.flows[target].open != 0 else{continue}
            needs+=Array(repeating:Int32(target),count:4)
            gates.append(FreightQuota(link:link,corridor:target,inbound:link.inbound ? link.limit:0,outbound:link.export ? link.limit:0,routes:c.marine[link.id],air:c.air[link.id]))
        }
        table=g.carriers.table(g,rules:c.rules,user:.freightTruck,targets:needs)
    }
    func mask(_ seller:Int?)->UInt32 {seller.flatMap{power[$0]} ?? bypass}
    func connection(_ start:Int,_ end:Int,seller:Int?=nil)->HaulPath? {
        let fuel=mask(seller)
        if fuel == .max {return nil}
        return table?.route(start,end,calendar.roads,fuel:fuel)
    }
    func gateway(_ g:StreetGraph,site:Int,outward:Bool,item:Product)->(Int,HaulPath)? {
        let key=stations[site]
        if key<0 || key>=g.lanes.centroids.count {return nil}
        let point=g.lanes.centroids[key]
        var shortlist=[(Float,Int)]()
        for i in gates.indices {
            let gate=gates[i]
            guard (outward ? gate.outbound:gate.inbound)>0,gate.handles(item,outward:outward) else{continue}
            let score=distance_squared(g.lanes.centroids[gate.corridor],point)
            if shortlist.count<4 || score<shortlist.last!.0 {
                let whereTo=shortlist.firstIndex{$0.0>score} ?? shortlist.count
                shortlist.insert((score,i),at:whereTo)
                if shortlist.count>4 {shortlist.removeLast()}
            }
        }
        for (_,i) in shortlist {
            let k=gates[i].corridor
            if let path=outward ? connection(key,k,seller:site):connection(k,key) {return (i,path)}
        }
        return nil
    }
}
