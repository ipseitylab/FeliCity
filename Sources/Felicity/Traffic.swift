import Foundation
import simd
import FelicityContracts

final class ParkingIndexCache:@unchecked Sendable {
  static let shared=ParkingIndexCache()
  private let lock=NSLock()
  // Graphs are discarded when opening a city or rebuilding streets. A new
  // graph can reuse the same address as its predecessor after deallocation.
  private weak var graph:MobilityIndex?
  private var digest:UInt64=0
  private var bedDigest:UInt64=0
  private var lotCount=0
  private var hasLand=false
  private var parkingPrice=0
  private var cached:ParkingIndex?
  private static func mix(_ h:inout UInt64,_ v:UInt64) {
    h=(h ^ v) &* 0x100000001b3
  }
  private static func hashBed(_ land:Land?)->UInt64 {
    guard let land else{return 0}
    return land.bed.withUnsafeBytes { raw in
      guard raw.baseAddress != nil else{return 1}
      let words=raw.count/8
      var h:UInt64=0xcbf29ce484222325 ^ UInt64(raw.count)
      var i=0
      while i<words {
        mix(&h,raw.loadUnaligned(fromByteOffset:i*8,as:UInt64.self))
        i+=1
      }
      var tail=words*8
      while tail<raw.count {
        mix(&h,UInt64(raw[tail]))
        tail+=1
      }
      return h
    }
  }
  private static func hashLots(_ town:Town)->UInt64 {
    var h:UInt64=0xcbf29ce484222325 ^ UInt64(town.lots.count)
    let hour=town.hour
    for l in town.lots {
      let active:UInt64=(l.spaces>0 && l.born+3<=hour && l.inService) ? 1:0
      if active==0 {continue}
      mix(&h,l.damaged ? 1:0)
      mix(&h,UInt64(bitPattern:Int64(l.id)))
      mix(&h,UInt64(bitPattern:Int64(l.road)) ^ (UInt64(bitPattern:Int64(l.spaces))<<32))
      mix(&h,UInt64(l.center.x.bitPattern) ^ (UInt64(l.center.y.bitPattern)<<32))
      mix(&h,UInt64(l.tangent.x.bitPattern) ^ (UInt64(l.tangent.y.bitPattern)<<32))
      mix(&h,UInt64(l.footprint.x.bitPattern) ^ (UInt64(l.footprint.y.bitPattern)<<32))
      mix(&h,UInt64(bitPattern:Int64(l.kind.category)) ^ (UInt64(bitPattern:Int64(l.housing))<<8) ^ (UInt64(bitPattern:Int64(l.level))<<24) ^ (UInt64(l.kind == .garage ? 1:0)<<40))
      if let p=l.parking {
        mix(&h,UInt64(bitPattern:Int64(p.fee)) ^ (UInt64(bitPattern:Int64(p.accessible))<<24) ^ (UInt64(p.reservedResidents == true ? 1:0)<<48))
      }
      if l.wing != nil || l.edition != nil || l.customization != nil || l.asset != nil {
        mix(&h,UInt64(bitPattern:Int64(l.customization?.floors ?? 0)) ^ (UInt64(l.wing?.approach?.count ?? 0)<<16))
      }
    }
    for line in town.lines where line.enabled && line.mode.usesStopPost && line.intact {
      mix(&h,UInt64(line.mode == .brt ? 2:1))
      for i in line.through {
        if let calls=line.callsAt,calls.indices.contains(i) {
          let p=calls[i]
          mix(&h,UInt64(bitPattern:Int64(p.road)) ^ (UInt64(p.station.bitPattern)<<32))
        }else{
          let p=line.stops[i]
          mix(&h,UInt64(p.x.bitPattern) ^ (UInt64(p.y.bitPattern)<<32))
        }
      }
    }
    return h
  }
  func get(graph g:StreetGraph,town t:Town,land:Land?)->ParkingIndex {
    let bHash=Self.hashBed(land)
    let lHash=Self.hashLots(t)
    let hasL=(land != nil)
    let count=t.lots.count
    let price=t.parkingPrice
    if let hit=lock.withLock({()->ParkingIndex? in
      guard graph===g.mobility,lotCount==count,hasLand==hasL,parkingPrice==price,bedDigest==bHash,digest==lHash else{return nil}
      return cached
    }) {return hit}
    let built=ParkingIndex(graph:g,town:t,land:land)
    lock.withLock {
      graph=g.mobility;lotCount=count;hasLand=hasL;parkingPrice=price;bedDigest=bHash;digest=lHash;cached=built
    }
    return built
  }
}

