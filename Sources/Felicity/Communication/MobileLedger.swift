import CivicCore
import Foundation
import simd

enum PhoneGroup:Int,Sendable {
    case stationary,street,platform,passengers,audience
}

struct Crowd:Sendable {
    var center:V2
    var count:Int
    let group:PhoneGroup
    let kbps:Int
    let penetration:Float
    let ward:Int
}

struct MobileDemand {
    var occupants:[Int32]
    var groups=[Crowd]()
    private var streets=[SIMD2<Int32>:Int]()

    init(_ counts:[Int32]) {occupants=counts}

    mutating func add(_ count:Int,at p:V2,group:PhoneGroup,kbps:Int,penetration:Float=1,ward:Int=0) {
        guard count>0,p.x.isFinite,p.y.isFinite,abs(p.x)<65536,abs(p.y)<65536 else{return}
        if group == .street {
            // Aggregate pedestrians and small vehicles by 36 m cells.
            // Passengers on a train or at a venue keep the exact location.
            let key=SIMD2<Int32>(Int32(floor(p.x/36)),Int32(floor(p.y/36)))
            if let i=streets[key] {
                let next=groups[i].count+count
                groups[i].center+=(p-groups[i].center)*(Float(count)/Float(next))
                groups[i].count=next
                return
            }
            streets[key]=groups.count
        }
        groups.append(Crowd(center:p,count:count,group:group,kbps:kbps,penetration:penetration,ward:ward))
    }

    mutating func event(_ town:Town,second:Int,index:[Int:Int]) {
        guard let show=town.market.performance,let start=town.market.festival,
              let i=index[show.venue],town.lots[i].inService else{return}
        let elapsed=(town.hour-start)*3600+second
        guard elapsed>=0,elapsed<show.kind.duration*3600 else{return}
        let site=town.lots[i]
        // Locals have already paid and arrived. Do not count invites or
        // departures as spectators, or give a spectator two phones.
        let locals=min(Int(occupants[i]),show.admitted.count)
        occupants[i]-=Int32(locals)
        let audience=locals+show.visitors
        guard audience>0 else{return}
        let launch=show.kind == .orbitalLaunch
        let traffic:Int
        if launch {
            // Video uploads rise during ignition, then tail off after ascent.
            traffic=show.launched==true ? (elapsed<360 ? 10_000:elapsed<1800 ? 5400:2100):1800
        }else{
            let end=show.kind.duration*3600
            let peak=elapsed<600 || abs(elapsed-end/2)<300 || end-elapsed<=600
            traffic=peak ? 5200:2400
        }
        // The public gate lies on the road side of the range, away from the pad.
        let point=launch ? site.center+perp(site.tangent)*site.footprint.y*0.49:site.center
        add(audience,at:point,group:.audience,kbps:traffic,ward:site.district)
    }
}

/// Accepted journeys use the same civil clock as service calls. The resident
/// solver settles a short trip at booking; the radio follows the actual
/// departure and arrival seconds instead. No changes to bookings or payroll.
struct MobileLedger:Sendable {
    var hour = -1
    var trips=[FelRadioTrip]()
    private var baseline=[Int32]()
    private var ids=[Int32]()
    private var index=[Int:Int]()
    private var population = -1
    private var locationRevision:UInt64=0

    // CELL contains the current hour's receipts. Location indexes and
    // demand samples are caches, rebuilt on the next radio refresh.
    func archiveTrips(at time:Int) -> [FelRadioTrip] {
        hour == time ? trips : []
    }

    func matchesArchive(_ other:Self,at time:Int) -> Bool {
        let lhs=archiveTrips(at:time),rhs=other.archiveTrips(at:time)
        guard lhs.count==rhs.count else{return false}
        // Compare the packed CELL wire bytes, including both ride legs
        // and the exact Float bits, without allocating two copies.
        return lhs.withUnsafeBytes { a in rhs.withUnsafeBytes { b in a.elementsEqual(b) } }
    }

