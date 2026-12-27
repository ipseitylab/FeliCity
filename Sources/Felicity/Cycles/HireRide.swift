import Foundation
import simd

struct HireLeg:Codable,Sendable,Equatable {
    let bike:Int
    let walking,riding:Float
    let track:Bool
    var valid:Bool {bike>=32 && (0.4...2.5).contains(walking) && (2...7).contains(riding)}
}
/// Query only cells around the two destinations, then validate the actual
/// routes for both walk transfers. No city-wide bicycle search per resident.
struct BikeCatchment {
    var index=[Int:[Int]]()
    static func key(_ p:V2)->Int {Int(floor(p.x/240))+4096*Int(floor(p.y/240))}
    init(_ pool:CycleService) {
        for i in pool.bays.indices where pool.bays[i].online {
            index[Self.key(pool.bays[i].center),default:[]].append(i)
        }
    }
    func near(_ p:V2,_ bays:[HireBay],radius:Float,collect:Bool)->[Int] {
        var best=[(i:Int,d:Float)]()
        let cell=Self.key(p)
        for z in -1...1 {for x in -1...1 {
            guard let items=index[cell+4096*z+x] else{continue}
            for i in items where bays.indices.contains(i) {
                let bay=bays[i]
                let d=distance_squared(p,bay.center)
                guard d<radius*radius,bay.online,collect ? bay.available>0:bay.places.contains(.free)
                    else {continue}
                best.append((i,d))
            }
        }}
        return best.sorted{$0.d<$1.d}.prefix(3).map(\.i)
    }
}
extension HireBay {
    func ticket(_ person:Resident,_ other:HireBay,at hour:Int,_ law:ShareRule,
                originEducation:Float?)->BikeRide? {
        guard online,other.online,id != other.id,law != .suspended,
              let from=places.indices.reversed().first(where:{places[$0].bookable}),
              case .parked(let key)=places[from] else{return nil}
        let academic=Float(person.degree)/4
        let credit=0.8*academic+0.2*(originEducation ?? academic)
        let load=Float(other.active)/Float(other.capacity)
        let seed=person.number &* 15013 &+ hour &* 3253 &+ other.id &* 757 &+ key
        let stray=hashF(seed)<law.strayChance(education:credit,load:load)
        let start=(person.number+hour)%other.capacity
        let marked=(0..<other.capacity).lazy.map{($0+start)%other.capacity}.first{other.places[$0] == .free}
        let loose=other.places.suffix(2).firstIndex(of:.free)
        guard let drop=(stray ? loose ?? marked:marked) else{return nil}
        return BikeRide(bicycle:key,actor:person.number,from:id,to:other.id,pickup:from,drop:drop)
    }
}
extension StreetGraph {
    private func access(_ from:Int,_ to:Int,fromSide:Int,toSide:Int,start:V3?,end:V3?,
                        town:Town,blocked:Set<Int>,speed:Float)->Journey? {
        guard nodes.indices.contains(from),nodes.indices.contains(to) else{return nil}
        let same=from==to && fromSide==toSide
        var trip:Journey
        if same {
            let node=nodes[from]
            guard let style=styles[node.road] else{return nil}
            let offset=Float(fromSide)*(style.half-style.sidewalk(fromSide)*0.46)
            let curb=node.xyz+xyz(node.normal*offset,0.26)
            trip=Journey(points:[curb],roads:[node.road],seconds:0,segments:[node.road],guide:Itinerary(user:.pedestrian))
        } else {
            guard let via=footpath(from,to,rules:town.rules,startSide:fromSide,endSide:toSide,closures:blocked) else{return nil}
            trip=via
        }
        func path(_ a:V3,_ b:V3,_ road:Int)->Journey {
            let len=distance(a,b)
            return Journey(points:[a,b],roads:[road],seconds:len/speed,segments:[road,road],guide:Itinerary(user:.pedestrian,distance:len))
        }
        if let start,let p=trip.points.first {
            var entry=path(start,p,nodes[from].road)
            entry.join(trip);trip=entry
        }
        if let end,let p=trip.points.last {trip.join(path(p,end,nodes[to].road))}
        guard trip.points.count>=2,let distance=trip.guide?.distance,distance<=344 else{return nil}
        return trip
    }
    func hireJourney(_ ticket:BikeRide,origin:Lot,destination:Lot,from a:Int,to b:Int,
                     pickup:HireBay,drop:HireBay,town:Town,closed:Set<Int>,speed:Float)->(Journey,Bool)? {
        guard let begin=pickup.strip,let finish=drop.strip,begin.node != finish.node,
              nodes.indices.contains(begin.node),nodes.indices.contains(finish.node) else{return nil}
        let first=begin.stalls[ticket.pickup].point+[0,0.069,0]
        let last=finish.stalls[ticket.drop].point+[0,0.069,0]
        let collect=access(a,begin.node,fromSide:frontageSide(origin,a),toSide:pickup.side,
                           start:nil,end:first,town:town,blocked:closed,speed:speed)
        guard var itinerary=collect,
              let walk=access(finish.node,b,fromSide:drop.side,toSide:frontageSide(destination,b),
                              start:last,end:nil,town:town,blocked:closed,speed:speed) else{return nil}
        let profile=TravelProfile(user:.cyclist,driverID:ticket.actor)
        let drive=curbTrip(begin.node,finish.node,from:first.plane,to:last.plane,profile:profile,
                           town:town,usage:[:],closed:closed)
        let track=drive != nil
        let path=drive ?? footpath(begin.node,finish.node,rules:town.rules,startSide:pickup.side,
                                  endSide:drop.side,cycle:true,closures:closed)
        guard var ride=path,let end=ride.points.last,let length=ride.guide?.distance,
              length>41,length<max(125,distance(first,last)*2.4) else{return nil}
        ride.prepend(first,road:pickup.road)
        let d=distance(end,last)
        ride.join(Journey(points:[end,last],roads:[drop.road],seconds:d/2.2,segments:[drop.road,drop.road],
                          guide:Itinerary(user:.cyclist,distance:d)))
        itinerary.stops.insert(itinerary.points.count-1)
        itinerary.join(ride)
        itinerary.stops.insert(itinerary.points.count-1)
        itinerary.join(walk)
        itinerary.guide?.user = .cyclist
        guard itinerary.stops.count==2,itinerary.points.count<=8192 else{return nil}
        return (itinerary,track)
    }
}
extension Traffic {
    mutating func hireRide(_ resident:Resident,start:Lot,end:Lot,from a:Int,to b:Int,
                           mode:Int,trip:Int,meters:Float,town:inout Town,graph:StreetGraph,closed:Set<Int>,
                           near:BikeCatchment)->Bool {
        guard (12...70).contains(resident.years),meters>=115,meters<2960,!near.index.isEmpty,
              town.cyclePolicy(start.district).sharing != .suspended,
              town.cyclePolicy(end.district).sharing != .suspended else{return false}
        let willingness:Float=mode==3 ? 0.949:mode==1 ? 0.667:mode==2 ? 0.316:0.123
        let dry=1-0.48*town.environment.wet-0.81*town.environment.snow
        guard hashF(resident.number &* 2293 &+ town.day &* 343)<willingness*dry else{return false}
        let key=resident.number
        let school=trip==2 ? end.kind:trip==5 ? start.kind:nil
        let dress=resident.years<18 ? SchoolDress(school):.casual
        let party=StreetParty(lead:StreetPerson(resident,dress))
        let radius=min(220,meters*0.49)
        let sources=near.near(start.center,town.cycling?.bays ?? [],radius:radius,collect:true)
        if sources.isEmpty {return false}
        let targets=near.near(end.center,town.cycling?.bays ?? [],radius:radius,collect:false)
        for i in sources {
            guard let origin=town.cycling?.bays[i] else{continue}
            for j in targets where j != i {
                guard let dest=town.cycling?.bays[j] else{continue}
                let law=town.cyclePolicy(dest.zone).sharing
                guard let q=origin.ticket(resident,dest,at:town.hour,law,originEducation:start.settlement?.schooling?.attainment),
                      let (path,track)=graph.hireJourney(q,origin:start,destination:end,from:a,to:b,pickup:origin,
                                                         drop:dest,town:town,closed:closed,speed:party.pace) else{continue}
                guard add(path,origin:start.id,to:end.id,kind:4,rate:party.pace,passenger:key) else{return false}
                guard town.reserveBike(q) else{running.removeLast();return false}
                let k=running.count-1
                running[k].driver?.street=party
                running[k].driver?.hire=HireLeg(bike:q.bicycle,walking:party.pace,riding:track ? 3.68+party.lead.variation*1.25:2.762,track:track)
                return true
            }
        }
        return false
    }
}
