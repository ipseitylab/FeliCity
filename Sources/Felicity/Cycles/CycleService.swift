import Foundation
import simd
import FelicityContracts

enum BaySize:Int,Codable,Sendable,CaseIterable {
    case corner=6,regular=10,plaza=16
    var price:Int64 {Int64(rawValue*7200+18700)}
}
/// A painted place can be free, in use, held by an arriving rider, or
/// reserved for a future departure. No physical posts or locks on the ground.
enum BikeSpace:Sendable,Equatable,Codable {
    case free,parked(Int),departure(Int),arrival(Int)
    var physical:Int? {
        switch self {case .parked(let k),.departure(let k):k;default:nil}
    }
    var bookable:Bool {if case .parked=self {true}else{false}}
}
struct ParkPose:Sendable,Equatable,Codable {
    var point:V3
    var forward:V2
    var slope:Float
    var valid:Bool {
        abs(point.x)<17000 && abs(point.z)<17000 && abs(point.y)<1000 &&
        abs(length_squared(forward)-1)<0.014 && abs(slope)<=0.15
    }
}
struct PaintedBay:Sendable,Equatable,Codable {
    var node:Int
    var stalls:[ParkPose]
    var edges:[V3]
    var half:Float
    var center:V3 {edges[edges.count/2]}
    var capacity:Int {stalls.count-2}
    var valid:Bool {
        node>=0 && (6...18).contains(stalls.count) && edges.count==stalls.count+1 &&
        (0.48...1.2).contains(half) && stalls.allSatisfy(\.valid) &&
        edges.allSatisfy{abs($0.x)<17000 && abs($0.z)<17000 && abs($0.y)<1000}
    }
}
struct HireBay:Codable,Equatable,Sendable,Identifiable {
    let id:Int
    var road,side,zone:Int
    var anchor:V2
    var size:BaySize
    var strip:PaintedBay?
    var closed=false
    var places:[BikeSpace]
    var online:Bool {!closed && strip != nil}
    var capacity:Int {max(0,places.count-2)}
    var quota:Int {(capacity*3+4)/5}
    var parked:Int {places.reduce(0){$0+($1.physical==nil ? 0:1)}}
    var available:Int {online ? places.reduce(0){$0+($1.bookable ? 1:0)}:0}
    var outside:Int {places.suffix(2).reduce(0){$0+($1.physical==nil ? 0:1)}}
    var active:Int {places.prefix(capacity).filter{$0 != .free}.count}
    var valid:Bool {
        (1...20_000_000).contains(id) && road>0 && (side == 1 || side == -1) && (0..<128).contains(zone) &&
            abs(anchor.x)<17000 && abs(anchor.y)<17000 && (4...size.rawValue).contains(capacity) &&
            (strip?.valid ?? true) && (strip?.capacity ?? capacity)==capacity
    }
    var center:V2 {strip?.center.plane ?? anchor}
    func supplies(_ id:Int)->Bool {id/32==self.id && id%32<quota}
    var bikes:Range<Int> {id*32..<(id*32+quota)}
    init(id:Int,road:Int,side:Int,zone:Int,anchor:V2,size:BaySize,strip:PaintedBay) {
        self.id=id;self.road=road;self.side=side;self.zone=zone;self.anchor=anchor;self.size=size
        self.strip=strip;places=Array(repeating:.free,count:strip.stalls.count)
    }
}
struct BikeRide:Sendable,Codable,Equatable {
    let bicycle,actor,from,to,pickup,drop:Int
    var rolling=false
}
struct CycleService:Sendable,Codable,Equatable {
    static let limit=1024
    var next=1
    var bays=[HireBay]()
    var claims=[Int:BikeRide]()
    var rides=0,misplaced=0,tidied=0,returns=0
    var fleet:Int {bays.reduce(0){$0+$1.quota}}
    var busy:Int {claims.values.reduce(0){$0+($1.rolling ? 1:0)}}
    private func insertion(_ id:Int)->Int {
        var lo=0,hi=bays.count
        while lo<hi {
            let mid=(lo+hi)/2
            if bays[mid].id<id {lo=mid+1}else{hi=mid}
        }
        return lo
    }
    func index(_ id:Int)->Int? {
        let i=insertion(id)
        return i<bays.count && bays[i].id==id ? i:nil
    }
    var valid:Bool {
        guard bays.count<=Self.limit,(1...20_000_001).contains(next),
              zip(bays,bays.dropFirst()).allSatisfy({$0.id<$1.id}),bays.allSatisfy({$0.valid && $0.id<next}),
              claims.count<=Traffic.cap,[rides,misplaced,tidied,returns].allSatisfy({(0...100_000_000_000).contains($0)}) else{return false}
        let origins=Dictionary(uniqueKeysWithValues:bays.enumerated().map{($1.id,$0)})
        var present=Set<Int>(),incoming=Set<Int>(),held=Set<Int>(),actors=Set<Int>()
        for bay in bays {
            for (i,place) in bay.places.enumerated() {
                if let key=place.physical,!present.insert(key).inserted{return false}
                switch place {
                case .arrival(let key):
                    guard let trip=claims[key],trip.to==bay.id,trip.drop==i,incoming.insert(key).inserted else{return false}
                case .departure(let key):
                    guard let trip=claims[key],!trip.rolling,trip.from==bay.id,trip.pickup==i,held.insert(key).inserted else{return false}
                default:break
                }
            }
        }
        for (key,trip) in claims {
            guard trip.bicycle==key,(1...Int(Int32.max)).contains(trip.actor),trip.from != trip.to,actors.insert(trip.actor).inserted,
                  let source=origins[trip.from],let target=origins[trip.to],
                  bays[source].online,bays[target].online,bays[source].places.indices.contains(trip.pickup),
                  incoming.contains(key),trip.rolling ? present.insert(key).inserted:held.contains(key) else{return false}
        }
        return present==Set(bays.flatMap(\.bikes))
    }
    /// On a layout change, retain parked and reserved bikes in place. Only
    /// unplaced units go through the van. Site IDs also identify the supply
    /// contract, so demolition and undo cannot duplicate an issued bike.
    mutating func balance() {
        let inventory=Set(bays.flatMap(\.bikes))
        var missing=inventory
        for key in claims.keys.sorted() {
            guard let trip=claims[key] else{continue}
            if !inventory.contains(key) || index(trip.from)==nil || index(trip.to)==nil {
                cancel(key)
            } else if trip.rolling {missing.remove(key)}
        }
        for i in bays.indices {
            for j in bays[i].places.indices {
                if let b=bays[i].places[j].physical,missing.remove(b)==nil {bays[i].places[j] = .free}
            }
        }
        for key in missing.sorted() {
            let home=index(key/32)
            var i=home.flatMap{bays[$0].active<bays[$0].capacity ? $0:nil} ??
                  bays.indices.first{bays[$0].active<bays[$0].capacity}
            if i==nil {
                // A site may close while most of the fleet is booked. Free
                // one destination hold, never a rolling or a physical bike.
                if let reserved=claims.values.filter({!$0.rolling && $0.drop<(index($0.to).map{bays[$0].capacity} ?? 0)}).min(by:{$0.bicycle<$1.bicycle}) {
                    cancel(reserved.bicycle)
                    i=index(reserved.to)
                }
            }
            if let i,let j=bays[i].places.prefix(bays[i].capacity).firstIndex(of:.free) {
                bays[i].places[j] = .parked(key)
            }
        }
    }
    mutating func install(_ bay:HireBay)throws {
        guard bays.count<Self.limit,bay.valid,index(bay.id)==nil else{throw Violation("capacity")}
        bays.insert(bay,at:insertion(bay.id));next=max(next,bay.id+1)
        balance()
    }
    mutating func remove(_ id:Int) {
        bays.removeAll{$0.id==id}
        balance()
    }
    /// All inventory changes go through these three transitions. A held
    /// bicycle remains visible at the origin until the actual departure.
    mutating func reserve(_ trip:BikeRide)->Bool {
        guard let i=index(trip.from),let j=index(trip.to),i != j,bays[i].online,bays[j].online,
              !trip.rolling,(1...Int(Int32.max)).contains(trip.actor),claims[trip.bicycle]==nil,!claims.values.contains(where:{$0.actor==trip.actor}),
              bays[i].places.indices.contains(trip.pickup),
              bays[j].places.indices.contains(trip.drop),bays[i].places[trip.pickup] == .parked(trip.bicycle),
              bays[j].places[trip.drop] == .free else{return false}
        bays[i].places[trip.pickup] = .departure(trip.bicycle)
        bays[j].places[trip.drop] = .arrival(trip.bicycle)
        claims[trip.bicycle]=trip
        return true
    }
    mutating func depart(_ key:Int)->Bool {
        guard let q=claims[key],!q.rolling,let i=index(q.from),let j=index(q.to),
              bays[i].online,bays[j].online,bays[i].places.indices.contains(q.pickup),bays[i].places[q.pickup] == .departure(key) else{return false}
        bays[i].places[q.pickup] = .free
        claims[key]?.rolling=true
        return true
    }
    @discardableResult
    mutating func settle(_ key:Int)->Bool {
        guard let q=claims[key],q.rolling,let j=index(q.to),bays[j].online,bays[j].places.indices.contains(q.drop),
              bays[j].places[q.drop] == .arrival(key) else{cancel(key);return false}
        claims[key]=nil;bays[j].places[q.drop] = .parked(key)
        rides+=1
        if q.drop>=bays[j].capacity {misplaced+=1}
        return true
    }
    mutating func cancel(_ key:Int) {
        guard let q=claims.removeValue(forKey:key) else{return}
        if let j=index(q.to),bays[j].places.indices.contains(q.drop),bays[j].places[q.drop] == .arrival(key) {
            bays[j].places[q.drop] = .free
        }
        if let i=index(q.from),bays[i].places.indices.contains(q.pickup),
           bays[i].places[q.pickup] == .departure(key) || bays[i].places[q.pickup] == .free {
            bays[i].places[q.pickup] = .parked(key)
        } else if let i=bays.indices.first(where:{bays[$0].active<bays[$0].capacity}),
                  let j=bays[i].places.prefix(bays[i].capacity).firstIndex(of:.free) {
            bays[i].places[j] = .parked(key)
        } else if let j=index(q.to),bays[j].places.indices.contains(q.drop),bays[j].places[q.drop] == .free {
            bays[j].places[q.drop] = .parked(key)
        }
        returns+=1
    }
}

