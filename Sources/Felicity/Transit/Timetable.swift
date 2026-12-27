import simd
import Foundation
import FelicityContracts
import CivicCore

struct StationCall:Codable,Sendable,Equatable {
    var start:Int64
    // Included in the manifest, but not in the local resident register.
    var regionalBoarded:Int32=0,regionalAboard:Int32=0
    var line,back,stop,boarded,alighted,aboard,changing,waited,earned:Int32
    init(_ c:FelCall) {
        regionalBoarded=c.spare & 0xffff;regionalAboard=c.spare >> 16
        start=c.start;line=c.line;back=c.back;stop=c.stop;boarded=c.boarded;alighted=c.alighted
        aboard=c.aboard;changing=c.changing;waited=c.waited;earned=c.earned
    }
    var wire:FelCall{
        FelCall(start:start,line:line,back:back,stop:stop,boarded:boarded,alighted:alighted,
                aboard:aboard,changing:changing,waited:waited,earned:earned,spare:regionalBoarded | (regionalAboard << 16))
    }
    var valid:Bool{
        (-100_000...180_010_000_000).contains(start) && line>0 && (0...1).contains(back) && (0..<32).contains(stop)
            && min(boarded,alighted,aboard,changing,waited,earned)>=0 && max(boarded,alighted,aboard)<=5000 && changing<=boarded
            && regionalBoarded>=0 && regionalBoarded<=boarded && regionalAboard>=0 && regionalAboard<=aboard
    }
}
struct TransitReport:Codable,Equatable,Sendable {
    var hour:Int,interval:Int,active:Int,journey:Float
    var boardings:Int=0,changes:Int=0,refused:Int=0,peak:Int=0
    var waiting:Int=0,receipts:Int64=0
    var expense:Int64=0
    var bookedCapacity:Int?,phaseSecond:Int?
    var finishing:Bool?
    var stopIDs:[Int]
    var arrivals:[Float]
    var utilisation:Float=0
    var loadPerHour:Float=0
    var revenuePerHour:Int64=0
    mutating func restoreCounts(_ old:TransitReport?) {
        boardings=old?.boardings ?? 0;changes=old?.changes ?? 0;refused=old?.refused ?? 0
        peak=old?.peak ?? 0;waiting=old?.waiting ?? 0;receipts=old?.receipts ?? 0
        utilisation=old?.utilisation ?? 0
    }
    var meanWait:Float{Float(waiting)/Float(max(1,boardings))}
    func valid(forStopCount count:Int)->Bool {
        // Stop IDs index the full route, while arrivals and calls index the
        // served subset. Trains traverse links in a..<b, even on the return.
        guard (0...50_000_000).contains(hour), (30...28800).contains(interval),
              (1...128).contains(active), (0...5000).contains(bookedCapacity ?? 0),
              (0..<interval).contains(phaseSecond ?? 0),
              (2...32).contains(stopIDs.count), arrivals.count==stopIDs.count,
              arrivals.first==0, arrivals.last==journey, journey<57600 else{return false}
        for i in stopIDs.indices {
            guard (0..<count).contains(stopIDs[i]) else{return false}
            if i>0 && !(stopIDs[i-1]<stopIDs[i] && arrivals[i-1]<arrivals[i]) {return false}
        }
        // A line aggregates at most 32 stop reports. Waiting seconds come
        // from the separate CALS table. Leave room for 4 * old + receipts.
        let total=32*Ridership.counterLimit
        let income=Int64(total)*2000
        return (0...total).contains(boardings) && (0...boardings).contains(changes) &&
            (0...total).contains(refused) && (0...5000).contains(peak) &&
            (0...1_048_576*Int(Int32.max)).contains(waiting) &&
            (0...1).contains(utilisation) && (0...Float(total)).contains(loadPerHour) &&
            (0...income).contains(receipts) && (0...income).contains(revenuePerHour) &&
            (0...Int64(128*5000*47*150/100)).contains(expense)
    }
}

