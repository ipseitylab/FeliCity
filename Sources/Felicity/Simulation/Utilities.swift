import Foundation
import simd
import CivicCore
import FelicityContracts

enum UtilityBand:Int,CaseIterable,Codable,Sendable {
    case electricity,drinking,sewer,heat,telemetry
    var title:String {["lowVoltage","potable","foulWater","districtHeat","fibre"][rawValue]}
    var unit:Double{self == .drinking || self == .sewer ? 1_000_000:1000}
}
struct Conduits:Codable,Equatable,Sendable {
    // kW per feeder, mm per pipe, Gbit/s per trunk.
    var high=24000,low=8700,diameter=325,drain=300,thermal=4800,fibre=35
    var valid:Bool {
        (0...250000).contains(high) && (0...100000).contains(low) && (0...2400).contains(diameter)
            && (0...2400).contains(drain) && (0...80000).contains(thermal) && (0...2000).contains(fibre)
    }
    static func standard(_ style:Section)->Conduits {
        switch style.kind {
        case .avenue:return Conduits(high:100000,low:28600,diameter:650,drain:700,thermal:18500,fibre:125)
        case .freeway:return Conduits(high:225000,low:36000,diameter:750,drain:750,thermal:42000,fibre:480)
        case .slip:return Conduits(high:60000,low:9700,diameter:400,drain:375,thermal:6900,fibre:45)
        case .rail:return Conduits(high:86000,low:13500,diameter:470,drain:410,thermal:10800,fibre:148)
        default:return Conduits()
        }
    }
}
extension Section {
    // Old plans can contain hand-sized services. Keep paid upgrades while
    // restoring any omitted networks to the integrated gallery minimum.
    var pipes:Conduits {
        let c=Conduits.standard(self)
        guard let d=ducts else{return c}
        return Conduits(high:max(c.high,d.high),low:max(c.low,d.low),diameter:max(c.diameter,d.diameter),
                        drain:max(c.drain,d.drain),thermal:max(c.thermal,d.thermal),fibre:max(c.fibre,d.fibre))
    }
}