    mutating func book(_ new:[FelRadioTrip],at time:Int,people:Population) {
        var carried=[FelRadioTrip]()
        if time==hour+1 {
            var reassigned=Set<Int32>()
            for var trip in trips where trip.finish>=3600 {
                if reassigned.isEmpty && !new.isEmpty {reassigned=Set(new.map(\.actor))}
                guard !reassigned.contains(trip.actor),let a=people.card(Int(trip.actor)),
                      (a.due>time && a.goal==trip.destination) || (a.due==0 && a.location==trip.destination) else{continue}
                trip.depart-=3600;trip.finish-=3600
                if trip.first.line>0 {trip.first.start-=3600}
                if trip.second.line>0 {trip.second.start-=3600}
                carried.append(trip)
                if carried.count+new.count>=Population.limit {break}
            }
        }
        trips=new
        if trips.count<Population.limit {trips.append(contentsOf:carried.prefix(Population.limit-trips.count))}
        hour=time
        population = -1
    }

    private mutating func seed(_ town:Town,_ people:Population) {
        // Trip receipts may move residents without changing either the
        // population or the lot IDs. A cold load must see the same addresses.
        let sameSites=ids.count==town.lots.count && zip(ids,town.lots).allSatisfy{Int($0.0)==$0.1.id}
        if sameSites,population==people.count,locationRevision==people.locationRevision {return}
        population=people.count
        locationRevision=people.locationRevision
        if !sameSites {
            ids=town.lots.map{Int32($0.id)}
            index=Dictionary(uniqueKeysWithValues:ids.enumerated().map{(Int($1),$0)})
        }
        baseline=Array(repeating:0,count:ids.count)
        if people.isEmpty || fel_roll_locations(people.pointerView,ids,&baseline,Int32(ids.count))==0 {
            baseline=town.lots.map{Int32(clamping:$0.residents)}
        }
    }

    mutating func demand(_ town:Town,people:Population,traffic:Traffic,second:Int)->MobileDemand {
        seed(town,people)
        var sample=MobileDemand(baseline)
        let now=(town.hour-hour)*3600+second
        var transit=TransitPhones(town,second:second)
        var active=Set<Int>()
        // A moving render vehicle is a promoted trip, excluded from the
        // strategic booking ledger. Pending curb departures remain at home.
        func relocate(_ id:Int,_ p:V2?,_ goal:Int=0) {
            guard id>0,active.insert(id).inserted,let card=people.card(id),
                  let from=index[Int(card.location)],sample.occupants[from]>0 else{return}
            if let p {
                sample.occupants[from]-=1
                sample.add(1,at:p,group:.street,kbps:1380)
            }else if let end=index[goal] {
                sample.occupants[from]-=1;sample.occupants[end]+=1
            }
        }
        for m in traffic.running {
            guard let d=m.driver,d.dueAt==nil else{continue}
            if let id=d.passengerID,(d.cab==nil || d.stopIndex==1) {relocate(id,m.position.plane)}
            if let id=d.street?.companion?.id {relocate(id,m.position.plane)}
            if let id=d.street?.partner?.id {relocate(id,m.position.plane)}
            if let id=d.operatorID {relocate(id,m.position.plane)}
        }
        for receipt in traffic.transfers ?? [] where !receipt.interrupted {relocate(receipt.actor,nil,receipt.destination)}
        if hour>=0 && now>=0 {
            for v in trips where v.finish>now {
                let source=Int(v.origin),goal=Int(v.destination)
                guard !active.contains(Int(v.actor)),let a=index[source],let b=index[goal] else{continue}
                let settled=v.finish>=3600 ? a:b
                guard sample.occupants[settled]>0 else{continue}
                sample.occupants[settled]-=1
                if now<v.depart {sample.occupants[a]+=1;continue}
                let mid=V2(v.viaX,v.viaZ)
                if v.mode==2 {
                    if let p=transit.street(v,from:town.lots[a].center,to:town.lots[b].center,now:now) {
                        sample.add(1,at:p,group:.street,kbps:1380)
                    }
                }else{
                    let f=Float(now-Int(v.depart))/Float(max(1,Int(v.finish)-Int(v.depart)))
                    let p=f<0.5 ? lerp(town.lots[a].center,mid,2*f):lerp(mid,town.lots[b].center,2*f-1)
                    sample.add(1,at:p,group:.street,kbps:1380)
                }
            }
        }
        transit.apply(to:&sample)
        sample.event(town,second:second,index:index)
        return sample
    }
}
