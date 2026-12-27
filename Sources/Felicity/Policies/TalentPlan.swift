import Foundation

enum TalentPlan:Int,Sendable,Codable,CaseIterable {
    case standardGrowth,skillsPilot,innovationGrant,talentWelcome
    var label:String {["standardGrowth","skillsPilot","innovationGrant","talentWelcome"][rawValue]}
    var extraPercent:Int {[0,4,9,15][rawValue]}
    var grant:Int64 {[0,58000,105000,172000][rawValue]}
    var rentSupport:Int64 {[0,2600,4600,8200][rawValue]}
    var uplift:Float {[0,0.078,0.148,0.226][rawValue]}
    var pace:Int {[1,2,3,5][rawValue]}
}
/// Utility outages affect day-to-day wellbeing immediately. Leases turn
/// over more slowly. Keep a low-pass estimate of sustained local demand
/// and stagger reviews so neighbouring homes do not all move on one tick.
struct LeaseOutlook:Sendable,Equatable,Codable {
    var stable:Float
    var hardship:UInt8=0
    var valid:Bool {(0...1).contains(stable)}
    mutating func observe(_ rating:Float,service:Float) {
        stable += (rating-stable)*0.034
        hardship=service<0.36 ? min(hardship,239)+1:0
    }
}
struct CoTenancy:Sendable,Equatable,Codable {
    var slots:Int
    var sponsored:Int
    var incentive:Int64
    var valid:Bool {(0...100_000).contains(slots) && (0...100_000).contains(sponsored) && (0...500_000).contains(incentive)}
}
struct TalentReport:Sendable,Equatable,Codable {
    var slots=0,sharing=0,recruited=0,unfunded=0
    var grants:Int64=0,support:Int64=0
    var total:Int64=0
    var expense:Int64 {grants+support}
    var valid:Bool {
        [slots,sharing,recruited,unfunded].allSatisfy{(0...100_000_000).contains($0)} &&
        [grants,support,total].allSatisfy{(0...1_000_000_000_000_000_000).contains($0)}
    }
}
extension Lot {
    var sharing:Int {max(0,residents-standardHomes)}
    var housing:Int {standardHomes+(tenancy?.slots ?? 0)}
    func extraPlaces(_ policy:TalentPlan)->Int {
        guard policy != .standardGrowth,inService,reliability>=0.72,standardHomes>=6,
              kind != .cottage,customization?.housing==nil else{return 0}
        let growth=standardHomes*policy.extraPercent/100
        return max(1,growth)
    }
}
extension Town {
    /// Additional leases are allowed only while services can support them.
    /// Existing households keep a place as the programme winds down.
    mutating func housingDecision(_ i:Int,policy:TalentPlan,room:inout Int,cash:inout Int64,
                                  result:inout TalentReport,canCommute:Bool){
        let l=lots[i],supply=l.standardHomes
        let taxDrag=max(0,Float(districts[l.district].tax-9)*0.007)
        let comfort=clamp(0.38+l.quality*0.723-taxDrag,0.03,0.987)
        let protected=l.customization?.protectedLease==true && l.active
        let service:Float=l.inService ? l.reliability:0
        let now=min(service,comfort)
        var market=l.marketOutlook ?? LeaseOutlook(stable:max(now,min(1,Float(l.residents)/Float(max(1,supply)))))
        market.observe(now,service:service)
        lots[i].marketOutlook=market
        let offer=min(now,market.stable+0.035)
        // Allow a first wave of settlers before local jobs open. Isolation
        // limits new market leases without displacing current households.
        let ceiling=canCommute ? supply:max(l.residents,max(1,supply/4))
        let base=protected ? supply:min(ceiling,Int((Float(supply)*offer).rounded()))
        let extra=l.extraPlaces(policy)
        let sponsoring=policy != .standardGrowth && l.inService && service>0.53
        let fundedHomes=Int((Float(supply+extra)*min(1,offer+policy.uplift)).rounded())
        let target=sponsoring ? max(base,fundedHomes):base
        let pace=max(1,supply/16),exit=max(1,supply/38)
        // Renew existing leases up to the supported ceiling before asking
        // for any new grants. A full shared apartment must not evict a
        // household on every other hour and subsidise its replacement.
        let demand=target-l.residents
        var change=max(0,min(base-l.residents,pace,room))
        if demand<0 {
            // Loss of a building, a persistent service failure or the end
            // of a sharing scheme is different from a one-hour brownout.
            let urgent = !l.inService || market.hardship>=8
            let excess = l.residents>supply+extra && (service>=0.72 || policy == .standardGrowth)
            if urgent || excess {
                change=max(-exit,demand)
            }else if (hour+l.id)%24==0 {
                let support=min(1,market.stable+0.027+(sponsoring ? policy.uplift:0))
                let renewal=max(target,Int(ceil(Float(supply+extra)*support)))
                change=clamp(renewal-l.residents,-exit,0)
            }
        }
        if supply>70 && l.residents>0 && target>0 && abs(demand)<=1 && !sponsoring && l.residents<=supply {change=0}
        var hired=0
        if sponsoring && demand>change {
            let regular=max(0,change)
            let wanted=max(0,min(target-l.residents,pace*policy.pace,room)-regular)
            let possible=Int(min(Int64(wanted),cash/max(1,policy.grant)))
            result.unfunded+=wanted-possible
            if possible>0 {
                hired=possible;change=regular+hired
                let transfer=Int64(hired)*policy.grant
                result.recruited+=hired;result.grants+=transfer;cash-=transfer
            }
        }
        room-=change
        let residents=max(0,l.residents+change)
        let shared=max(0,residents-supply)
        let active=max(extra,shared)
        if active>0 || hired>0 {
            lots[i].tenancy=CoTenancy(slots:active,sponsored:hired,incentive:policy.grant)
        }else if l.tenancy != nil {lots[i].tenancy=nil}
        lots[i].residents=residents
        let contribution=min(cash,Int64(shared)*policy.rentSupport/24)
        cash-=contribution
        result.sharing+=shared;result.slots+=active;result.support+=contribution
    }
}
