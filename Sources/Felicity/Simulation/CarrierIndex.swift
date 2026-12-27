import Foundation
import CivicCore
import simd

struct HaulPath:Codable,Equatable,Sendable {
    var corridors:[Int32]
    var metres:Int
    var toll:Int
    var seconds:Float
    var valid:Bool {
        !corridors.isEmpty && corridors.count<=512 && corridors.allSatisfy{(0..<400000).contains($0)}
            && (0...1_000_000_000).contains(metres) && (0...100_000_000).contains(toll)
            && seconds.isFinite && (0...1e8).contains(seconds)
    }
    func open(_ states:[FelStream],fuel:UInt32=0)->Bool {
        for id in corridors where id<0 || id>=states.count || states[Int(id)].open==0 || states[Int(id)].fuelMask&fuel != 0{return false}
        return true
    }
    func roads(_ g:StreetGraph)->[Int] {
        var result=[Int]()
        for k in corridors where g.lanes.runs.indices.contains(Int(k)) {
            let id=g.lanes.runs[Int(k)].road
            if result.last != id {result.append(id)}
        }
        return result
    }
}
struct ServiceRoads:Sendable {
    var flows:[FelStream]
    init(_ graph:StreetGraph,closures:Set<Int>,volumes:[Int:Int],wear:[Int:Float],ignore:Bool=false) {
        flows=graph.lanes.runs.map{run in
            var f=FelStream()
            f.open=ignore || !closures.contains(run.road) ? 1:0
            f.friction=wear[run.road] ?? 0
            f.density=Float(volumes[run.road] ?? 0)/Float(max(1,run.lanes.count)*760)
            return f
        }
    }
    init(_ graph:StreetGraph,_ town:Town,rescue:Bool=false) {
        let lift=Set(town.lift.filter{$0.value}.keys)
        self.init(graph,closures:rescue ? lift:lift.union(town.incidents.keys),
                  volumes:town.fieldTraffic ?? [:],wear:town.wear)
        if !rescue {
            let zoning=graph.policies(town)
            zoning.incidents.apply(graph.lanes,to:&flows)
            if zoning.affected {for i in flows.indices {flows[i].fuelMask=UInt32(zoning.law(at:i))}}
            for hit in town.accidents ?? [] where flows.indices.contains(hit.corridor) && !hit.cleared {
                flows[hit.corridor].blocked |= UInt64(1) << (hit.lane&63)
            }
        }
    }
}
/// Shared immutable routing columns are rebuilt on a new network, any turn/class
/// policy change, and pressure-driven cache eviction. Closures only affect lookups.
final class CarrierIndex:@unchecked Sendable {
    final class Table:@unchecked Sendable {
        private let core:OpaquePointer
        let user:RoadUser
        let count:Int
        var bytes:Int {Int(fel_carrier_size(core))}
        init?(_ graph:StreetGraph,rules:[Int:Control],user:RoadUser,targets:[Int32],limit:Int){
            let (states,edges,_)=MobilityIndex.laneKernel(graph,rules:rules,user:user)
            let n=graph.lanes.runs.count
            guard let p=fel_carrier_create(states,Int32(states.count),edges,Int32(edges.count),Int32(n),Int64(limit)<<20) else{return nil}
            core=p;self.user=user;count=n
            fel_carrier_warm(p,targets,Int32(targets.count))
        }
        deinit{fel_carrier_destroy(core)}
        func route(_ from:Int,_ to:Int,_ streets:ServiceRoads,fuel:UInt32=0)->HaulPath? {
            guard from>=0,to>=0,from<count,to<count,streets.flows.count==count else{return nil}
            var summary=FelRoadCost()
            return withUnsafeTemporaryAllocation(of:Int32.self,capacity:512){path in
                let n=fel_carrier_route(core,streets.flows,Int32(from),Int32(to),fuel,path.baseAddress,512,&summary)
                guard n>0 else{return nil}
                return HaulPath(corridors:Array(path.prefix(Int(n))),metres:Int(summary.metres),toll:Int(summary.toll),seconds:summary.seconds)
            }
        }
    }
    private var tables=[RoadUser:Table]()
    private var applied=[Int:Control]()
    private var reduced=false
    private let lock=NSLock()
    var bytes:Int {lock.withLock{tables.values.reduce(0){$0+$1.bytes}}}
    func retire(_ pressure:Bool) {
        lock.withLock{tables.removeAll();reduced=pressure}
    }
    func table(_ graph:StreetGraph,rules:[Int:Control],user:RoadUser,targets:@autoclosure ()->[Int32])->Table?{
        lock.withLock {
            if rules != applied {tables.removeAll();applied=rules}
            if let t=tables[user]{return t}
            guard [.serviceVan,.freightTruck,.rescue,.publicBus,.cargoRail,.taxiCab].contains(user),!graph.lanes.lanes.isEmpty else{return nil}
            let limit=reduced ? 6:user == .freightTruck ? 56:user == .serviceVan ? 24:12
            let table=Table(graph,rules:rules,user:user,targets:targets(),limit:limit)
            tables[user]=table
            return table
        }
    }
}
extension StreetGraph {
    func corridor(_ lot:Lot)->Int {
        guard let n=address(lot) else{return -1}
        return Int(routing.vertex[n])
    }
}
