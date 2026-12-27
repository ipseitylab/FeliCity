import Foundation
import simd

struct Consignment:Codable,Equatable,Sendable {
    let order,stop:Int
}
extension DriverState {
    func drop(_ id:Int)->Int? {
        if id==deliveryID{return unloading ?? 1}
        return consignments?.first(where:{$0.order==id})?.stop
    }
    var validDrops:Bool {
        if let deliveryID,!(1..<2_000_000_000).contains(deliveryID) {return false}
        if let unloading,deliveryID==nil || !(1...2).contains(unloading) {return false}
        if let operatorID,!(1...Int(Int32.max)).contains(operatorID) {return false}
        if let courierID,deliveryID==nil || !(1...Int(Int32.max)).contains(courierID) {return false}
        guard let drops=consignments else{return true}
        guard let deliveryID,let unloading,(1...2).contains(unloading),
              !drops.isEmpty,drops.count<8,!drops.contains(where:{$0.order==deliveryID}),
              Set(drops.map(\.order)).count==drops.count else{return false}
        var last=unloading
        for d in drops {
            if d.stop<last || d.stop>last+1 || !(1..<2_000_000_000).contains(d.order) {return false}
            last=d.stop
        }
        return last<=9
    }
    var lastDrop:Int {consignments?.last?.stop ?? unloading ?? 1}
}
extension Lot {
    /// Kerb space constrains simultaneous loading, while people and fleet
    /// size constrain concurrent rounds. A truck leaves its bay on departure.
    var deliveryFleetLimit:Int {
        let cap=loadingBays,staff=deliveryStaff
        switch kind {
        case .post,.postHub,.servicePoint:return max(1,availableVehicles)
        case .warehouse,.department:return min(26,cap+clamp((workers-staff)/2,1,7)+staff)
        default:return min(20,cap+clamp((workers-staff)/7,1,4)+staff)
        }
    }
}
extension RequestKind {
    /// Limit route complexity and respect payload. Hot orders stay close,
    /// drones and medical couriers make individual trips.
    func batchLimit(_ model:VehicleModel)->Int {
        if model.aerial{return 1}
        switch self {
        case .hotMeal:return min(2,model.carrying)
        case .localParcel:return model == .deliveryBot ? 3:6
        case .oversizeParcel:return min(8,max(1,model.carrying/160))
        }
    }
    var detour:Float {
        switch self {
        case .hotMeal:176
        case .localParcel:392
        case .oversizeParcel:630
        }
    }
}
struct DispatchGroup {
    struct Stop {
        let lot:Lot
        var items:[Int]
    }
    var drops:[Stop]
    init(_ lead:Int,home:Lot,model:VehicleModel,orders:[HomeOrder],town t:Town,market:OrderMarket,courier:Int) {
        let primary=orders[lead],capacity=primary.purpose.batchLimit(model)
        drops=[Stop(lot:home,items:[lead])]
        if capacity<2 || lead+1>=orders.count{return}
        var waiting=[(Int,Lot)]()
        for i in (lead+1)..<orders.count {
            let order=orders[i]
            guard order.vehicle==nil,order.ready<=t.hour,order.purpose==primary.purpose,order.base==primary.base,
                  order.shop==primary.shop,order.buyer != courier,let j=market.map[order.address],!t.lots[j].damaged else{continue}
            waiting.append((i,t.lots[j]))
        }
        // Keep the longest waiting customer first. Subsequent addresses are
        // ordered greedily within the perishable/cargo detour allowance.
        var previous=home
        var stops=1,spent:Float=0
        while stops<capacity && !waiting.isEmpty {
            var best:Int?
            var bestD2=Float.infinity
            for i in waiting.indices {
                let d=distance_squared(previous.center,waiting[i].1.center)
                if d<bestD2 {bestD2=d;best=i}
            }
            guard let best else{break}
            let (i,lot)=waiting.remove(at:best)
            if let j=drops.firstIndex(where:{$0.lot.id==lot.id}) {drops[j].items.append(i)}
            else{
                spent+=sqrt(bestD2)
                if spent>primary.purpose.detour {continue}
                drops.append(Stop(lot:lot,items:[i]))
                previous=lot
            }
            stops+=1
        }
    }
}
/// Stop-line delay is attached to a specific turn rather than every road
/// sharing its name. Pass a single immutable observation to all dispatches.
struct QueueSurvey {
    var lanes=[Int:Int]()
    var delays=[Int:Float]()
    init(_ active:[Move]){
        for m in active where m.travelsOnRoad && m.kind != 4 && m.kind != 9 {
            guard let k=m.currentLane else{continue}
            lanes[k,default:0]+=m.dimensions.x>8 ? 2:1
            if let gate=m.approach(),gate.link>=0,gate.line-m.distance<80,m.wait>2 {
                let queue=min(100,0.69*m.wait+3.2*Float(lanes[k,default:0]))
                delays[gate.link]=max(delays[gate.link] ?? 0,queue)
            }
        }
    }
}
