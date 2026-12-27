import Foundation
import simd

/// Inputs are frozen for a particular booking. Pricing changes never alter a fare in flight.
/// All adjustments are percentage points relative to the published distance tariff.
struct HailQuote:Codable,Equatable,Sendable {
    var normal=100,peak=0,remote=0,event=0,shortage=0,competition=0,priority=0
    var factor=100,consumption=0
    var valid:Bool {
        (70...180).contains(normal) && (0...15).contains(consumption) &&
        [peak,remote,event,shortage,priority,competition].allSatisfy{(0...100).contains($0)} && (65...250).contains(factor)
    }
    func price(_ tariff:TaxiTariff,metres:Int)->Int {
        tariff.fare(metres)*factor/100
    }
}
struct VenueRush:Codable,Equatable,Sendable {
    let site:Int,center:V2,hour:Int,scale:Int
    init?(_ town:Town) {
        guard let show=town.market.performance,let start=town.market.festival,
              let site=town.lots.first(where:{$0.id==show.venue && $0.active}) else{return nil}
        let end=start+show.kind.duration
        guard (end-2...end+1).contains(town.hour),show.attendance>0 else{return nil}
        self.site=site.id;center=site.center;hour=end;scale=show.attendance
    }
    var valid:Bool {(1...1_000_000_000).contains(site) && (0...50_000_200).contains(hour) &&
        (1...2650).contains(scale) && abs(center.x)<=WorldScale.half && abs(center.y)<=WorldScale.half}
    func bonus(at p:V2,clock:Int)->Int {
        let until=hour-clock
        let attraction:Float=until==0 ? 1:until==1 ? 0.75:until==2 ? 0.3:until == -1 ? 0.44:0
        return Int(min(38,11+Float(scale)*0.095)*attraction*max(0,1-distance(p,center)/860))
    }
}
struct HailCell:Codable,Equatable,Sendable {
    var requests=0,accepted=0
    var valid:Bool {(0...1024).contains(requests) && (0...requests).contains(accepted)}
}
struct HailPulse:Codable,Equatable,Sendable {
    let hour:Int
    var local=0,visitors=0,publicFleet=0
    var cells=[Int:HailCell]()
    var served=0,remoteCalls=0,remoteServed=0,events=0,sum=0
    var rush:VenueRush?
    var requests:Int {cells.values.reduce(0){$0+$1.requests}}
    var average:Int {served>0 ? sum/served:100}
    var valid:Bool {
        guard (0...50_000_000).contains(hour),cells.count<=1024,cells.values.allSatisfy(\.valid),
              [local,visitors,publicFleet].allSatisfy({(0...100_000_000).contains($0)}),rush?.valid != false,
              (0...requests).contains(served),(0...requests).contains(remoteCalls),(0...remoteCalls).contains(remoteServed),
              remoteServed<=served,(0...served).contains(events),(0...served*250).contains(sum) else{return false}
        return cells.values.reduce(0){$0+$1.accepted}==served
    }
    static func zone(_ p:V2)->Int {
        Int(floor(p.x/600))+Int(floor(p.y/600))*1024
    }
}
struct HailCatchment {
    var current:HailPulse
    let previous:HailPulse?
    var supply=[Int:Int]()
    var focus=V2.zero
    var spread:Float=0
    var peak:Bool {(7...9).contains(current.hour%24) || (16...19).contains(current.hour%24)}
    init(_ t:Town,_ traffic:Traffic) {
        let last=traffic.cabs.pulse
        previous=last.flatMap{(0...2).contains(t.hour-$0.hour) ? $0:nil}
        var next=HailPulse(hour:t.hour)
        next.rush=VenueRush(t) ?? previous?.rush.flatMap{t.hour<=$0.hour+1 ? $0:nil}
        current=next
    }
    mutating func locate(_ lots:[Lot]) {
        var activity:Float=0
        for lot in lots where lot.inService {
            let weight=Float(min(320,lot.residents+lot.workers+1))
            focus+=lot.center*weight;activity+=weight
        }
        if activity>0 {focus/=activity}
        for lot in lots where lot.inService {
            let weight=Float(min(320,lot.residents+lot.workers+1))
            spread+=distance(focus,lot.center)*weight
        }
        spread=max(840,spread*1.42/max(1,activity))
    }
    func outlying(_ p:V2)->Bool {distance(p,focus)>spread}
    func waiting(_ p:V2)->Int {
        let key=HailPulse.zone(p)
        let before=previous?.cells[key] ?? HailCell()
        let here=current.cells[key] ?? HailCell()
        return max(0,before.requests-before.accepted)+max(0,here.requests-here.accepted-1)
    }
    func localSupply(_ p:V2)->Int {
        let k=HailPulse.zone(p)
        var count=supply[k,default:0]*2
        for offset in [1,-1,1024,-1024,1025,1023,-1023,-1025] {count+=supply[k+offset,default:0]}
        return (count+1)/2
    }
    func quote(_ channel:HireKind,rules:HailRules,pickup:V2,driverDistance:Float,priority:Bool)->HailQuote {
        var q=HailQuote()
        if channel == .meterRide {return q}
        q.consumption=rules.salesRate
        // A municipal meter remains regulated even if the booking came from the app.
        if channel == .taxiApp {return q}
        q.normal=channel == .autonomousApp ? 94:rules.fareFactor
        q.factor=q.normal
        guard rules.dynamic else{return q}
        let cars=localSupply(pickup),unmet=waiting(pickup)
        q.peak=peak ? 14:0
        q.event=current.rush?.bonus(at:pickup,clock:current.hour) ?? 0
        q.remote=(outlying(pickup) ? 12:0)+min(22,Int(max(0,driverDistance-600)/130))
        q.shortage=min(52,unmet*14/max(1,cars)+max(0,2-cars)*7)
        q.competition=min(28,max(0,cars-3)*3+min(11,current.visitors/2))
        q.priority=priority && (q.remote>0 || q.shortage>0 || q.event>0) ? 9:0
        let adjustment=q.peak+q.remote+q.event+q.shortage+q.priority-q.competition
        q.factor=clamp(q.normal+adjustment,65,rules.priceLimit)
        return q
    }
    mutating func ask(_ p:V2) {
        current.cells[HailPulse.zone(p),default:HailCell()].requests+=1
        if outlying(p){current.remoteCalls+=1}
    }
    mutating func hired(_ quote:HailQuote,from p:V2,rank:V2) {
        current.cells[HailPulse.zone(p),default:HailCell()].accepted+=1
        current.served+=1;current.sum+=quote.factor
        if outlying(p){current.remoteServed+=1}
        if quote.event>0 {current.events+=1}
        supply[HailPulse.zone(rank),default:0]-=1
    }
}
extension CabDispatch {
    /// Only free vehicles already in town take part. A regional operator must have an
    /// open inbound highway and a legal car. It cannot consume a local worker record.
    mutating func signVisitors(_ t:Town,addresses:[Int:Int],traffic:Traffic) {
        let rules=t.cityPolicy.fare.network
        guard rules.enabled,rules.allowOutside,
              let gates=t.gateways?.filter({$0.mode == .highwayGate && $0.inbound && $0.limit>0}),!gates.isEmpty else{return}
        let models=t.models(.taxiDuty).filter{$0.group == .motorCars && !t.cityPolicy.law.denies(.taxi,power:$0.power)}
        guard !models.isEmpty else{return}
        let busy=traffic.running.reduce(0){$0+($1.driver?.cab?.channel == .visitorApp ? 1:0)}
        let unmet=max(0,(market.previous?.requests ?? 0)-(market.previous?.served ?? 0))
        let interest=market.peak ? 3:1
        let extra=market.current.rush.map{1+$0.scale/160} ?? 0
        let permits=gates.reduce(0){$0+max(1,$1.limit/36)}
        var count=min(64,permits,interest+t.population/1800+unmet*2+extra)-busy
        guard count>0 else{return}
        var pins=[(Float,Int)]()
        for i in t.lots.indices {
            let l=t.lots[i]
            guard l.inService,addresses[l.id] != nil else{continue}
            let demand=market.waiting(l.center)
            let event=market.current.rush?.bonus(at:l.center,clock:t.hour) ?? 0
            let activity=Float(min(90,l.workers+l.residents))*0.05
            let score=Float(demand*8+event)*1.5+activity+hashF(l.id &* 883 &+ t.hour)*4+(market.outlying(l.center) ? 7:0)
            let k=pins.partitioningIndexForHail(score)
            if k<count {
                pins.insert((score,i),at:k)
                if pins.count>count {pins.removeLast()}
            }
        }
        for (_,i) in pins {
            let l=t.lots[i]
            let eligible=models.filter{!t.law(l.district).denies(.taxi,power:$0.power)}
            guard let address=addresses[l.id],!eligible.isEmpty else{continue}
            let slots=min(count,1+((market.current.rush?.bonus(at:l.center,clock:t.hour) ?? 0)>6 ? 2:0))
            stations.append(Rank(index:i,address:address,allowed:eligible,available:slots,visiting:true))
            market.current.visitors+=slots;count-=slots
            if count==0 {break}
        }
    }
}
private extension Array where Element==(Float,Int) {
    func partitioningIndexForHail(_ score:Float)->Int {
        var lo=0,hi=count
        while lo<hi {let k=(lo+hi)/2;if self[k].0>=score{lo=k+1}else{hi=k}}
        return lo
    }
}

