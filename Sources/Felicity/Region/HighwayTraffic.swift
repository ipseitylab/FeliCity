import Foundation
import simd

/// References stable OutsideLink IDs, not road IDs (an upgrade can split
/// either road). Zero denotes a local address on the corresponding end.
struct HighwayJourney:Codable,Sendable,Equatable {
    var from:Int
    var to:Int
    var through:Bool {from != 0 && to != 0}
    var label:String {through ? "passingTraffic":from==0 ? "driveAbroad":"driveHome"}
    func valid(_ move:Move)->Bool {
        guard (0...1_000_000_000).contains(from),(0...1_000_000_000).contains(to),from != to,
              let driver=move.driver,move.line==0,move.kind==0 || move.kind==1 else{return false}
        if through {return driver.passengerID==nil && driver.cargoID==nil && move.origin==0 && move.destination==0}
        return move.kind==0 && (driver.passengerID ?? 0)>0 && (from==0 ? move.origin>0:move.destination>0)
    }
}

struct RegionalFlow:Codable,Sendable,Equatable {
    struct Visit:Codable,Sendable,Equatable {
        let actor,gate,home,paint:Int
        let car:VehicleModel
        let due:Double
        var valid:Bool {
            (1...Int(Int32.max)).contains(actor) && (1...1_000_000_000).contains(home) &&
                (1...1_000_000_000).contains(gate) && (0...0xffffff).contains(paint)
                && car.group == .motorCars && (0...1.1e10).contains(due)
        }
    }
    static let visitLimit=64
    var visiting=[Visit]()
    var nextEntry:Double=0
    var sequence=0
    var crossed=0,departed=0,returned=0
    var valid:Bool {
        (0...1.1e10).contains(nextEntry) && [sequence,crossed,departed,returned].allSatisfy{(0...1_000_000_000_000).contains($0)}
            && visiting.count<=Self.visitLimit && visiting.allSatisfy(\.valid)
            && Set(visiting.map(\.actor)).count==visiting.count
    }
}

extension Traffic {
    mutating func cancelVisit(_ visit:RegionalFlow.Visit) {
        if transfers==nil {transfers=[]}
        transfers?.append(TripResolution(actor:visit.actor,destination:visit.home,interrupted:true,releaseBay:nil))
    }