extension Ridership {
    // Native FelBoard counts plus the regional passengers added in Swift.
    static let counterLimit=Int(Int32.max)+2_000_000
    var valid:Bool {
        [board,off,refused,volume].allSatisfy{(0...Self.counterLimit).contains($0)} &&
        (0...board).contains(transfers) && (0...5000).contains(peak) &&
        (0...Int64(Self.counterLimit)*2000).contains(receipts)
    }
}
enum TransitBody:String,CaseIterable,Codable,Sendable {
    case cityBus,batteryBus,intercityBus,trolleybus,brtExpress,feeder8,articulated16,fast250,fast300
    case lightMetro,metroSix,metroExpress,commuter,freightTrain,straddleBeam
    case riverBoat,waterTaxi,helicopter,airship,aerialCar,jet,taxi,pedestrian,cycle
    case standard120,fast350
    var seats:Int {
        switch self{
        case .feeder8:39
        case .articulated16:116
        case .fast250:548
        case .fast300:612
        case .fast350:644
        case .standard120:572
        case .cityBus:72
        case .batteryBus:83
        case .intercityBus:58
        case .trolleybus:101
        case .brtExpress:142
        case .lightMetro:298
        case .metroSix:796
        case .metroExpress:1040
        case .commuter:508
        case .freightTrain:220
        case .straddleBeam:254
        case .riverBoat:146
        case .waterTaxi:44
        case .helicopter:8
        case .airship:41
        case .aerialCar:14
        case .jet:179
        case .taxi:4
        case .pedestrian,.cycle:1
        }
    }
    var speed:Float {
        switch self{
        case .feeder8:13.9
        case .articulated16:14.6
        case .fast250:250/3.6
        case .fast300:300/3.6
        case .fast350:350/3.6
        case .standard120:120/3.6
        case .cityBus,.batteryBus,.trolleybus:12.2
        case .intercityBus:18
        case .brtExpress:19.4
        case .lightMetro:20
        case .metroSix:26
        case .metroExpress:32
        case .commuter:160/3.6
        case .freightTrain:21
        case .straddleBeam:24
        case .riverBoat:8.3
        case .waterTaxi:12
        case .helicopter:58
        case .airship:18.5
        case .aerialCar:6.4
        case .jet:135
        case .taxi:15.4
        case .pedestrian:1.4
        case .cycle:5.3
        }
    }
    var cars:Int {
        switch self {
        case .metroSix,.commuter:6
        case .metroExpress,.fast250,.fast300,.fast350,.standard120:8
        case .straddleBeam,.lightMetro:3
        case .brtExpress:1
        case .freightTrain:9
        default:1
        }
    }
    var acceleration:Float {
        switch self {
        case .metroExpress,.metroSix,.lightMetro:1.16
        case .freightTrain:0.49
        case .commuter:0.77
        case .fast250,.fast300:0.68
        case .fast350:0.74
        case .standard120:0.61
        case .articulated16:0.94
        case .riverBoat,.airship,.waterTaxi:0.54
        case .jet:2.8
        default:1.02
        }
    }
}
extension TransitKind {
    var choices:[TransitBody]{
        switch self {
        case .bus:[.cityBus,.feeder8,.articulated16,.batteryBus]
        case .coach:[.intercityBus,.batteryBus,.feeder8,.articulated16]
        case .trolley:[.trolleybus]
        case .brt:[.brtExpress,.articulated16,.batteryBus]
        case .subway:[.metroSix,.lightMetro,.metroExpress]
        case .train:[.standard120,.fast250,.fast300,.fast350,.commuter,.metroExpress]
        case .freightRail:[.freightTrain]
        case .monorail:[.straddleBeam]
        case .gondola:[.aerialCar]
        case .ferry:[.riverBoat,.waterTaxi]
        case .helicopter:[.helicopter]
        case .blimp:[.airship]
        case .taxi:[.taxi]
        case .bike:[.cycle]
        case .walking:[.pedestrian]
        case .airline:[.jet]
        }
    }
}
extension LineFleet {
    var valid:Bool {
        skipped.allSatisfy({$0>0 && $0<31}) && (4...240).contains(dwell) && (1...5000).contains(seats ?? 1)
        && (0...1_000_000_000).contains(depot ?? 0) && (50...150).contains(maintenance)
        && (0...23).contains(first ?? 0) && (0...23).contains(last ?? 0)
        && (0...3600).contains(headway ?? 0) && (1...12).contains(consist ?? 1)
        && (0...3600).contains(offset ?? 0)
    }
}
extension Line {
    var configuration:LineFleet {fleet ?? LineFleet()}
    var body:TransitBody {
        if let car=fleet?.vehicle,mode.choices.contains(car){return car}
        if let car=allocatedBody,mode.choices.contains(car){return car}
        return mode.choices[0]
    }
    var through:[Int] {
        if express && stops.count>2{return [0,stops.count-1]}
        return stops.indices.filter{$0==0 || $0==stops.count-1 || fleet?.skipped.contains($0) != true}
    }
    var valid:Bool{
        id>0 && id<1_000_000_000 && (0...0xffffff).contains(paint) && (fleet?.valid ?? true)
        && ((brokenRoute==nil && direction==nil) || mode.usesStopPost)
        && (legMetres.map{$0.count==stops.count-1 && $0.allSatisfy{(0...1_000_000).contains($0)}} ?? true)
        && (callsAt.map{mode.usesStopPost && $0.count==stops.count && $0.allSatisfy(\.valid)} ?? true)
        && (interchange?.valid ?? true)
        && (route?.valid ?? true) && (route?.stops.count ?? stops.count)==stops.count
        && (2...32).contains(stops.count) && (dispatches?.valid(forStopCount:stops.count) ?? true)
        && (name?.utf8.count ?? 0)<=240 && (0...5000).contains(seatCount)
        && (readings?.count ?? 0)<=stops.count && readings?.allSatisfy(\.valid) != false
        && (-50_000_000...50_000_000).contains(lastService) && (0...Int.max/2).contains(riders)
        && (Int64.min/2...Int64.max/2).contains(profit)
        && (fleet?.vehicle.map{mode.choices.contains($0)} ?? true)
        && (allocatedBody.map{mode.choices.contains($0)} ?? true)
        && (taxiStock.map{mode == .taxi && FleetDuty.taxiDuty.choices.contains($0)} ?? true)
    }
    func operating(_ hour:Int)->Bool{
        let f=configuration
        let a=f.first ?? 0,b=f.last ?? 0
        let h=hour%24
        return enabled && intact && (a==b || (a<b ? h>=a && h<b:h>=a || h<b))
    }
    func calls(_ system:Railway)->[Int]{
        guard let route else{return through}
        var pattern=through
        if express {
            // Regional termini must not suppress every city station on an express.
            let platforms=route.stops.indices.filter{system.stations[route.stops[$0]]?.border==nil && system.stations[route.stops[$0]]?.closed==false}
            if platforms.count<route.stops.count,let first=platforms.first,let last=platforms.last {
                pattern=Array(Set(pattern+[first,last])).sorted()
            }
        }
        return pattern.filter{system.stations[route.stops[$0]]?.closed==false}
    }
    func legSpeed(_ indices:Range<Int>,rail:Railway)->Float {
        var speed=body.speed
        if let route{
            for j in indices where route.links.indices.contains(j) {
                if let segment=rail.tracks[abs(route.links[j])] {
                    speed=min(speed,Float(segment.designSpeed)*(1-segment.wear*0.27)/3.6)
                }
            }
        }
        return speed
    }
    func legLength(_ span:Range<Int>,rail:Railway)->Float {
        if let route{return span.reduce(0){$0+(rail.tracks[abs(route.links[$1])]?.distance ?? 0)}}
        return span.reduce(0){total,j in
            let d=distance(stops[j],stops[j+1])
            if let metres=legMetres,metres.indices.contains(j) {return total+max(1,metres[j])}
            return total+d*(mode.aerial || mode == .ferry ? 1:1.19)
        }
    }
    func timetable(_ rail:Railway,_ hour:Int,available:Int?=nil)->TransitReport?{
        let service=calls(rail)
        guard service.count>=2 else{return nil}
        let trains=available ?? vehicles
        if trains<1 || !operating(hour){return nil}
        if let route {
            guard rail.validates(route),rail.yards[route.yard]?.active==true,
              route.links.allSatisfy({rail.tracks[abs($0)]?.available==true}) else{return nil}
        }
        let duty=configuration
        var arrival:[Float]=[0],elapsed:Float=0
        for (a,b) in zip(service,service.dropFirst()) {
            let speed=legSpeed(a..<b,rail:rail)
            let length=legLength(a..<b,rail:rail)
            if length<1 || !length.isFinite || speed<1 {return nil}
            let movement=TrainMotion(length:length,top:speed,acceleration:body.acceleration)
            elapsed+=movement.seconds
            arrival.append(elapsed)
            elapsed+=dwellSeconds
        }
        guard elapsed>1,elapsed<14000,let span=arrival.last else{return nil}
        let turn:Float=mode.rail ? 48:mode == .ferry ? 75:mode.aerial ? 95:21
        let cycle=(span+max(turn,dwellSeconds))*2
        let maxInterval=Int(ceil(cycle/Float(trains)))
        let minimum=mode == .subway ? 75:mode == .train ? 145:mode == .airline ? 220:45
        let rush=(6...9).contains(hour%24) || (16...19).contains(hour%24)
        let clockface=(duty.peakService ?? (body == .commuter)) ? (rush ? 300:840):0
        let interval=max(maxInterval,minimum,(duty.headway ?? 0)>0 ? duty.headway!:clockface)
        let busy=min(trains,max(1,Int(ceil(cycle/Float(interval)))))
        let maintenance=Int64(duty.maintenance)
        let expense=Int64(busy*operatingUnits*47)*maintenance/100
        var table=TransitReport(hour:hour,interval:interval,active:busy,journey:span,expense:expense,
                                bookedCapacity:seatCount,stopIDs:service,arrivals:arrival)
        table.phaseSecond=phase(table,back:false)
        return table
    }
    mutating func post(_ reports:[Ridership],_ records:[StationCall],hour:Int) {
        readings=reports
        guard var daily=dispatches,daily.hour==hour else{return}
        daily.boardings=reports.reduce(0){$0+$1.board}
        daily.changes=reports.reduce(0){$0+$1.transfers}
        daily.refused=reports.reduce(0){$0+$1.refused}
        daily.peak=max(reports.map(\.peak).max() ?? 0,Int(records.map(\.aboard).max() ?? 0))
        daily.receipts=reports.reduce(0){$0+$1.receipts}
        daily.waiting=records.reduce(0){$0+Int($1.waited)}
        let weight=reports.reduce(0){$0+$1.volume}
        let load=Float(weight*max(daily.interval,1))/Float(7200*max(1,seatCount)*max(1,reports.count-1))
        daily.utilisation=min(1,load)
        daily.loadPerHour=mixF(daily.loadPerHour,Float(daily.boardings),0.18)
        daily.revenuePerHour=(daily.revenuePerHour*4+daily.receipts)/5
        riders+=daily.boardings
        profit+=daily.receipts-daily.expense
        dispatches=daily
    }
}
extension TransitBody {
    var rollingStock:VehicleModel? {
        switch self {
        case .cityBus,.batteryBus,.intercityBus,.trolleybus:.city12
        case .feeder8:.shuttle8
        case .articulated16:.link16
        case .metroSix,.metroExpress,.lightMetro,.straddleBeam:.urbanEMU
        case .commuter:.regionalEMU
        case .fast250:.rapid250
        case .fast300:.rapid300
        case .fast350:.rapid350
        case .standard120:.localEMU
        case .freightTrain:.freightLoco
        case .brtExpress:.rapidBus
        case .helicopter:.rescueRotor
        case .jet:.heron180
        default:nil
        }
    }
}
extension VehicleModel {
    var trailer:VehicleModel {
        switch self {
        case .urbanEMU:.urbanCoach
        case .rapid250,.rapid300,.rapid350:.railCoach
        case .regionalEMU,.localEMU:.regionalCoach
        case .freightLoco:.cargoWagon
        default:self
        }
    }
    var width:Float {
        switch self{
        case .cirrus:1.944
        case .estuary:1.858
        case .swiftback:1.997
        case .citrine:1.772
        case .prism:2.086
        case .vector,.patrolSUV:1.986
        case .lagoon:2.02
        case .solace:2.018
        case .cabrioletPod:1.83
        case .shuttle8,.city12,.link16:2.52
        case .airLift:10.36
        case .rescueRotor:10.56
        case .patrolQuad,.cargoQuad:long*1.24
        case .courierMoto,.courierScooter:0.826
        case .deliveryBot:1.146
        case .compactVan:1.81
        case .cargoVan,.emergencyVan:2.01
        case .ambulance,.stepVan:2.18
        default:isRail ? 3.19:2.51
        }
    }
}
