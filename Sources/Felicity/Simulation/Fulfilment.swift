import Foundation

/// A local logistics pool earns a contracted handling service at receipt.
/// Slots derive from staffed warehouses and cargo terminals. No handling
/// is billed without staff, goods, available capacity and a paying firm.
struct Fulfilment {
    private struct Depot {var lot:Int,weight:Int}
    private struct Market {
        var sites=[Depot]()
        var total=0,remaining=0
        var receipts:Int64=0
    }
    private struct Area:Hashable {var district:Int,network:Int}
    private var groups=[Area:Market]()
    mutating func register(_ index:Int,_ depot:Lot,network:Int=0) {
        let weight=max(0,Int(depot.staffedCapacity*depot.reliability))
        guard weight>0 else{return}
        let key=Area(district:depot.district,network:network)
        groups[key,default:Market()].sites.append(Depot(lot:index,weight:weight))
        groups[key]?.total+=weight;groups[key]?.remaining+=weight*6
    }
    mutating func handle(district:Int,network:Int=0,client:Int,units:Int,value:Int64,accounts:inout [Enterprise]) {
        bill(Area(district:district,network:network),client,units,value,slots:1,permille:24,&accounts)
    }
    // Packing a consumer basket takes a full slot-hour, vs. one sixth
    // for bulk receipt. Both jobs draw on the same finite depot shift.
    mutating func pack(district:Int,network:Int,client:Int,units:Int,value:Int64,accounts:inout [Enterprise]) {
        bill(Area(district:district,network:network),client,units,value,slots:6,permille:60,&accounts)
    }
    private mutating func bill(_ key:Area,_ client:Int,_ units:Int,_ value:Int64,
                               slots:Int,permille:Int64,_ accounts:inout [Enterprise]) {
        guard units>0,value>0,let remaining=groups[key]?.remaining,remaining>=slots else{return}
        let taken=min(units,remaining/slots)
        let handling=Int64(Int128(value)*Int128(taken)*Int128(permille)/(Int128(units)*1000))
        groups[key]?.receipts+=handling
        groups[key]?.remaining-=taken*slots
        accounts[client].ledger.materials+=handling
    }
    func distribute(_ accounts:inout [Enterprise]){
        for market in groups.values where market.receipts>0 {
            var remaining=market.receipts,slots=market.total
            for d in market.sites {
                let fee=Int64(Int128(remaining)*Int128(d.weight)/Int128(slots))
                accounts[d.lot].ledger.local+=fee
                remaining-=fee;slots-=d.weight
            }
            precondition(slots==0 && remaining==0)
        }
    }
}