    /// A discretionary intercity visit keeps the resident, car and home bay
    /// together. While off-map the resident remains occupied, with no Move
    /// on the road. Re-route home using the current streets and permissions.
    mutating func scheduleVisits(_ town:Town,people:Population,graph:StreetGraph,parking:ParkingIndex,
                                 busy:inout Set<Int>,closed:Set<Int>,seed:Bool) {
        let ports=graph.highwayPorts(town)
        let returning=ports.filter{$0.link.inbound}
        var waiting=regional?.visiting ?? []
        // A blocked driveway must not keep everyone farther back in the
        // queue from trying their own journey on a later shift.
        if waiting.count>6 {
            let start=town.hour%waiting.count
            waiting=Array(waiting[start...]+waiting[..<start])
        }
        var keep=[RegionalFlow.Visit]()
        var budget=6
        for visit in waiting {
            guard let card=people.card(visit.actor),card.homeBay>0,let j=parking.byLot[Int(card.homeBay>>12)],
                  Int(card.homeBay&4095)<parking.sites[j].count,Int(card.location)==visit.home else{
                cancelVisit(visit)
                continue
            }
            guard visit.due<=simulationTime,budget>0,reservedCount<Self.cap,!returning.isEmpty,
                  let profile=graph.highwayProfile(visit.car,driver:visit.actor,town:town,at:simulationTime) else{
                keep.append(visit)
                continue
            }
            let site=parking.sites[j],slot=Int(card.homeBay&4095)
            let ticket=site.book(slot,to:visit.home,privateAccess:true)
            var back=false
            budget-=1
            for port in returning.sorted(by:{$0.link.id==visit.gate && $1.link.id != visit.gate}).prefix(4) {
                guard var ride=graph.curbTrip(port.node,site.at,from:nil,to:site.drive?.curbPoint ?? ticket.position.plane,
                                               profile:profile,town:town,usage:counts,closed:closed) else{continue}
                if let drive=site.drive {ride.enter(drive,slot:slot)}else{ride.parkAt(ticket)}
                if add(ride,origin:0,to:visit.home,kind:0,rate:22,color:visit.paint,passenger:visit.actor,
                       booking:ticket,model:visit.car,look:.privateUse) {
                    running[running.count-1].highway=HighwayJourney(from:port.link.id,to:0)
                    back=true
                    break
                }
            }
            if !back {keep.append(visit)}
        }
        if !waiting.isEmpty {regional?.visiting=keep}

        let hour=town.hour%24
        let exits=ports.filter{$0.link.export}
        guard !exits.isEmpty,!returning.isEmpty,seed || (6...21).contains(hour),
              !people.isEmpty,reservedCount<Self.cap else{return}
        let inTransit=running.filter{$0.highway?.to ?? 0 > 0 && $0.highway?.from==0}.count
        let room=RegionalFlow.visitLimit-inTransit-keep.count
        let weekend=town.day%7>=5
        var offers=min(room,1+min(4,people.count/3500)+(weekend ? 1:0))
        guard offers>0 else{return}
        var candidates=people.freeOwners(hour:town.hour,limit:16)
        // Also include employed drivers who are actually free at home.
        let offset=(town.hour &* 8741)%people.count
        for i in 0..<min(160,people.count) {
            let r=people[(offset+i)%people.count]
            if r.employer==0 || seed || weekend || hour>=17 {candidates.append(r.number)}
        }
        var tried=Set<Int>(),searches=0
        for id in candidates {
            if offers<=0 || searches>=12 || reservedCount>=Self.cap {break}
            guard tried.insert(id).inserted,!busy.contains(id),let i=people.find(id),
                  let card=people.card(id),card.flags & 27==0,card.due==0,card.campus==0,
                  card.homeBay>0,card.parked==card.homeBay,let j=parking.byLot[Int(card.homeBay>>12)] else{continue}
            let owner=people[i],site=parking.sites[j],slot=Int(card.homeBay&4095)
            guard owner.home==Int(card.location),owner.home==site.lot,owner.years>=18,owner.fitness>=35,slot<site.count,
                  let drive=site.drive else{continue}
            let old=parked[Int(card.homeBay)]
            let car=old?.model ?? VehicleModel.owner(id)
            guard old==nil || old?.owner==id,car.group == .motorCars,
                  let profile=graph.highwayProfile(car,driver:id,town:town,at:simulationTime) else{continue}
            for k in 0..<min(3,exits.count) {
                let port=exits[(id+town.hour+k)%exits.count]
                searches+=1
                guard var ride=graph.curbTrip(site.at,port.node,from:drive.curbPoint,to:nil,
                                              profile:profile,town:town,usage:counts,closed:closed),
                      let entry=ride.points.first,canExitDriveway(from:drive.berth(slot).position,at:entry),
                      returning.contains(where:{gate in
                          graph.curbTrip(gate.node,site.at,from:nil,to:drive.curbPoint,profile:profile,
                                         town:town,usage:counts,closed:closed) != nil
                      }) else{continue}
                ride.leave(drive,slot:slot)
                let paint=old.map{Int($0.attitude.y)} ?? car.rgb(id,paint:.privateUse)
                guard add(ride,origin:owner.home,to:0,kind:0,rate:22,color:paint,passenger:id,
                          model:car,look:.privateUse) else{break}
                running[running.count-1].highway=HighwayJourney(from:0,to:port.link.id)
                parked.removeValue(forKey:Int(card.homeBay))
                parkingLedger?.owners.removeValue(forKey:id)
                busy.insert(id)
                offers-=1
                break
            }
        }
    }
}