extension CycleService {
    /// Hold an arrival place and a bicycle through the walking transfer.
    /// When policy or a street edit removes either endpoint, release both.
    mutating func applyRules(_ rules:[CyclePolicy],active:Set<Int>?=nil) {
        for i in bays.indices {
            let d=bays[i].zone
            bays[i].closed = !rules.indices.contains(d) || rules[d].sharing == .suspended
        }
        for key in claims.keys.sorted() {
            guard let ride=claims[key] else{continue}
            if active?.contains(key)==false || index(ride.from).map({bays[$0].online}) != true ||
               index(ride.to).map({bays[$0].online}) != true {cancel(key)}
        }
    }
    mutating func tidy(_ rules:[CyclePolicy],hour:Int) {
        // No sudden reset of inventory. Move one actual stray per crew
        // visit. A crowded bay can send surplus units to a nearby shortage.
        for i in bays.indices where bays[i].online {
            let diligent=rules[bays[i].zone].sharing == .orderly
            guard (hour+bays[i].id)%(diligent ? 2:16)==0 else{continue}
            guard let spot=bays[i].places.indices.last(where:{$0>=bays[i].capacity && bays[i].places[$0].bookable}),
                  case .parked(let bike)=bays[i].places[spot] else{continue}
            if let target=bays[i].places.prefix(bays[i].capacity).firstIndex(of:.free) {
                bays[i].places[spot] = .free;bays[i].places[target] = .parked(bike);tidied+=1
            }
        }
        if hour%6==4 {
            var short=bays.indices.filter{bays[$0].online && bays[$0].available*2<bays[$0].quota && bays[$0].active<bays[$0].capacity}
            for i in bays.indices where !short.isEmpty && bays[i].online && bays[i].available>bays[i].quota {
                let pos=bays[i].center
                guard let k=short.indices.min(by:{
                    distance_squared(pos,bays[short[$0]].center)<distance_squared(pos,bays[short[$1]].center)
                }) else{break}
                let j=short.remove(at:k)
                guard let a=bays[i].places.lastIndex(where:{$0.bookable}),
                      let b=bays[j].places.prefix(bays[j].capacity).firstIndex(of:.free) else{continue}
                if a>=bays[i].capacity {tidied+=1}
                bays[j].places[b]=bays[i].places[a];bays[i].places[a] = .free
            }
        }
    }
}
extension Town {
    var cycleRules:[CyclePolicy] {districts.indices.map{cyclePolicy($0)}}
    mutating func serviceBikes() {
        if cycling != nil {
            let policy=cycleRules
            cycling?.applyRules(policy)
            cycling?.tidy(policy,hour:hour)
        }
        cycleReport=CycleReport(self)
    }
}
extension City {
    /// Reproject stored requests whenever their road, frontage or boundary
    /// changes. A failed fit suspends the site rather than leaving its bikes
    /// inside an upgraded carriageway. Its capacity survives an undo.
    mutating func checkBays(_ built:BuiltWorld,geometry:Bool=true) {
        town.surveyStreets(built.streets)
        guard var service=town.cycling else{return}
        func activeHire(_ m:Move)->Int? {
            guard let d=m.driver,d.stopIndex<2 else{return nil}
            return d.hire?.bike
        }
        let expected=Set(traffic.running.compactMap(activeHire)+(traffic.departures ?? []).compactMap(activeHire))
        if geometry {
            let survey=SidewalkSurvey(self,built)
            var fitted=[HireBay]()
            for i in service.bays.indices {
                let was=service.bays[i]
                var bay=was
                if let measured=try? survey.proposal(was.anchor,size:was.size,existing:was,against:fitted) {
                    bay.strip=measured.strip;bay.zone=measured.zone;bay.anchor=measured.anchor
                }else {bay.strip=nil}
                if was.strip != bay.strip {
                    for q in service.claims.values.filter({$0.from==bay.id || $0.to==bay.id}) {service.cancel(q.bicycle)}
                    bay.places=service.bays[i].places
                }
                service.bays[i]=bay;fitted.append(bay)
            }
        } else {
            for i in service.bays.indices {
                service.bays[i].zone=town.jurisdiction(service.bays[i].center,fallback:service.bays[i].zone)
            }
        }
        service.applyRules(town.cycleRules,active:expected)
        town.cycling=service
        if !expected.isEmpty {
            traffic.joinDepartures()
            for i in traffic.running.indices {
                let m=traffic.running[i]
                if let key=m.driver?.hire?.bike,(m.driver?.stopIndex ?? 0)<2,service.claims[key]==nil {
                    traffic.resolve(m,interrupted:true);traffic.running[i].rate = -1
                }
            }
            traffic.running.removeAll{$0.rate<0}
            traffic.separateDepartures()
        }
        town.cycleReport=CycleReport(town)
    }
}

extension Traffic {
    /// Arrival markers must refer to a real travelling actor. A delivery
    /// receipt can also be in transit between the street and the next
    /// settlement pass while a city is being saved.
    func bikeReservationsMatch(_ pool:CycleService?)->Bool {
        let outstanding=pool?.claims ?? [:]
        var seen=Set<Int>()
        func matches(_ car:Move)->Bool {
            guard let state=car.driver,let leg=state.hire else{return true}
            guard (0...2).contains(state.stopIndex) else{return false}
            if state.stopIndex==2 {return car.kind==4}
            guard let q=outstanding[leg.bike],q.actor==state.passengerID,
                  q.rolling==(state.stopIndex==1),seen.insert(leg.bike).inserted else{return false}
            return car.kind==(q.rolling ? 9:4)
        }
        guard running.allSatisfy(matches),departures?.allSatisfy(matches) != false else{return false}
        if let transfers {
            for t in transfers where t.interrupted {
                if let key=t.hire,let q=outstanding[key],q.actor==t.actor {seen.insert(key)}
            }
        }
        return outstanding.count==seen.count
    }
}