enum Generation:String,CaseIterable,Codable,Sendable {
    case gasTurbine,coalPlant,oilPlant,nuclearPlant,windFarm,photovoltaic,updraft,hydroelectric,geothermal,oceanThermal,incineration
    var feed:Product? {
        switch self {
        case .oilPlant:return .oil
        case .gasTurbine:return .petrochemical
        case .coalPlant:return .coal
        default:return nil
        }
    }
}
enum Intake:String,CaseIterable,Codable,Sendable {case well,pump,storageTower,desalination}
enum Treatment:String,CaseIterable,Codable,Sendable {case conventional,ecoFilter,inlandTreatment,trashBoat}
enum HeatingPlant:String,CaseIterable,Codable,Sendable {case boiler,geothermalHeat,heatPump}
enum WasteFacility:String,CaseIterable,Codable,Sendable {case collectionDepot,landfill,sorting,transferStation,incinerator,recovery}
struct Engineering:Codable,Equatable,Sendable {
    var generator:Generation = .gasTurbine
    var intake:Intake = .well
    var treatment:Treatment = .conventional
    var heating:HeatingPlant = .boiler
    var waste:WasteFacility = .collectionDepot
    var transceiver:ExchangeNode?
    var phone:ExchangeNode {get{transceiver ?? .urbanNR}set{transceiver=newValue}}
    var tap:V2?
    var autoTap:Bool?
    var receivingLevel:Float?
    var capacity=100
    var transformer=7200
    var autonomous=false
    var valid:Bool {
        (-2500...3500).contains(receivingLevel ?? 0) && (0...150).contains(capacity) && (0...150000).contains(transformer) &&
        (tap.map{abs($0.x)<WorldScale.half && abs($0.y)<WorldScale.half} ?? true)
    }
}
struct Availability:Codable,Equatable,Sendable {
    var electric:Float=0,water:Float=0,pressure:Float=0,drain:Float=0,heat:Float=0,signal:Float=0
    var storage:Int64=0,stock:Int64=0
    var exported:Int64=0
    var outage=0
    var network:RadioAccess?
    // A radio and a wired drop share upstream capacity, but losing one
    // does not cause the other to disappear from the building's survey.
    var fixedAccess:Float?
    var fixedKbps:Int?
    var businessAccess:Float { max(signal,fixedAccess ?? 0) }
    var valid:Bool {
        (0...100_000_000).contains(outage) && (0...1_000_000_000_000_000_000).contains(exported)
        && network?.valid != false && (0...200_000_000).contains(fixedKbps ?? 0)
        && [electric,water,pressure,drain,heat,signal,fixedAccess ?? 0].allSatisfy{(0...1).contains($0)}
        && (0...10_000_000_000).contains(storage) && (0...1_000_000_000_000).contains(stock)
    }
}
extension Lot {
    var engineer:Engineering {
        if let plant{return plant}
        var e=Engineering()
        if kind == .solar {e.generator = .photovoltaic}
        if kind == .wind {e.generator = .windFarm}
        if kind == .transformer {e.transformer=15800}
        return e
    }
}
struct GridExchange:Codable,Equatable,Sendable {
    var road=0
    var powerBuy=0,powerSell=0,waterBuy=0,wasteExport=0
    var independent:Bool?
    var valid:Bool {
        road>=0 && road<1_000_000_000 && (0...250000).contains(powerBuy) && (0...250000).contains(powerSell)
          && (0...5000).contains(waterBuy) && (0...5000).contains(wasteExport)
    }
}
extension Town {
    /// Old versions copied default player-gate imports into a single
    /// road treaty. Count such mirrors once. Explicit contracts remain additive.
    var utilityContract:GridExchange {
        var contract=treaties ?? GridExchange()
        if contract.independent != true {
            for gate in gateways ?? [] where gate.corridor==nil && gate.road==contract.road {
                if gate.mode == .powerTie && contract.powerBuy==gate.mode.throughput {contract.powerBuy=0}
                if gate.mode == .pipeTie && contract.waterBuy==gate.mode.throughput {contract.waterBuy=0}
            }
            contract.independent=true
        }
        return contract
    }
}
struct RoutingGrid:Sendable {
    var ducts=[FelConduit]()
    var links=[ServiceLink]()
    var fibre=[Bool](),peers=[Int:Int64]()
    var trunkMetres:Float=0
    var vertex=[Int32]()
    var count=0
    var exits=[Int:Int]()
    init(){}
    init(_ graph:StreetGraph) {
        let lanes=graph.lanes
        let n=lanes.runs.count
        count=lanes.junctions.count+n
        vertex=Array(repeating:-1,count:graph.nodes.count)
        for (i,r) in lanes.runs.enumerated() {
            guard let style=graph.styles[r.road],let base=graph.first[r.road],let length=graph.size[r.road] else{continue}
            let c=style.pipes
            trunkMetres+=max(0,r.end-r.start)
            // Darcy losses and a design velocity ceiling. Capacity is rounded down to mL/hour.
            let d=Double(max(1,(r.end-r.start)*0.5))
            func pipe(_ mm:Int,gravity:Bool)->Int64{
                if mm==0{return 0}
                let diameter=Double(mm)*0.001,area=diameter*diameter*Double.pi/4
                let velocity=min(gravity ? 1.2:2.2,sqrt(2*9.81*max(0.6,d*0.0015)*diameter/(0.032*d)))
                return Int64(area*velocity*3_600_000_000)
            }
            let supply=pipe(c.diameter,gravity:false),sewer=pipe(c.drain,gravity:true)
            for k in [r.from,r.to] where k>=0 {
                let line=FelConduit(u:Int32(i),v:Int32(k+n),road:Int32(r.road),length:Int32(d),
                                    high:Int64(c.high)*1000,low:Int64(c.low)*1000,water:supply,sewer:sewer,
                                    heat:Int64(c.thermal)*1000,data:Int64(c.fibre)*1_000_000)
                ducts.append(line)
            }
            // A turnaround closes the vehicle graph only. The utility
            // gallery still has an outside endpoint at this chainage.
            if r.from<0 || r.to<0 || lanes.junctions[r.from].node.returnPoint == .turningHead ||
                lanes.junctions[r.to].node.returnPoint == .turningHead {exits[r.road]=i}
            // Stamp frontage samples only in this run, using a lower bound search for the start.
            func paintRange(_ a:Float,_ b:Float) {
                var lo=base,hi=base+length
                while lo<hi {let mid=(lo+hi)/2;if lanes.station[mid]+0.01<a {lo=mid+1}else{hi=mid}}
                var k=lo
                while k<base+length && lanes.station[k]<=b+0.01 {vertex[k]=Int32(i);k+=1}
            }
            paintRange(r.start,min(r.length,r.end))
            if r.end>r.length {paintRange(0,r.end-r.length)}
        }
        communalMains(graph)
        fibreNetwork(graph)
    }
    func address(_ index:Int?)->Int? {
        guard let k=index,vertex.indices.contains(k),vertex[k]>=0 else{return nil}
        return Int(vertex[k])
    }
}
struct UtilityAudit:Codable,Equatable,Sendable {
    var capacity:Int64=0,requested:Int64=0,used:Int64=0,lost:Int64=0
    var imported:Int64=0,exported:Int64=0,generated:Int64=0
    var constrained=0,unserved=0,depth=0,passes=0
    var residual:Int64{generated+imported-exported-lost-used}
    init(){}
    init(_ a:FelServiceAudit){
        capacity=a.capacity;requested=a.requested;used=a.consumed;lost=a.networkLoss
        imported=a.imported;exported=a.exported;generated=a.injected
        constrained=Int(a.saturated);unserved=Int(a.blocked);depth=Int(a.shortestSupply);passes=Int(a.iterations)
    }
}
struct NetworkTotals:Codable,Equatable,Sendable {
    var bands=Array(repeating:UtilityAudit(),count:5)
    var pumped:Int64=0,well:Int64=0,infiltration:Int64=0,evaporated:Int64=0
    var recycled:Int64=0,discharged:Int64=0,overflow:Int64=0,processed:Int64=0
    var starting:Int64=0,closing:Int64=0,initialSewage:Int64=0,endingSewage:Int64=0
    var storageDelta:Int64=0,leaks:Int64=0,flushed:Int64=0,paid:Int64=0,fees:Int64=0
    var returns:Int64=0
    var runoff,reclaimed:Int64?
    var connectivity:Connectivity?
    var fireProtected,policeProtected:Int?
    subscript(band:UtilityBand)->UtilityAudit {get{bands[band.rawValue]}set{bands[band.rawValue]=newValue}}
    var residual:Int64 {
        let opening=starting+initialSewage+infiltration+pumped+self[.drinking].imported+(runoff ?? 0)
        return closing+endingSewage+storageDelta-opening
        + evaporated+discharged+overflow+leaks+self[.sewer].imported
    }
}
struct UtilityPass:Sendable {
    var values:[FelSupply]
    var edges:[Int64]
    var audit=UtilityAudit()
    init(_ grid:RoutingGrid) {
        values=Array(repeating:FelSupply(),count:grid.count)
        edges=Array(repeating:0,count:grid.ducts.count)
    }
    mutating func execute(_ grid:RoutingGrid,_ band:UtilityBand)throws {
        guard !values.isEmpty else{return}
        guard grid.count<=524288,edges.count<=1048576 else{throw Violation("capacity")}
        var result=FelServiceAudit()
        let ok=fel_utility(grid.ducts,Int32(edges.count),&values,Int32(grid.count),Int32(band.rawValue),&edges,&result)
        guard ok==1 else{throw Violation("gridAudit")}
        audit=UtilityAudit(result)
        guard audit.residual==0 else{throw Violation("gridAudit")}
    }
    func ratio(_ i:Int,priority:Bool=false)->Float{
        let p=values[i]
        let n=priority ? p.essential:p.ordinary
        return n==0 ? 1:clamp(Float(priority ? p.priorityMet:p.served)/Float(n),0,1)
    }
}
struct MeteredLine:Sendable {
    var electric:Int64=0,drink:Int64=0,drain:Int64=0,heat:Int64=0,signal:Int64=0
    var strain:Float=0
}
struct PipeReadings:Codable,Sendable {
    var byRoad=[Int:MeteredLine]()
    init(){}
    init(from decoder:Decoder)throws{}
    func encode(to encoder:Encoder)throws{var c=encoder.singleValueContainer();try c.encode(1)}
}
struct DrawWater:Codable,Equatable,Sendable {
    var point:V2
    var amount:Int64
    var contaminant:Float
}
extension Land {
    mutating func meterWater(_ order:DrawWater) {
        let p=order.point
        func apply(_ fluid:inout V4,_ area:Float){
            let delta=Float(order.amount)*0.000001/area
            if delta<0 {
                let old=fluid.x
                let new=max(0,old+delta)
                fluid=old>0 ? fluid*(new/old):V4.zero
            }else{
                fluid.x+=delta;fluid.w+=max(0,order.contaminant)*delta
            }
        }
        if RegionalGrid.inCore(p) {apply(&water[Self.index(p)],Self.dx*Self.dx)}
        else {
            let key=RegionalGrid.page(p)
            let surface=GroundSurface(self)
            outerWater.activate(key,height:surface.height)
            if outerWater.blocks[key] != nil {
                apply(&outerWater.blocks[key]![RegionalWater.cell(p,key:key)],64)
                outerWater.revision &+= 1
            }
        }
    }
}
