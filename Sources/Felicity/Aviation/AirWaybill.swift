import Foundation
import simd
import FelicityContracts

enum AirCustody:String,Codable,Sendable {
    case toAirport,exportShed,outboundFlight,delivered
    case overseas,returnFlight,arrivals
    var aboard:Bool {self == .outboundFlight || self == .returnFlight}
    var waitsForAircraft:Bool {aboard || self == .exportShed || self == .overseas}
}
struct AirWaybill:Codable,Equatable,Sendable {
    let terminal,line:Int
    var stage:AirCustody
    var flight:Int?
    func valid(source:Int,destination:Int)->Bool {
        guard (1..<1_000_000_000).contains(terminal),(1...1_000_000).contains(line),
              stage.aboard==(flight != nil),(1...100_000_000_000).contains(flight ?? 1) else{return false}
        switch stage {
        case .toAirport,.exportShed,.outboundFlight,.delivered:return source>0 && destination==0
        case .overseas,.returnFlight,.arrivals:return source==0 && destination>0
        }
    }
}
struct AirCapacity:Sendable {
    let terminal,line:Int
    var inbound,outbound:Int
}
extension Product {
    var flyable:Bool {
        switch self {
        case .silicaWafer,.logicDie,.dramChip,.nandChip,.computeModule,.opticalSensor,.flightElectronics,.novelDrug,.biologicDrug,.medicalDevice,.smartphone,.microchip,.electronics,.medicine,.textiles,.fish,.vegetables,.food,.snacks,.beverage,.paper,.plastic,.cotton,.furniture:return true
        default:return false
        }
    }
}
extension TradeConditions {
    /// Book air cargo against routes that can operate from this particular
    /// cargo shed. A passenger link never silently becomes a freight gate.
    mutating func airQuota(_ town:Town) {
        guard links.contains(where:{$0.mode == .airCorridor}) else{return}
        var open=[Int:[Int:SIMD2<Int>]]()
        for shipment in town.exchange.incoming {
            guard let w=shipment.air,w.stage != .arrivals && w.stage != .delivered else{continue}
            open[w.terminal,default:[:]][w.line,default:.zero][shipment.source==0 ? 0:1]+=shipment.amount
        }
        for gate in links where gate.mode == .airCorridor {
            air[gate.id]=[]
            guard let id=gate.terminal,
                  let hub=town.campuses?.first(where:{$0.flights?.cargoSites.contains(id)==true})?.flights else{continue}
            for line in hub.carriers where line.enabled && line.type.cargo && hub.assignedTerminal(line)==id && hub.issue(line)==nil {
                let owned=links.filter{$0.enabled && $0.mode == .airCorridor && $0.terminal==id && (line.corridor==nil || line.corridor==$0.id)}
                guard owned.contains(where:{$0.id==gate.id}) else{continue}
                let booked=open[id]?[line.id] ?? .zero
                let limit=line.type.capacity*min(3,line.fleet+1)
                let n=max(1,owned.count)
                let inbound=gate.inbound ? max(0,limit-booked.x)/n:0
                let outbound=gate.export ? max(0,limit-booked.y)/n:0
                air[gate.id,default:[]].append(AirCapacity(terminal:id,line:line.id,inbound:inbound,outbound:outbound))
            }
        }
    }
}
extension FreightQuota {
    mutating func bookAir(_ item:Product,count:inout Int,outward:Bool)->AirWaybill? {
        guard var options=air else{return nil}
        guard item.flyable,let i=options.indices.max(by:{a,b in
            outward ? options[a].outbound<options[b].outbound:options[a].inbound<options[b].inbound
        }) else{count=0;return nil}
        if outward {count=min(count,options[i].outbound);options[i].outbound-=count}
        else{count=min(count,options[i].inbound);options[i].inbound-=count}
        air=options
        return AirWaybill(terminal:options[i].terminal,line:options[i].line,stage:outward ? .toAirport:.overseas)
    }
}
/// One consignment stays in Commerce.incoming until the buyer or export
/// customs receives it. A rotation owns both legs and one stable flight
/// number. No extra copy of a company's goods is minted at the airport.
struct AirManifest:Codable,Equatable,Sendable {
    let terminal,number:Int
    var outgoing=0,incoming=0
    var tickets:[Int]?
    var accepted=false
    var delivered=false
    var total:Int {outgoing+incoming}
    func valid(_ type:Airliner)->Bool {
        type.cargo && (1..<1_000_000_000).contains(terminal) && (1...100_000_000_000).contains(number)
        && (0...type.capacity).contains(outgoing) && (0...type.capacity).contains(incoming)
        && total>0 && (!delivered || accepted) && (tickets?.count ?? 0)<=type.capacity*2
    }
}
extension Commerce {
    func airBookings(_ terminal:Int,for line:AirService,connections:[OutsideLink]?=nil)->AirManifest {
        var load=AirManifest(terminal:terminal,number:line.departed+1)
        for f in incoming where f.status != .returning {
            guard let ticket=f.air,ticket.terminal==terminal,ticket.line==line.id else{continue}
            if let connections {
                guard let link=connections.first(where:{$0.id==f.port && $0.terminal==terminal && $0.enabled}),
                      line.corridor==nil || line.corridor==link.id,
                      f.source==0 ? link.inbound:link.export else{continue}
            }
            guard let id=f.serial else{continue}
            if ticket.stage == .exportShed && load.outgoing+f.amount<=line.type.capacity {load.outgoing+=f.amount}
            else if ticket.stage == .overseas && load.incoming+f.amount<=line.type.capacity {load.incoming+=f.amount}
            else{continue}
            if load.tickets==nil {load.tickets=[]}
            load.tickets?.append(id)
        }
        return load
    }
    mutating func loadAir(_ manifest:AirManifest,line:Int)->Bool {
        var remaining=SIMD2(manifest.outgoing,manifest.incoming)
        var entries=[Int]()
        let allowed=manifest.tickets.map{Set($0)}
        for i in incoming.indices where incoming[i].status != .returning {
            guard let ticket=incoming[i].air,ticket.terminal==manifest.terminal,ticket.line==line else{continue}
            if ticket.stage != .exportShed && ticket.stage != .overseas {continue}
            if let allowed,!allowed.contains(incoming[i].serial ?? 0) {continue}
            let slot=ticket.stage == .overseas ? 1:0
            if incoming[i].amount<=remaining[slot] {
                remaining[slot]-=incoming[i].amount;entries.append(i)
            }
            if remaining == .zero {break}
        }
        guard remaining == .zero else{return false}
        for i in entries {
            let imported=incoming[i].source==0
            incoming[i].air?.flight=manifest.number
            incoming[i].air?.stage=imported ? .returnFlight:.outboundFlight
            incoming[i].state = .held
        }
        return true
    }
    @discardableResult
    mutating func signAir(_ manifest:AirManifest,line:Int,arriving:Bool)->Int {
        var units=0
        for i in incoming.indices {
            guard let ticket=incoming[i].air,ticket.terminal==manifest.terminal,
                  ticket.flight==manifest.number,ticket.line==line,
                  ticket.stage==(arriving ? .returnFlight:.outboundFlight) else{continue}
            incoming[i].air?.stage=arriving ? .arrivals:.delivered
            incoming[i].air?.flight=nil
            incoming[i].state=arriving ? .loading:.received
            incoming[i].progress=arriving ? 0:1
            units+=incoming[i].amount
        }
        return units
    }
}
extension Airfield {
    mutating func connectFreight(_ commerce:inout Commerce,at clock:Double)throws {
        for i in aircraft.indices {
            let flight=aircraft[i],line=flight.carrier
            guard var load=flight.load else{continue}
            if !load.accepted {
                guard commerce.loadAir(load,line:line) else{throw Violation("invalidAirManifest")}
                load.accepted=true;load.tickets=nil
            }
            let elapsed=Float(clock-flight.began)
            if !load.delivered && elapsed>=(flight.times.last ?? 0) {
                guard commerce.signAir(load,line:line,arriving:false)==load.outgoing else{throw Violation("invalidAirManifest")}
                load.delivered=true
                forwarded=(forwarded ?? 0)+load.outgoing
            }
            if elapsed>=flight.length {
                guard commerce.signAir(load,line:line,arriving:true)==load.incoming else{throw Violation("invalidAirManifest")}
                received=(received ?? 0)+load.incoming
                aircraft[i].load=nil
            }else if flight.load != load {aircraft[i].load=load}
        }
    }
}
/// The save file paginates campuses and shipments separately. Check their
/// join only after decoding both. An in-flight consignment must be owned by
/// exactly one rotation, even when airlines at two hubs use the same IDs.
extension Town {
    func validateWaybills()throws {
        struct Trip:Hashable {
            let terminal,line,number:Int
        }
        var actual=[Trip:SIMD2<Int>](),expected=[Trip:SIMD2<Int>]()
        var former=Set<Int>()
        for c in estates {
            guard let field=c.flights else{continue}
            for p in field.migration?.queue ?? [] {
                guard p.hour<=hour,former.insert(p.actor).inserted else{throw Violation("invalidAirManifest")}
            }
            for plane in field.aircraft {
                for actor in plane.cabin?.leaving ?? [] {
                    guard former.insert(actor).inserted else{throw Violation("invalidAirManifest")}
                }
                guard let f=plane.load else{continue}
                let key=Trip(terminal:f.terminal,line:plane.carrier,number:f.number)
                guard f.accepted,expected[key]==nil,
                      field.carriers.contains(where:{$0.id==plane.carrier && $0.departed>=f.number}) else{throw Violation("invalidAirManifest")}
                let amount=SIMD2(f.delivered ? 0:f.outgoing,f.incoming)
                if amount != .zero {expected[key]=amount}
            }
        }
        for s in exchange.incoming {
            guard let w=s.air else{continue}
            guard s.valid,(gateways ?? []).contains(where:{$0.id==s.port && $0.mode == .airCorridor && $0.terminal==w.terminal}) else{throw Violation("invalidAirManifest")}
            if let no=w.flight {
                guard s.vehicle==nil,s.status == .held else{throw Violation("invalidAirManifest")}
                let key=Trip(terminal:w.terminal,line:w.line,number:no)
                actual[key,default:.zero][s.source==0 ? 1:0]+=s.amount
            }
        }
        guard actual==expected else{throw Violation("invalidAirManifest")}
    }
}