extension StreetGraph {
    struct HighwayPort {
        var link:OutsideLink
        var node:Int
        var direction:V2
    }
    /// A local freight depot can also have mode highwayGate. Only actual
    /// endpoints on the boundary admit background passenger traffic.
    func highwayPorts(_ town:Town)->[HighwayPort] {
        (town.gateways ?? []).compactMap{link in
            guard link.mode == .highwayGate,link.limit>0,let node=link.node(self),
                  roadGates.contains(node) else{return nil}
            return HighwayPort(link:link,node:node,direction:RegionalApproach.outward(nodes[node].xyz.plane))
        }
    }

    func highwayProfile(_ stock:VehicleModel,driver:Int,town:Town,at time:Double,truck:Bool=false)->TravelProfile? {
        var profile=TravelProfile(user:truck ? .freightTruck:.privateCar,stock:stock,variation:0.07,driverID:driver,clock:time)
        profile.avoidLanes=town.blockedLanes
        guard policies(town).restrict(&profile,mode:truck ? .freight:.household,power:stock.power) else{return nil}
        return profile
    }
}

extension Traffic {
    /// A saved traffic stream owns its release clock. Never prefill it again
    /// on reload, including when the player has intentionally closed a gate.
    mutating func primeHighways(_ graph:StreetGraph,town:Town) {
        if regional==nil && !graph.roadGates.isEmpty {admitHighwayTraffic(graph,town:town)}
    }

    // Traffic uses physical seconds, like signal phases. Only the demand
    // curve follows local time. A faster calendar must not flood the roads.
    static let throughLimit=160
    mutating func admitHighwayTraffic(_ graph:StreetGraph,town:Town) {
        let first=regional==nil
        var state=regional ?? RegionalFlow()
        let now=simulationTime
        state.nextEntry=now+4
        defer{regional=state}
        let ports=graph.highwayPorts(town)
        guard ports.count>=2,reservedCount<Self.cap-64 else{return}
        let active=running.lazy.filter{$0.highway?.through==true}.count
        var budget=min(Self.throughLimit-active,Self.cap-64-reservedCount)
        guard budget>0 else{return}
        let hour=town.hour%24
        let interval:Double=(7...9).contains(hour) || (16...19).contains(hour) ? 17:hour<6 ? 39:25
        let closure=Set(town.incidents.keys).union(town.lift.filter{$0.value}.keys)
        let serial=state.sequence
        state.sequence+=1
        // The initial snapshot represents vehicles already travelling at
        // load time. All later departures start at an actual map boundary.
        let attempts=first ? min(ports.count,8):1
        var served=0,capacity=100
        for j in 0..<attempts where budget>0 {
            let source=ports[(serial+j)%ports.count]
            guard source.link.inbound else{continue}
            let exits=ports.filter{$0.link.export && $0.direction != source.direction &&
                graph.component[$0.link.road]==graph.component[source.link.road]}
            guard !exits.isEmpty else{continue}
            let turn=(serial/ports.count)%exits.count
            for k in 0..<min(3,exits.count) {
                let target=exits[(turn+k)%exits.count]
                let flow=min(source.link.capacity,target.link.capacity)
                let journey=HighwayJourney(from:source.link.id,to:target.link.id)
                let seed=serial &* 109 &+ j &* 23 &+ source.link.id
                let truck = !first && hashF(seed)<0.17
                let car=VehicleModel.choose(VehicleModel.cars,seed:seed) ?? .cirrus
                func path(_ stock:VehicleModel,_ freight:Bool)->Journey? {
                    guard let p=graph.highwayProfile(stock,driver:seed,town:town,at:now,truck:freight) else{return nil}
                    return graph.drive(source.node,target.node,profile:p,control:town.rules,usage:counts,wear:town.wear,closures:closure)
                }
                let freight=(first || truck) ? path(.boxTruck,true):nil
                let passenger=truck && freight != nil ? nil:path(car,false)
                guard let meters=passenger?.guide?.distance ?? freight?.guide?.distance else{continue}
                let spacing=Float(interval)*21*100/Float(flow)
                let number=first ? min(budget,max(2,min(64,Int(meters/spacing)))):1
                for slot in 0..<number {
                    let key=seed &+ slot &* 541
                    let heavy=freight != nil && (passenger==nil || slot%6==3)
                    guard let trip=heavy ? freight:passenger else{continue}
                    let offset=slot==0 ? 0:(Float(slot)+0.56*(hashF(key)-0.5))/Float(number)
                    // Do not place a pre-existing car inside a turn or in
                    // the braking zone of a red signal.
                    if offset>0,let guide=trip.guide,guide.gates.contains(where:{
                        let m=offset*guide.distance
                        return m > $0.line-58 && m < $0.exit+12
                    }) {continue}
                    let model:VehicleModel=heavy ? .boxTruck:(VehicleModel.choose(VehicleModel.cars,seed:key) ?? car)
                    let stock=heavy || model.power==car.power ? model:car
                    let speed:Float=(heavy ? 18:22)+hashF(key &+ 345)*3
                    if add(trip,origin:0,to:0,kind:heavy ? 1:0,rate:speed,
                           color:stock.rgb(key,paint:.privateUse),offset:offset,model:stock,look:.privateUse) {
                        running[running.count-1].highway=journey
                        budget-=1;served+=1
                    }
                }
                capacity=flow
                break
            }
        }
        if served>0 {
            let jitter=0.8+0.4*Double(hashF(serial &+ 791))
            state.nextEntry=now+max(1.5,interval*jitter*100/(Double(capacity)*Double(min(ports.count,8))))
        }
    }
}

