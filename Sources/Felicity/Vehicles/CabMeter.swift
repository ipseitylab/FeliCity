import Foundation
import simd

/// Tariffs are municipal cents. Each ride keeps its original quote across
/// tariff changes and reloads. Deadheading is never billed to a passenger.
struct TaxiTariff:Sendable,Codable,Equatable {
    var accepting=true
    var flagFall=320
    var perKm=190
    var app:HailRules?
    var network:HailRules {get{app ?? HailRules()}set{app=newValue}}
    var valid:Bool {network.valid && (0...2400).contains(flagFall) && (0...1500).contains(perKm)}
    func fare(_ metres:Int)->Int {flagFall+(perKm*clamp(metres,0,80000)+500)/1000}
}
struct CabBooking:Sendable,Codable,Equatable {
    let job,stand,from,to,rider:Int
    let model:VehicleModel
    let metres:Int
    let quote:Int
    let hour:Int
    let loop:Int
    var source:HireKind?
    var proprietor:Int?
    var levy:Int?
    var pricing:HailQuote?
    var valid:Bool {
        (1..<Traffic.maxArchiveVehicleID).contains(job) &&
        [stand,from,to,rider].allSatisfy{(1...Int(Int32.max)).contains($0)} &&
        verifiedHire && model.taxi && from != to && (1...80000).contains(metres) && (metres...250000).contains(loop)
            && (0...306000).contains(quote) && pricing?.valid != false && (0...50_000_000).contains(hour)
    }
    /// Running cost includes the pickup and return. Depot wages and capital
    /// maintenance are already part of the municipal department accounts.
    var cost:Int {
        let rate=model.fuel ? 52:26
        return 45+(loop*rate+500)/1000
    }
}
struct CabReceipt:Sendable,Codable,Equatable {
    let trip:CabBooking
    let hour,paid:Int
    let cancelled:Bool
    var valid:Bool {
        trip.valid && hour>=trip.hour && hour<=50_000_000 && paid>=0 && paid<=trip.quote && (!cancelled || paid==0)
    }
}
struct CabMeter:Sendable,Codable,Equatable {
    var hired=0,arrived=0,cancelled=0
    var earnings:Int64=0,operating:Int64=0,waived:Int64=0,billed:Int64=0
    var passengerMetres:Int64=0,emptyMetres:Int64=0
    var recent=[CabReceipt]()
    var app:HailBooks?
    var pulse:HailPulse?
    var online:HailBooks {app ?? HailBooks()}
    var valid:Bool {
        guard [hired,arrived,cancelled].allSatisfy({(0...1_500_000_000).contains($0)}),
              [earnings,operating,waived,billed,passengerMetres,emptyMetres].allSatisfy({(0...1_000_000_000_000_000).contains($0)}) else{return false}
        return pulse?.valid != false && online.valid && online.total<=arrived && earnings+waived==billed && arrived+cancelled<=hired && recent.count<=24 && recent.allSatisfy(\.valid)
    }
    mutating func post(_ ride:CabBooking,hour:Int,cancelled interrupted:Bool,paid:Int) {
        if interrupted {cancelled+=1}
        else {
            arrived+=1;billed+=Int64(ride.quote);earnings+=Int64(paid);waived+=Int64(ride.quote-paid)
            operating+=Int64(ride.cost)
            passengerMetres+=Int64(ride.metres);emptyMetres+=Int64(ride.loop-ride.metres)
        }
        if recent.count>=24 {recent.removeLast()}
        recent.insert(CabReceipt(trip:ride,hour:hour,paid:paid,cancelled:interrupted),at:0)
    }
}
extension DriverState {
    var cabPhase:String {stopIndex==0 ? "cabFetch":passengerID != nil ? "cabLoaded":"cabDeadhead"}
    var validCab:Bool {
        guard let cab else{return true}
        guard cab.valid,cab.job==id,(0...2).contains(stopIndex),riders==(stopIndex==1 ? 1:0),cargoID==nil,taskID==nil,deliveryID==nil,parking==nil else{return false}
        return stopIndex==2 ? passengerID==nil:passengerID==cab.rider
    }
}
extension Traffic {
    var cabs:CabMeter {cabMeter ?? CabMeter()}
    var cabBalanced:Bool {
        guard let cabMeter else{
            return running.allSatisfy{$0.driver?.cab==nil} && transfers?.contains(where:{$0.cab != nil}) != true
        }
        guard cabMeter.valid else{return false}
        var jobs=Set<Int>(),riders=Set<Int>()
        for move in running {
            guard let state=move.driver,let trip=state.cab else{continue}
            if !state.validCab || state.operatorID != trip.proprietor || move.model != trip.model || move.line != 0 || move.look != trip.paint ||
                move.roadUser != trip.channel.user || move.destination != trip.to {return false}
            if let id=state.passengerID {
                guard jobs.insert(trip.job).inserted,riders.insert(id).inserted else{return false}
            }
        }
        for item in transfers ?? [] {
            guard let trip=item.cab else{continue}
            if !trip.valid || trip.rider != item.actor || trip.to != item.destination ||
                !jobs.insert(trip.job).inserted || !riders.insert(trip.rider).inserted {return false}
        }
        return cabMeter.hired==cabMeter.arrived+cabMeter.cancelled+jobs.count
    }
}
extension City {
    mutating func settleCab(_ ride:CabBooking,interrupted:Bool) {
        let rider=people.find(ride.rider)
        let failed=interrupted || rider==nil || !town.lots.contains(where:{$0.id==ride.to})
        let room=Int(Int32.max)-Int(people.card(ride.rider)?.travel ?? 0)
        let paid=failed ? 0:min(ride.quote,room,max(0,rider.map{Int(people[$0].savings)} ?? 0))
        people.arrive(ride.rider,at:ride.to,day:town.day,status:failed ? 4:0,fare:paid)
        if !failed {postHire(ride,paid:paid)}
        traffic.cabMeter?.post(ride,hour:town.hour,cancelled:failed,paid:paid)
    }
}
