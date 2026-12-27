import Foundation
import FelicityContracts

extension VehicleModel {
    /// Passengers only. Freight units, equipment, operating crew and medical staff do not sell seats.
    /// Rail values apply to a single car, with an additional cap for the certified formation.
    var detaineeLimit:Int {self == .stepVan ? 6:passengerLimit}
    var passengerLimit:Int {
        switch self {
        case .cirrus,.estuary,.swiftback,.citrine,.vector,.prism,.solace,.lagoon,.cabrioletPod,
             .shuttle8,.city12,.link16,.rapidBus,.rescueRotor,.airLift:return carrying
        case .patrolSUV:return 2
        case .emergencyVan:return 6
        case .ambulance,.rescueRig:return 1
        case .tern78,.heron180,.lark186,.stratus296,.aurora556:return airliner?.capacity ?? 0
        case .urbanEMU,.urbanCoach:return 134
        case .regionalEMU,.localEMU,.regionalCoach:return 86
        case .rapid250,.rapid300,.rapid350,.railCoach:return 82
        case .freightLoco,.cargoWagon,.compactVan,.cargoVan,.stepVan,.boxTruck,.voltTruck,.tractorTrailer,
             .fireTender,.patrolQuad,.cargoQuad,.courierMoto,.courierScooter,.deliveryBot,.atlasFreighter,
             .ladderTruck,.attackRotor,.suppressionLift,.waterDrone,.halcyonF,.titanF:return 0
        }
    }
}
extension TransitBody {
    func limit(cars:Int,stock:VehicleModel?=nil)->Int {
        guard self != .freightTrain else{return 0}
        let count=self.cars>1 ? clamp(cars,1,12):1
        let rated=seats*count/self.cars
        guard let unit=stock ?? rollingStock else{return rated}
        return min(rated,unit.passengerLimit+unit.trailer.passengerLimit*(count-1))
    }
}
extension Line {
    var consist:Int {mode.rail ? clamp(fleet?.consist ?? body.cars,1,12):1}
    var ratedCapacity:Int {body.limit(cars:consist,stock:mode == .taxi ? taxiStock:nil)}
    var seatCount:Int {
        let rated=ratedCapacity
        return min(rated,max(1,fleet?.seats ?? rated))
    }
    /// Restricting sale of seats has no effect on the cost of taking a vehicle out.
    var operatingUnits:Int {mode == .freightRail ? body.seats*consist/body.cars:ratedCapacity}

    func phase(_ schedule:TransitReport,back:Bool)->Int {
        let every=max(1,schedule.interval)
        let start=configuration.offset ?? (id*37%every)
        // Half a cycle includes the turnaround and any slack from the fleet/headway.
        return (start+(back ? every*schedule.active/2:0))%every
    }
    func departureLoad(back:Bool,hour:Int,calls:[StationCall],excluding:Set<Int64>=[])->DepartureLoad {
        let limit=seatCount,count=dispatches?.stopIDs.count ?? through.count
        let now=Int64(hour)*3600
        let reserved=calls.filter{Int($0.line)==id && Int($0.back)==(back ? 1:0) && !excluding.contains($0.start)}
        let booked=reserved.lazy.map(\.start).filter{$0>=now && $0<now+3600}.min()
        let every=Int64(max(1,dispatches?.interval ?? 3600))
        let offset=Int64(dispatches.map{phase($0,back:back)} ?? 0)
        var trip=((now-offset+every-1)/every)*every+offset
        if let booked {trip=booked}
        else {while excluding.contains(trip){trip+=every}}
        var loads=[Int](repeating:0,count:count)
        for call in reserved where call.start==trip {
            let j=back ? count-1-Int(call.stop):Int(call.stop)
            if j>=0,j<count-1 {loads[j]=clamp(Int(call.aboard),0,limit)}
        }
        return DepartureLoad(start:trip,back:back,limit:limit,cars:consist,load:loads)
    }
}
/// A sampled road/boat/air vehicle follows one directional departure, not hourly totals.
/// Empty platforms carry the previous passengers through via the segment occupancy ledger.
struct DepartureLoad:Codable,Sendable,Equatable {
    let start:Int64
    let back:Bool
    let limit:Int
    let cars:Int
    let load:[Int]
    func aboard(after index:Int)->Int {load.indices.contains(index) ? load[index]:0}
    var valid:Bool {
        (1...12).contains(cars) && (0...5000).contains(limit) && (2...32).contains(load.count) && load.last==0 &&
        load.allSatisfy{(0...limit).contains($0)} && (-100000...180010000000).contains(start)
    }
}
extension Move {
    var validLoad:Bool {
        guard let driver else{return true}
        guard let run=driver.departure else {
            return (0...max(0,model?.passengerLimit ?? 1)).contains(driver.riders)
        }
        guard line>0,run.valid,run.load.indices.contains(driver.stopIndex),
              driver.riders==run.aboard(after:driver.stopIndex) else{return false}
        if let model {
            let cars=model.isRail ? run.cars:1
            return run.limit<=model.passengerLimit+model.trailer.passengerLimit*(cars-1)
        }
        return true
    }
}


struct RunKey:Hashable {
    let line:Int32,back:Int32,start:Int64
}
extension Town {
    /// Validate a complete manifest before exposing a loaded game to the native router.
    /// A passenger leaving at a stop gives their place to someone boarding there.
    func validateBoardings()throws {
        guard let calls,!calls.isEmpty else{return}
        let schedules=Dictionary(lines.map{($0.id,$0)},uniquingKeysWith:{first,_ in first})
        var byRun=[RunKey:[StationCall]]()
        for call in calls {
            guard call.valid,let line=schedules[Int(call.line)],line.intact,line.runs(back:call.back != 0),let s=line.dispatches,
                  s.stopIDs.indices.contains(Int(call.stop)),line.seatCount>0,call.aboard<=line.seatCount else{throw Violation("badMetro")}
            byRun[RunKey(line:call.line,back:call.back,start:call.start),default:[]].append(call)
        }
        for (run,stops) in byRun {
            var aboard:Int32=0,regional:Int32=0
            var previous:Int32?
            for c in stops.sorted(by:{run.back==0 ? $0.stop<$1.stop:$0.stop>$1.stop}) {
                if let previous,aboard>0,abs(c.stop-previous) != 1 {throw Violation("badMetro")}
                guard c.stop != previous,c.alighted<=aboard,aboard-c.alighted+c.boarded==c.aboard else{throw Violation("badMetro")}
                // Transfers between regional and local riders must not be
                // fabricated while the total occupancy stays constant.
                // Both groups alight before any new passengers board.
                let regionalOff=regional+c.regionalBoarded-c.regionalAboard
                guard regionalOff>=0,regionalOff<=min(regional,c.alighted),
                      c.alighted-regionalOff<=aboard-regional else{throw Violation("badMetro")}
                previous=c.stop;aboard=c.aboard;regional=c.regionalAboard
            }
            if aboard != 0 {throw Violation("badMetro")}
        }
    }
}
