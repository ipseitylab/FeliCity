import Foundation
import simd
import FelicityContracts

enum SeafoodRole:String,Codable,Sendable,CaseIterable {
    case fishLanding,fishCannery,fishMarket,seafoodHall
    var output:Product {
        switch self {
        case .fishLanding,.fishMarket:.fish
        case .fishCannery,.seafoodHall:.snacks
        }
    }
    func supports(_ use:Use)->Bool {
        switch self {
        case .fishLanding:use == .port
        case .fishCannery:use == .works
        case .fishMarket,.seafoodHall:use == .organic || use == .retail || use == .department || use == .mixed
        }
    }
}
extension Lot {
    var recipe:[Product] {seafood == .fishCannery ? [.fish]:product.ingredient}
}
extension SeaCustody {
    var aboard:Bool {self == .outboundHull || self == .inboundHull}
}

extension Town {
    func validatePortLinks()throws {
        let h=waterfront
        guard h.valid,lots.allSatisfy({$0.seafood?.supports($0.kind) != false}) else {throw Violation("invalidHarbor")}
        if h.empty {
            guard !exchange.incoming.contains(where:{$0.sea != nil}) else{throw Violation("invalidHarbor")}
            return
        }
        let ports=Set(lots.lazy.filter{$0.kind == .port}.map(\.id))
        guard h.parts.allSatisfy({ports.contains($0.port)}),h.verifyLifts(exchange.incoming),
              lots.allSatisfy({l in (l.intermodal==true) == (l.kind == .port && h.has(.oceanTerminal,at:l.id))}) else{throw Violation("invalidHarbor")}
        var loaded=[Int:Int]()
        let vessels=Dictionary(uniqueKeysWithValues:h.services.map{($0.id,$0)})
        let gates=gateways ?? []
        for f in exchange.incoming {
            guard let n=f.sea else{continue}
            guard let s=vessels[n.line],s.hull.accepts(f.item),f.amount<=s.hull.load,
                  gates.contains(where:{$0.id==f.port && $0.mode == .seaLane && $0.terminal==h.owner(s.berth)}),
                  n.valid(source:f.source,destination:f.destination) else{throw Violation("invalidHarbor")}
            if n.stage.aboard {
                guard (n.stage == .outboundHull ? s.stage == .sailingOut || (s.atTerminal && s.deliveredHere):s.stage == .sailingIn || (s.stage == .alongside && !s.deliveredHere)) else{throw Violation("invalidHarbor")}
                loaded[s.id,default:0]+=f.amount
            }
        }
        let bridges=Set(h.bridges.map(\.id))
        guard h.services.allSatisfy({s in
            (s.hull == .seineBoat || (loaded[s.id] ?? 0)==s.payload)
            && s.course.passages.allSatisfy{bridges.contains($0.road)}
        }) else{throw Violation("invalidHarbor")}
    }