extension Move {
    /// A through journey is between two border links. A road edit can
    /// change all the lane and road numbers between them, including the
    /// road underneath this car. Never substitute an inland freight depot.
    func refitThrough(_ graph:StreetGraph,town:Town,ports:[StreetGraph.HighwayPort],
                      usage:[Int:Int],closed:Set<Int>,clock:Double)->Move? {
        guard let journey=highway,journey.through,let model,let driver,
              let target=ports.first(where:{$0.link.id==journey.to && $0.link.export}),
              let profile=graph.highwayProfile(model,driver:driver.id,town:town,at:clock,truck:kind==1) else{return nil}
        func path(_ node:Int,_ options:TravelProfile)->Journey? {
            graph.drive(node,target.node,profile:options,control:town.rules,usage:usage,wear:town.wear,closures:closed)
        }
        // Project onto the surviving lane, not the nearest survey sample
        // (the latter can move a driver backwards by half a segment).
        if let from=graph.refitNode(position,road:road,for:roadUser,heading:dir),
           let number=graph.refitLane(from,near:position,facing:dir,profile:profile,rules:town.rules,blocked:closed) {
            let node=graph.nodes[from]
            let at=graph.lanes.station[from]+dot((position-node.xyz).plane,-perp(node.normal))
            for k in graph.lanes.corridors(from,road:node.road) {
                let run=graph.lanes.runs[k]
                guard let lane=run.lanes.first(where:{graph.lanes.lanes[$0].number==number}) else{continue}
                var policy=profile
                policy.startOn=LanePosition(lane:lane,station:clamp(at,run.lo,run.hi))
                if let trip=path(from,policy),let first=trip.points.first,
                   distance_squared(first,position)<36,let next=refitted(trip) {return next}
            }
        }
        // The occupied pavement or the last exit ahead has disappeared.
        // Carry this same driver, cargo class and progress onto the bypass.
        guard let source=ports.first(where:{$0.link.id==journey.from && $0.link.inbound}),
              let trip=path(source.node,profile),let metres=trip.guide?.distance else{return nil}
        // A previous edit may already have trimmed the trip to the lane
        // occupied at that time. Include the approach already covered so a
        // second edit cannot send a driver on the bridge back to the border.
        let entry=graph.nodes[source.node].xyz
        let skipped=simd_distance(entry,route[0])
        let prior:Float=skipped>32 ? skipped:0
        let fraction=(prior+distance)/max(0.1,prior+length)
        return refitted(trip,at:clamp(fraction*metres,0,max(0,metres-0.1)))
    }
}
