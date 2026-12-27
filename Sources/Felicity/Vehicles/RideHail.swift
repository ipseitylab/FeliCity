import Foundation
import simd

enum HireKind:String,Codable,Sendable {
    case meterRide,taxiApp,autonomousApp,ownerApp,visitorApp
    var user:RoadUser {self == .ownerApp || self == .autonomousApp || self == .visitorApp ? .rideHail:.taxiCab}
}
struct HailRules:Sendable,Codable,Equatable {
    var enabled=true
    var taxis=true
    var autonomous=true
    var owners=true
    var levy=9
    var fareFactor=103
    var outside:Bool?,flex:Bool?
    var ceiling:Int?,sales:Int?
    var dynamic:Bool {get{flex ?? true}set{flex=newValue}}
    var allowOutside:Bool {get{outside ?? false}set{outside=newValue}}
    var priceLimit:Int {get{ceiling ?? 190}set{ceiling=newValue}}
    var salesRate:Int {get{sales ?? 4}set{sales=newValue}}
    var valid:Bool {(0...35).contains(levy) && (70...180).contains(fareFactor) && (100...250).contains(priceLimit) && (0...15).contains(salesRate)}
    func channel(_ model:VehicleModel,owner:Int?)->HireKind{
        if owner != nil {return .ownerApp}
        if !enabled {return .meterRide}
        if model == .cabrioletPod {return autonomous ? .autonomousApp:.meterRide}
        return taxis ? .taxiApp:.meterRide
    }
}
struct HailBooks:Sendable,Codable,Equatable {
    var taxis=0,pods=0,owners=0
    var driverNet:Int64=0,withheld:Int64=0,platform:Int64=0
    var costs:Int64=0,paid:Int64=0,unclaimed:Int64=0
    var outside:Int?,exported:Int64?,consumption:Int64?,municipal:Int64?
    var total:Int {taxis+pods+owners+(outside ?? 0)}
    var residual:Int64 {paid-driverNet-withheld-platform-costs-unclaimed-(exported ?? 0)-(consumption ?? 0)-(municipal ?? 0)}
    var valid:Bool {
        [taxis,pods,owners,outside ?? 0].allSatisfy{(0...1_500_000_000).contains($0)}
        && [driverNet,withheld,platform,costs,paid,unclaimed,exported ?? 0,consumption ?? 0,municipal ?? 0].allSatisfy{(0...1_000_000_000_000_000).contains($0)}
        && residual==0
    }
}
extension CabBooking {
    var channel:HireKind {source ?? .meterRide}
    var paint:FleetPaint {channel == .ownerApp || channel == .visitorApp ? .privateUse:.cityTaxi}
    var verifiedHire:Bool{
        guard (0...35).contains(levy ?? 0) else{return false}
        switch channel{
        case .ownerApp:
            guard let proprietor,(1...Int(Int32.max)).contains(proprietor),proprietor != rider else{return false}
            return model.group == .motorCars && model==VehicleModel.owner(proprietor)
        case .visitorApp:return proprietor==nil && model.group == .motorCars && levy==nil
        case .autonomousApp:return proprietor==nil && model == .cabrioletPod
        case .taxiApp:return proprietor==nil && model != .cabrioletPod
        case .meterRide:return proprietor==nil
        }
    }
}
extension City {
    mutating func postHire(_ ride:CabBooking,paid:Int){
        guard ride.channel != .meterRide else {town.roadIncome+=Int64(paid-ride.cost);return}
        var summary=traffic.cabs.online
        // Consumption tax is included in the locked quote. A city-owned taxi
        // contributes its operating balance once, including that same tax.
        let sale=paid*(ride.pricing?.consumption ?? 0)/100
        let operating=min(ride.cost,paid-sale)
        let surplus=paid-sale-operating
        summary.paid+=Int64(paid);summary.costs+=Int64(operating)
        summary.consumption=(summary.consumption ?? 0)+Int64(sale)
        switch ride.channel {
        case .ownerApp,.visitorApp:
            let local=ride.channel == .ownerApp
            let tax=local ? surplus*(ride.levy ?? 0)/100:0
            let commission=surplus*8/100
            let net=surplus-tax-commission
            if let driver=ride.proprietor {
                if people.payDriver(driver,net:net,tax:tax,day:town.day) {summary.driverNet+=Int64(net)}
                else{summary.unclaimed+=Int64(net)}
                summary.owners+=1
            }else{
                summary.outside=(summary.outside ?? 0)+1
                summary.exported=(summary.exported ?? 0)+Int64(net)
            }
            town.roadIncome+=Int64(tax+sale)
            summary.withheld+=Int64(tax);summary.platform+=Int64(commission)
        case .autonomousApp,.taxiApp:
            if ride.channel == .taxiApp {summary.taxis+=1}else{summary.pods+=1}
            summary.municipal=(summary.municipal ?? 0)+Int64(surplus)
            town.roadIncome+=Int64(paid-ride.cost)
        case .meterRide:break
        }
        traffic.cabMeter?.app=summary
    }
}
extension CabDispatch {
    mutating func signOwners(_ people:Population,_ t:Town,addresses:[Int:Int],traffic:Traffic,limit:Int){
        let rules=t.cityPolicy.fare.network
        guard rules.enabled && rules.owners,people.count>0 else{return}
        let busy=traffic.assignedPeople
        let ids=people.freeOwners(hour:t.hour,limit:clamp(limit*14,18,84))
        if ids.isEmpty {return}
        var homes=Set<Int>()
        let selected=Set(t.models(.taxiDuty))
        let places=Dictionary(uniqueKeysWithValues:t.lots.indices.compactMap{i in
            t.lots[i].residents>0 ? (t.lots[i].id,i):nil
        })
        for id in ids {
            guard !busy.contains(id),let k=people.find(id) else{continue}
            let home=people[k].home,car=VehicleModel.owner(id)
            guard car.group == .motorCars,selected.contains(car),let index=places[home],let a=addresses[home],
                  !t.lots[index].damaged,!t.law(t.lots[index].district).denies(.taxi,power:car.power),
                  !t.law(t.lots[index].district).denies(.household,power:car.power),homes.insert(home).inserted else{continue}
            stations.append(Rank(index:index,address:a,allowed:[car],available:1,owner:id))
        }
    }
}