    /// At the hourly accounts boundary we book port dues once, consume feed
    /// and hold a physical stock in the same lots used by the freight solver.
    mutating func portOperations(land:Land,book:inout CivicJournal){
        guard var h=harbor else{return}
        harbor=nil
        var daily:Int64=0
        let ports=Dictionary(uniqueKeysWithValues:lots.indices.filter{lots[$0].kind == .port}.map{(lots[$0].id,$0)})
        let season=cos(Float(hour%(365*24))*2 * .pi/(365*24))
        for i in h.grounds.indices {
            let p=h.grounds[i].center
            let growth=Harbor.habitat(p,land:land,weather:environment)
            let k=Float(242)-season*34
            let biomass=h.grounds[i].biomass
            let add=(0.32+biomass*0.021)*max(0,1-biomass/k)*growth
            h.grounds[i].biomass=clamp(biomass+add-biomass*(1-growth)*0.0016,0,300)
        }
        for i in h.parts.indices {
            let part=h.parts[i]
            daily+=part.kind.maintenance
            guard let dock=ports[part.port],part.kind == .netFarm else{continue}
            let water=Harbor.habitat(part.center,land:land,weather:environment)
            let cap=Float(136)+24*water
            let labor=Harbor.output(lots[dock])
            let n=part.stock
            let gain=(0.48+0.069*n)*max(0,1-n/cap)*water*labor
            let remaining=max(0,n+gain-n*(1-water)*0.019)
            let capacity=h.coldSpace(part.port)-lots[dock].stock[.fish,default:0]
            let reap=hour%6==0 && labor>0 && water>0.3 ? max(0,min(capacity,Int(remaining-64),18)):0
            h.parts[i].stock=remaining-Float(reap)
            if reap>0 {
                exchange.mined+=reap;h.records.farmHarvest+=reap
                lots[dock].changeUnsettledStock(.fish,by:reap)
                h.unpostedFees+=Int64(reap)*39
            }
        }
        for (id,index) in ports where lots[index].seafood == .fishLanding {
            let cold=h.has(.coldStore,at:id) && Harbor.output(lots[index])>0
            let stock=lots[index].stock[.fish] ?? 0
            let over=max(0,stock-(cold ? h.coldSpace(id):28))
            if over>0 && hour%6==0 {
                let waste=min(over,max(1,over/6))
                lots[index].changeUnsettledStock(.fish,by: -waste)
                exchange.loss+=waste;h.records.spoilage+=waste
            }
        }
        for s in h.services {daily+=Int64(s.hull.length*54.5)}
        for b in h.bridges {daily+=Int64(b.radius*98)}
        // Carry fractions of a cent through the daily/hourly conversion.
        let cents=daily+h.maintenanceRemainder
        h.maintenanceRemainder=cents%24
        let costs=cents/24+h.unpostedCosts
        h.records.lastFees=h.unpostedFees;h.records.lastUpkeep=costs
        h.records.fees+=h.unpostedFees;h.records.upkeep+=costs
        book.collections+=h.unpostedFees*24;book.extra+=costs*24
        h.unpostedFees=0;h.unpostedCosts=0
        harbor=h.empty && h.records==HarborBooks() && h.grounds.isEmpty ? nil:h
    }
}

extension Harbor {
    static func habitat(_ p:V2,land:Land,weather:Environment)->Float {
        let f=land.fluid(p)
        if f.x<1.05{return 0}
        let pollutant=f.w/max(0.001,f.x)
        let quality=max(0,1-pollutant*3.45)
        let climate=clamp(1-abs(weather.temperature-16)*0.017,0.39,1)
        return min(1,quality*climate*min(1,f.x/2.8))
    }
    static func output(_ l:Lot)->Float {
        guard l.inService,l.reliability>0.15,l.workers>0 else{return 0}
        return min(1,l.reliability*min(1,Float(l.workers)/Float(max(4,l.jobs/3))))
    }
    func coldSpace(_ id:Int)->Int {
        88+220*parts.filter{$0.port==id && $0.kind == .coldStore}.count
    }
    mutating func net(_ vessel:inout Sailing,town:Town,land:Land){
        let p=vessel.course.points.last!
        let cell=grounds.indices.min{distance_squared(grounds[$0].center,p)<distance_squared(grounds[$1].center,p)}
        var index=cell ?? 0
        if cell==nil || distance(grounds[index].center,p)>310 {
            guard grounds.count<Self.maxWharves else{vessel.hold = .fishRest;return}
            index=grounds.count;grounds.append(FishGround(center:p))
        }
        let fish=grounds[index].biomass
        let available=Self.habitat(p,land:land,weather:town.environment)
        let catchable=max(0,min(Int(fish-34),Int(available*fish*0.22),vessel.hull.load))
        guard catchable>0 else{vessel.hold = .fishRest;return}
        vessel.payload=catchable;grounds[index].biomass-=Float(catchable)
    }