struct Parking:Sendable,Codable,Equatable {
  var pose:V4
  var attitude:V4
  var road:Int
  var release:Int
  var owner:Int?
  var address:Int?
  var model:VehicleModel?
  var hidden:Bool?
  var unmarked:Bool?
}
struct Traffic:Sendable,Codable {
  var running=[Move]()
  var regional:RegionalFlow?
  var departures:[Move]?
  var transfers:[TripResolution]?
  var cabMeter:CabMeter?
  var cargoReceipts:[CargoReceipt]?
  var reports:[FleetResponse]?
  var handoffs:[DeliveryReceipt]?
  var strategic:MobilityStats?
  var statistics:MobilityStats {strategic ?? .empty}
  var roadVolumes:[Int:Int]?
  var options:TrafficOptions?
  var parkingLedger:GarageLedger?
  var obstructed:[Int:KerbObstruction]?
  var penalties:[PenaltyNotice]?
  var counters:FlowCounters?
  var nextVehicle:Int?
  var vehicleCursor:Int {
    if let nextVehicle {return nextVehicle}
    let last=max(running.lazy.compactMap(\.driver?.id).max() ?? 0,
                 departures?.lazy.compactMap(\.driver?.id).max() ?? 0)
    return min(last,Self.maxArchiveVehicleID-1)+1
  }
  var exactClock:Double?
  var clearAfter:[Int:Double]?
  var clocks:[Int:DetectorClock]?
  var queues:TrafficQueues?
  var residual:Double?
  var simulationTime:Double {exactClock ?? Double(time)}
  var preferences:TrafficOptions {options ?? TrafficOptions()}
  var meter:FlowCounters {counters ?? FlowCounters()}
  var parked=[Int:Parking]()
  var counts=[Int:Int]()
  var time:Float=0
  var arrivals=0,denied=0,crashes=0
  var nextHour=0
  var average:Float=0
  var phase:Float=0
  static let paints=[0xf3f0e9,0x335169,0x3d4142,0xa6acac,0x972f27,0xecebe8,0x313435,0x485c4e,0xc8b391,0x184966,0xb8c3cc,0x434952]
  static let cap=4096
  static let maxBays=131072
  @discardableResult mutating func add(_ path:Journey,origin:Int,to:Int,kind:Int,rate:Float=12,line:Int=0,color:Int=0,offset:Float=0,passenger:Int?=nil,shipment:Int?=nil,service:Int?=nil,booking:SpaceBooking?=nil,model:VehicleModel?=nil,look:FleetPaint?=nil,body:TransitBody?=nil)->Bool {
    guard (2...TripPage.limit).contains(path.points.count),reservedCount<Self.cap,
          (0..<11).contains(kind),(0...500).contains(rate),(0...1).contains(offset),
          (0...0xffffff).contains(color),Int32(exactly:origin) != nil,Int32(exactly:to) != nil,
          Int32(exactly:line) != nil,Int32(exactly:path.roads.first ?? 0) != nil,
          (1...Int(Int32.max)).contains(passenger ?? 1),(1...Int.max/16).contains(shipment ?? 1),
          (1...1_000_000_000_000).contains(service ?? 1),
          path.segments.count<=TripPage.limit,path.segments.allSatisfy({Int32(exactly:$0) != nil}),
          path.stops.allSatisfy(path.points.indices.contains),booking?.validArchive != false else{return false}
    let key=vehicleCursor
    guard (1..<Self.maxArchiveVehicleID).contains(key) else{return false}
    var meters:Float=0
    for (i,point) in path.points.enumerated() {
      guard Move.validWaypoint(point) else{return false}
      if i>0 {meters+=simd_distance(path.points[i-1],point)}
    }
    guard meters>2 else{return false}
    let n=Self.paints.count
    let tint=color==0 ? Self.paints[(arrivals%n+running.count+origin%n+2*n)%n]:color
    var car=Move(route:path.points,road:path.roads.first ?? 0,rate:rate,kind:kind,length:meters,destination:to,origin:origin,alignment:path.segments,stops:path.stops,livery:tint,line:line,cruise:rate)
    car.guide=path.guide;car.model=model;car.look=look
    if rate>0,let cruise=car.roadCruise {car.cruise=cruise}
    if let model {
      car.power=body == .batteryBus || body == .trolleybus ? .batteryDrive:model.power
      if model.aerial || model.isRail || model.group == .busFleet || model == .tractorTrailer {
        car.operation=OperatingCurve(path,stock:model,speed:car.cruise,stockBody:body)
        if offset==0 {car.rate=0}
      }else{car.rate=min(car.rate,model.topSpeed/3.6)}
    }
    if offset==0 && path.guide?.access?.first?.start==0 {car.rate=0}
    else if offset==0 && booking != nil && (path.guide?.segments.first?.start ?? 0)>0.2 {car.rate=1.8}
    var state=DriverState(id:key,passengerID:passenger,cargoID:shipment,taskID:service,parking:booking,spawnAt:simulationTime)
    if offset>0 {
      var initial=meters*offset
      if let gates=path.guide?.gates {
        for i in gates.indices where gates[i].borrowLead != nil {
          let start=gates[i].exit-gates[i].borrowLead!-car.dimensions.x*0.5-0.4
          if initial>start && initial<(i+1<gates.count ? gates[i+1].exit:meters) {initial=max(0,start);break}
        }
      }
      _=car.advance(initial/max(rate,0.1))
      if let guide=path.guide {
        while state.gate<guide.gates.count && guide.gates[state.gate].exit<car.distance {state.gate+=1}
        if guide.gates.indices.contains(state.gate),guide.gates[state.gate].line<=car.distance {state.granted=true}
        while state.leg+1<guide.segments.count && guide.segments[state.leg].end<car.distance {state.leg+=1}
      }
    }
    car.driver=state
    if !entryFree(car,atStart:offset==0) {return false}
    nextVehicle=key+1;running.append(car);return true
  }
  mutating func schedule(_ t:inout Town,people:Population,net g:StreetGraph,seed:Bool=false,land:Land?=nil,secondsPerHour:Float?=nil){
    let h=t.hour
    if h==nextHour && !seed {return}
    nextHour=h
    if !g.lanes.tidal.isEmpty {updateReversals(g,town:&t)}
    primeHighways(g,town:t)
    if cargoReceipts != nil {postFreight(&t)}
    parked=parked.filter{$0.value.owner != nil || $0.value.release>h}
    evaluateRoads(&t,graph:g,seed:seed)
    let hasClosures = !t.incidents.isEmpty || t.lift.values.contains(true)
    let closed=hasClosures ? Set(t.incidents.keys).union(t.lift.filter{$0.value}.keys):Set<Int>()
    let locations=Dictionary(uniqueKeysWithValues:t.lots.compactMap{l in g.address(l).map{(l.id,$0)}})
    schedulePeople(&t,people:people,net:g,seed:seed,land:land,secondsPerHour:secondsPerHour,locations:locations,closed:closed)
    freight(&t,graph:g,locations:locations,closures:closed,seed:seed,land:land,people:people)
  }
  private mutating func schedulePeople(_ t:inout Town,people:Population,net g:StreetGraph,seed:Bool,land:Land?,
                                       secondsPerHour:Float?,locations:[Int:Int],closed:Set<Int>){
    let h=t.hour
    let index=ParkingIndexCache.shared.get(graph:g,town:t,land:land)
    dropInvalidBays(index,town:t,graph:g)
    let lotMap=Dictionary(uniqueKeysWithValues:t.lots.indices.map{(t.lots[$0].id,$0)})
    var onTrip=assignedPeople
    for job in t.orders?.active ?? [] where job.courier>0 && job.vehicle != nil {onTrip.insert(job.courier)}
    if regional != nil && !people.isEmpty {
      scheduleVisits(t,people:people,graph:g,parking:index,busy:&onTrip,closed:closed,seed:seed)
    }
    var taken=BayInventory(self)
    let peak=[7,8,9,16,17,18].contains(h%24)
    let spread=secondsPerHour.map{$0>=10} ?? false
    let vacancies=max(0,Self.waitingLimit-(departures?.count ?? 0))
    let n=seed ? 148:spread ? min(vacancies,Self.offers(population:people.count,hour:h,secondsPerHour:secondsPerHour!)):(peak ? 24:(h%24<6 ? 3:10))
    let stride=spread ? max(1,people.visits/max(1,n*5)):max(1,people.count/11000)
    let candidates=seed ? []:people.offered(maximum:n*4,stride:stride)
    let useSchedule = !seed && !candidates.isEmpty
    let maximum=useSchedule ? candidates.count:(seed ? min(people.count,n*7):0)
    let dispatchBudget=seed ? 6:min(18,(peak ? 4:2)+n/24+(t.market.performance==nil ? 0:3))
    var taxi=CabDispatch(town:t,addresses:locations,traffic:self,limit:dispatchBudget,people:people)
    let bikes=t.cycling.map{BikeCatchment($0)}
    let measured=preferences.laneChoice && n>0 && !running.isEmpty ? QueueSurvey(running):nil
    var local=0,nonMotorized=0
    for i in 0..<maximum {
      if local>=n || reservedCount>=Self.cap {break}
      let r:Resident,from:Int,to:Int,own:Int64
      if useSchedule {
        let v=candidates[i]
        guard let position=people.find(Int(v.actor)) else{continue}
        r=people[position];from=Int(v.origin);to=Int(v.destination)
        if let a=people.card(r.number) {
          if a.flags&2 != 0 || a.due>0 {continue}
          own=a.parked
        } else {own=0}
      } else {
        r=people[Int(hashF(h*211+i*653)*Float(people.count))%people.count]
        guard r.employer>0,let person=people.card(r.number),person.flags&2==0 else{continue}
        from=Int(person.location);to=from==r.home ? r.employer:r.home
        own=person.parked
      }
      guard let a=locations[from],let b=locations[to],onTrip.insert(r.number).inserted,
            let residence=lotMap[from],let employer=lotMap[to] else{continue}
      let meters=distance(g.nodes[a].xyz,g.nodes[b].xyz)
      let mode=useSchedule ? Int(candidates[i].mode):0
      let walk=own==0 || meters<85 || (useSchedule && mode != 0 && own>0 && candidates[i].purpose != 5)
      let start=t.lots[residence]
      let destination=t.lots[employer]
      if useSchedule,let bikes,nonMotorized<n/2+1,
         hireRide(r,start:start,end:destination,from:a,to:b,mode:mode,trip:Int(candidates[i].purpose),
                  meters:meters,town:&t,graph:g,closed:closed,near:bikes) {
        if spread {setDeparture(h,Int(candidates[i].leaveMinute),actor:r.number)}
        local+=1;nonMotorized+=1;continue
      }
      if r.years>=16,taxi.requests(r,at:h,distance:meters,owns:own != 0,mode:mode,seed:seed,tariff:t.cityPolicy.fare),
         taxi.send(r,from:start,to:destination,pickup:a,drop:b,t:t,graph:g,traffic:&self,closed:closed,land:land) {
        if let driver=running.last?.driver?.operatorID {onTrip.insert(driver)}
        local+=1;continue
      }
      let progress=seed ? hashF(i)*0.92:0
      let hasVehicleHere=parkingLedger?.owners[r.number] != nil
      if !walk,commute(r,origin:start,destination:destination,town:t,streets:g,index:index,bookings:&taken,seed:progress,owners:people,
                       purpose:useSchedule ? Int(candidates[i].purpose):0,queues:measured) {
        if let motor=running.last?.model?.roadMode {
          running[running.count-1].driver?.street=StreetParty(lead:StreetPerson(r),mode:motor == .motorcycle ? .motorcycle:.electric)
        }
        if spread && useSchedule && !hasVehicleHere {setDeparture(h,Int(candidates[i].leaveMinute),actor:r.number)}
        local+=1;continue
      }
      let purpose=useSchedule ? Int(candidates[i].purpose):0
      guard nonMotorized<n/2+1 else{continue}
      if streetTrip(r,people:people,start:start,destination:destination,from:a,to:b,mode:mode,purpose:purpose,
                    meters:meters,town:t,graph:g,closed:closed,land:land,progress:progress,busy:&onTrip) {
        if spread && useSchedule {setDeparture(h,Int(candidates[i].leaveMinute),actor:r.number)}
        local+=1;nonMotorized+=1
      }
    }
    if cabMeter != nil || taxi.open {
      if cabMeter==nil {cabMeter=CabMeter()}
      cabMeter?.pulse=taxi.market.current
    }
  }
  mutating func advance(_ dt:Float,town t:inout Town,net g:borrowing StreetGraph,land:borrowing Land?=nil) {
    guard dt>0,dt.isFinite else{return}
    let fixed:Double=0.10
    var pending=min(2.4,(residual ?? 0)+Double(dt))
    var wearStorage:[Float]=[]
    if pending+0.0000001>=fixed,!running.isEmpty,!t.wear.isEmpty,
       (pending+0.0000001>=fixed*2 || running.count>=t.wear.count) {
      var maxRoad = -1
      var valid=true
      for k in t.wear.keys {
        if k<0 || k>65536 {valid=false;break}
        if k>maxRoad {maxRoad=k}
      }
      if valid && maxRoad>=0 {
        var table=[Float](repeating:0,count:maxRoad+1)
        for (k,v) in t.wear {table[k]=v}
        wearStorage=table
      }
    }
    wearStorage.withUnsafeBufferPointer { wearBuf in
      while pending+0.0000001>=fixed {
        let next=pending-fixed
        let recordCounts = next+0.0000001 < fixed
        simulateStep(Float(fixed),town:&t,net:g,land:land,recordCounts:recordCounts,wearTable:wearBuf)
        pending=next
      }
    }
    residual=max(0,pending)
  }
  mutating func resetFlow() {
    queues=nil
    joinDepartures()
    for m in running {resolve(m,interrupted:true)}
    for visit in regional?.visiting ?? [] {cancelVisit(visit)}
    regional?.visiting=[]
    for (key,car) in parked where key<0 {
      if let id=car.owner {
        if transfers==nil {transfers=[]}
        transfers?.append(TripResolution(actor:id,destination:0,interrupted:true,releaseBay:true))
      }
    }
    let paid=parkingLedger?.charging
    let tolls=parkingLedger?.tolls
    parkingLedger=nil
    if let paid,!paid.isEmpty {parkingLedger=GarageLedger(charging:paid,tolls:tolls)}
    running.removeAll(keepingCapacity:false)
    parked.removeAll(keepingCapacity:false);obstructed=nil
    counts.removeAll();average=0;residual=0
  }
}
extension V4 {var xyz3:V3 {V3(x,y,z)}}
extension City {
  mutating func tickTraffic(_ dt:Float,_ streets:StreetGraph) {
    if traffic.departures != nil {traffic.releaseDue(calendar,hour:town.hour,graph:streets,town:town)}
    traffic.advance(dt,town:&town,net:streets,land:land)
  }
  mutating func scheduleTraffic(_ streets:StreetGraph,seed:Bool=false,secondsPerHour:Float?=nil) {
    traffic.schedule(&town,people:people,net:streets,seed:seed,land:land,
                     secondsPerHour:secondsPerHour ?? Float(calendar.rate.secondsPerHour))
  }

}
