import Foundation
import simd

extension Lot {
    var cabCapacity:Int {
        guard kind == .taxiStand,inService,reliability>=0.25 else{return 0}
        let spaces:Int=edition?.choose(4,9,17) ?? 6
        let growth:Int=Swift.max(0,self.level-1)*2
        let available:Int=spaces+self.civic.fleet+growth
        let factor=clamp(0.31+Float(workers)/Float(max(jobs,1)),0.25,1)
        return max(1,Int(Float(available)*factor))
    }
}

/// Point-to-point hires are independent of scheduled shared taxis. Passenger
/// requests come from the same residents and destinations as other modes.
struct CabDispatch {
    struct Rank {
        let index,address:Int
        let allowed:[VehicleModel]
        var available:Int
        var owner:Int?
        var visiting=false
        var independent:Bool {owner != nil || visiting}
        func channel(_ car:VehicleModel,_ rules:HailRules)->HireKind {
            visiting ? .visitorApp:rules.channel(car,owner:owner)
        }
    }
    var stations=[Rank]()
    var attempts=0,limit=0
    var queues:QueueSurvey?
    var market:HailCatchment
    var maxRequests=18
    var open=false
    init(town t:Town,addresses:[Int:Int],traffic:Traffic,limit:Int,people:Population?=nil) {
        market=HailCatchment(t,traffic)
        guard t.cityPolicy.fare.accepting,limit>0 else{return}
        open=true
        market.locate(t.lots)
        var busy=[Int:Int]()
        for v in traffic.running {
            if let ride=v.driver?.cab,ride.proprietor==nil,ride.channel != .visitorApp {busy[ride.stand,default:0]+=1}
        }
        for (i,site) in t.lots.enumerated() where site.kind == .taxiStand && t.hour>=site.born+3 {
            let n=site.cabCapacity-busy[site.id,default:0]
            guard n>0,let at=addresses[site.id] else{continue}
            let eligible=t.models(.taxiDuty,at:site).filter{!t.law(site.district).denies(.taxi,power:$0.power)}
            if eligible.isEmpty {continue}
            stations.append(Rank(index:i,address:at,allowed:eligible,available:n))
        }
        if let people {signOwners(people,t,addresses:addresses,traffic:traffic,limit:limit)}
        signVisitors(t,addresses:addresses,traffic:traffic)
        var count=0
        for rank in stations {
            if rank.owner != nil {market.current.local+=1}
            else if !rank.visiting {market.current.publicFleet+=rank.available}
            let key=HailPulse.zone(t.lots[rank.index].center)
            market.supply[key,default:0]+=rank.available
            count+=rank.available
        }
        self.limit=min(limit,count)
        maxRequests=clamp(limit*4,18,64)
    }
    func requests(_ p:Resident,at hour:Int,distance metres:Float,owns:Bool,mode:Int,seed:Bool,tariff:TaxiTariff)->Bool {
        guard open,attempts<maxRequests,metres>=113,metres<12500,p.years>=16,p.savings>=tariff.fare(Int(metres))*65/100 else{return false}
        if mode==2 && !seed {return false}
        let key=p.number &* 65537 &+ hour &* 235
        var chance:Float=owns ? 0.038:0.24
        if p.fitness<47 || p.years>=71 {chance+=0.14}
        if hour%24<6 || hour%24>21 {chance+=0.19}
        if metres<245 {chance*=0.55}
        let fareRatio=Float(tariff.fare(Int(metres)))/Float(max(1,TaxiTariff().fare(Int(metres))))
        chance*=clamp(1.58-fareRatio*0.58,0.1,1.6)
        if market.current.visitors>0 {chance*=1+min(0.32,Float(market.current.visitors)*0.023)}
        if market.current.rush != nil {chance*=1.09}
        return hashF(key)<min(0.92,chance)
    }
    mutating func send(_ p:Resident,from start:Lot,to destination:Lot,pickup:Int,drop:Int,
                       t:Town,graph g:StreetGraph,traffic:inout Traffic,closed:Set<Int>,land:Land?=nil)->Bool {
        guard open,pickup != drop,attempts<maxRequests else{return false}
        attempts+=1
        market.ask(start.center)
        guard limit>0 else{return false}
        let policy=t.cityPolicy.fare
        let premium=market.current.rush?.bonus(at:start.center,clock:t.hour) ?? 0
        let isolated=market.outlying(start.center)
        let offer=hashF(p.number &* 377 &+ t.hour)<(isolated || premium>0 ? 0.54:0.19) && p.savings>3*Int64(policy.flagFall)
        var candidates=[(Float,Int)]()
        for (index,rank) in stations.enumerated() where rank.available>0 {
            let site=t.lots[rank.index]
            guard rank.owner != p.number,rank.visiting || site.civic.assign(start.district) else{continue}
            let d=distance_squared(site.center,start.center)
            let radius:Float=rank.independent && (premium>=5 || isolated || market.waiting(start.center)>0) ? 6200:2000
            if d>max(radius*radius,min(4500*4500,distance_squared(start.center,destination.center)*4)) {continue}
            if candidates.count==5 && candidates[4].0<=d {continue}
            let at=candidates.firstIndex{$0.0>d} ?? candidates.endIndex
            candidates.insert((d,index),at:at)
            if candidates.count>5 {candidates.removeLast()}
        }
        guard !candidates.isEmpty else{return false}
        if queues==nil {queues=QueueSurvey(traffic.running)}
        let rules=g.policies(t)
        let seed=p.number &* 113 &+ t.hour &* 2903
        // A close pin may be on the far side of a barrier. Keep only the
        // best *drivable* curb approach among the local candidates. The
        // passenger pays for their own leg, never the dispatch loop.
        var best:(score:Float,index:Int,route:Journey,car:VehicleModel,quote:Int,span:Int,total:Int,pricing:HailQuote)?
        for (lowerBound,i) in candidates {
            if let best,sqrt(lowerBound)>best.score+50 {break}
            let rank=stations[i],base=t.lots[rank.index]
            // A second resident may just have left on another trip in this
            // same schedule pass, after the supply list was assembled.
            if let owner=rank.owner,traffic.running.contains(where:{
                $0.driver?.passengerID==owner || $0.driver?.operatorID==owner ||
                $0.driver?.street?.companion?.id==owner || $0.driver?.street?.partner?.id==owner
            }) {continue}
            let choices=rank.allowed.filter {stock in
                (rank.owner==nil || (!t.law(start.district).denies(.household,power:stock.power) && !t.law(destination.district).denies(.household,power:stock.power))) &&
                !t.law(start.district).denies(.taxi,power:stock.power) &&
                !t.law(destination.district).denies(.taxi,power:stock.power)
            }
            guard let selected=t.pool.select(.taxiDuty,seed:seed,eligible:choices) else{continue}
            var eligible=[selected]
            if selected.fuel,rules.affected,let electric=t.pool.select(.taxiDuty,seed:seed,eligible:choices,allowFuel:false) {
                eligible.append(electric)
            }
            for car in eligible {
                let source=rank.channel(car,policy.network)
                var profile=TravelProfile(user:source.user,stock:car,driverID:p.number,clock:traffic.simulationTime)
                profile.avoidLanes=t.blockedLanes;profile.variation=0.048
                profile.occupation=queues?.lanes ?? [:];profile.turnDelays=queues?.delays ?? [:]
                guard rules.restrict(&profile,mode:.taxi,power:car.power) else{continue}
                let legs=CurbRoute(g:g,t:t,closed:closed,profile:profile)
                let meet=rank.address != pickup
                let returnTrip=rank.address != drop
                let first=meet ? legs.drive(rank.address,pickup,leaving:base,entering:start):nil
                guard (!meet || first != nil),let ride=legs.drive(pickup,drop,leaving:start,entering:destination,after:first,returning:!returnTrip),
                      let span=ride.guide?.distance,(35...80000).contains(span) else{continue}
                let metres=Int(span.rounded())
                let approach=first?.guide?.distance ?? 0
                let pricing=market.quote(source,rules:policy.network,pickup:start.center,driverDistance:approach,priority:offer)
                let quote=pricing.price(policy,metres:metres)
                let tolerance=116+Int(hashF(seed &+ 61)*93)+(premium>0 || isolated ? 36:0)
                guard p.savings>=quote,pricing.factor<=max(tolerance,pricing.normal) else{continue}
                var route=first ?? ride
                if meet {route.call(ride,at:start,model:car,along:g,land:land)}
                if returnTrip {
                    guard let back=legs.drive(drop,rank.address,leaving:destination,entering:base,after:ride,returning:true) else{continue}
                    route.call(back,at:destination,model:car,along:g,land:land)
                }
                route.based(at:base,along:g,land:land)
                guard route.points.count<=8192,route.stops.count==(meet ? 1:0)+(returnTrip ? 1:0),
                      let total=route.guide?.distance,total<=250000 else{continue}
                let loop=Int(total.rounded())
                let net=quote-quote*pricing.consumption/100-45-(loop*(car.fuel ? 52:26)+500)/1000
                if rank.independent && net<=0 {continue}
                // Approach time, actual distance tariff and a driver's willingness
                // to run empty for a high-demand pickup all affect assignment.
                let bid=rank.independent ? 1-Float(pricing.event+pricing.priority)*0.006:1
                let score=approach*bid+0.08*total+Float(quote)*0.34
                if score < (best?.score ?? .greatestFiniteMagnitude) {
                    best=(score,i,route,car,quote,metres,loop,pricing)
                }
                break
            }
        }
        guard let best else{return false}
        let i=best.index,rank=stations[i],base=t.lots[rank.index]
        let route=best.route,car=best.car,metres=best.span,quote=best.quote
        let meet=rank.address != pickup
        let channel=rank.channel(car,policy.network)
        let paint:FleetPaint=rank.independent ? .privateUse:.cityTaxi
        let livery=rank.independent ? car.rgb(rank.owner ?? seed,paint:.privateUse):paint.color
        let number=traffic.vehicleCursor
        let job=CabBooking(job:number,stand:base.id,from:start.id,to:destination.id,rider:p.number,model:car,
                           metres:metres,quote:quote,hour:t.hour,loop:max(metres,best.total),
                           source:channel,proprietor:rank.owner,levy:rank.owner==nil ? nil:policy.network.levy,pricing:best.pricing)
        guard job.valid,traffic.add(route,origin:start.id,to:destination.id,kind:0,rate:15.3,color:livery,
                                    passenger:p.number,model:car,look:paint) else{return false}
        let j=traffic.running.count-1
        traffic.running[j].driver?.cab=job
        traffic.running[j].driver?.operatorID=rank.owner
        traffic.running[j].driver?.stopIndex=meet ? 0:1
        traffic.running[j].driver?.riders=meet ? 0:1
        if traffic.cabMeter==nil {traffic.cabMeter=CabMeter()}
        traffic.cabMeter?.hired+=1
        market.hired(best.pricing,from:start.center,rank:base.center)
        stations[i].available-=1;limit-=1
        return true
    }
}