    /// Each sailing owns its units until the receiving berth acknowledges them.
    /// All departures and arrivals run on the fixed traffic clock, not a UI timer.
    mutating func turnaround(_ i:Int,town:inout Town,land:Land){
        var s=services[i]
        defer {services[i]=s}
        if s.stage == .seaWork {
            if !s.deliveredHere {
                if s.hull.freight {
                    let out=town.exchange.seaManifest(s.id,from:.outboundHull,to:.sailed,capacity:s.hull.load)
                    records.exported+=out;s.discharged+=out
                    unpostedFees+=Int64(out)*34
                }
                s.payload=0;s.deliveredHere=true
            }
            guard s.elapsed >= (s.hull == .seineBoat ? 9:14) else{return}
            if s.hull == .seineBoat {
                net(&s,town:town,land:land)
            }else{
                s.payload=town.exchange.seaManifest(s.id,from:.foreignQuay,to:.inboundHull,capacity:s.hull.load)
            }
            s.loaded+=s.payload;s.leave()
            return
        }
        guard s.stage == .alongside,let id=owner(s.berth),
              let k=town.lots.firstIndex(where:{$0.id==id && $0.kind == .port}) else{s.hold = .portIdle;return}
        let efficiency=Self.output(town.lots[k])
        guard efficiency>0 else{s.handling=0;s.hold = .portIdle;return}
        if s.atTerminal,!transferContainers(&s,at:town.lots[k],efficiency:efficiency,commerce:&town.exchange){return}
        if !s.deliveredHere {
            if s.hull == .seineBoat {
                let room=max(0,coldSpace(id)-(town.lots[k].stock[.fish] ?? 0))
                let n=min(room,s.payload)
                if n>0 {
                    town.lots[k].changeUnsettledStock(.fish,by:n)
                    records.landings+=n;town.exchange.mined+=n;s.discharged+=n
                    unpostedFees+=Int64(n)*55;s.payload-=n
                }
                if s.payload>0 {s.hold = .berthFull;return}
            }else{
                let n=town.exchange.seaManifest(s.id,from:.inboundHull,to:.landed,capacity:s.hull.load)
                records.imported+=n;s.discharged+=n;s.payload=0
                unpostedFees+=Int64(n)*45
            }
            s.deliveredHere=true
        }
        let delay=s.departureDelay(efficiency)
        if !s.enabled && !s.hull.freight {s.hold = .portIdle;return}
        guard s.elapsed>=delay else{s.hold=nil;return}
        if let reason=s.course.blocked {s.hold=reason;return}
        if s.hull.freight {
            let ready=town.exchange.readyCargo(s)
            let peak=max(ready.outbound,ready.inbound)
            guard peak>0 else{s.hold = .portIdle;return}
            // Stopping a service bypasses consolidation, never safety checks.
            if s.enabled && peak*100<s.hull.load*s.targetPercent && s.elapsed<delay+Sailing.consolidationWindow {
                s.hold = .gatheringCargo;return
            }
        }
        let e=town.environment,light=has(.harborLight,at:id)
        let sheltered=has(.armourMole,at:id)
        let threshold:Float=(s.hull.freight ? 21:15)+(sheltered ? 5:0)
        if e.velocity>threshold || e.state == .blizzard || e.state == .thunderstorm && !sheltered || e.state == .mist && !light {
            s.hold = .shipWeather;return
        }
        if s.condition<0.26 {
            let dry=has(.repairDock,at:id)
            if s.elapsed<delay+(dry ? 18:110) {s.hold = .shipRepair;return}
            unpostedCosts+=Int64(s.hull.length)*(dry ? 195:755);records.repairs+=1;s.condition=1
        }
        if s.hull == .seineBoat {
            if (town.lots[k].stock[.fish] ?? 0)>coldSpace(id)-s.hull.load {s.hold = .berthFull;return}
            let p=s.course.points.last!
            if !canFish(p,land:land,weather:e) {
                s.hold = .fishRest;return
            }
        }
        if services.contains(where:{$0.id != s.id && $0.atSea && s.overlaps($0)}) {s.hold = .portCongested;return}
        if s.hull.freight && !s.atTerminal {
            s.payload=town.exchange.seaManifest(s.id,from:.quayside,to:.outboundHull,capacity:s.hull.load)
            s.loaded+=s.payload
        }
        s.leave()
    }
}
