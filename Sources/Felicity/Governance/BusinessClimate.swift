import Foundation
import simd

/// Civil filings are measured in thousandths of a case so a small town
/// does not generate a lawsuit every hour just to support integer counters.
/// One city queue is shared by every courthouse, including remote wards.
struct GovernanceOffice:Sendable,Codable,Equatable {
    var hour = -1
    var filed:Int64=0,decided:Int64=0,mediated:Int64=0,withdrawn:Int64=0
    var backlog:Int64 {filed-decided-mediated-withdrawn}
    var valid:Bool {
        (-1...50_000_000).contains(hour) &&
        [filed,decided,mediated,withdrawn].allSatisfy{(0...10_000_000_000_000_000).contains($0)} && backlog>=0
    }
    mutating func operate(_ office:InstitutionalCapacity,hour:Int) {
        guard self.hour<hour else{return}
        self.hour=hour
        let intake=Int64((office.filings*1000/24).rounded())
        filed+=intake
        let referrals=min(backlog*3/10,intake/2+backlog/120)
        mediated+=min(referrals,Int64((office.mediation*1000/24).rounded()))
        decided+=min(backlog,Int64((office.dailyHearings*1000/24).rounded()))
        withdrawn+=backlog/2160
    }
}
struct InstitutionalCapacity:Sendable,Codable,Equatable {
    var courts=0,offices=0,clinics=0,companies=0,people=0
    var hearings:Float=0,mediation:Float=0,licensed:Float=0
    // Optional counters keep outlook reports from older saves readable.
    var localReviews:Float?,centralReviews:Float?
    var reviews:Float {
        let local=localReviews ?? 0,central=centralReviews ?? 0
        return local+central+0.25*min(local,central)
    }
    var dailyHearings:Float {hearings+0.25*min(hearings,reviews)}
    var filings:Float {Float(people)*0.00029+Float(companies)*0.0064}
    var registry:Float {min(1,licensed/max(2,Float(companies)*0.082))}
    var aid:Float {min(1,mediation/max(0.85,filings*0.35))}
    func justice(_ queue:GovernanceOffice)->Float {
        guard hearings>0 else{return 0}
        let need=max(1,filings)+Float(queue.backlog)/18000
        return 0.31+0.69*min(1,dailyHearings/need)
    }
    var valid:Bool {
        [courts,offices,clinics,companies].allSatisfy{(0...Town.lotLimit).contains($0)} &&
        (0...Population.limit).contains(people) &&
        [hearings,mediation,licensed,localReviews ?? 0,centralReviews ?? 0].allSatisfy{(0...1_000_000_000).contains($0)}
    }
    mutating func inspect(_ l:Lot,hour:Int,operating:Int) {
        if l.trading && l.inService {companies+=1}
        people+=l.residents
        guard l.kind.governmentFacility else{return}
        let rate=l.governmentOutput(hour,budget:operating)
        guard rate>0 else{return}
        switch l.kind {
        case .courthouse:courts+=1;hearings+=rate
        case .cityHall,.civicHall:offices+=1;licensed+=rate
        case .prosecutorOffice:localReviews=(localReviews ?? 0)+rate
        case .prosecutorGeneral:centralReviews=(centralReviews ?? 0)+rate
        case .legalAid:clinics+=1;mediation+=rate
        default:break
        }
    }
}
extension Lot {
    func governmentOutput(_ hour:Int,budget:Int)->Float {
        guard kind.governmentFacility,inService,born+3<=hour,road>0,jobs>0,reliability>0.065 else{return 0}
        let capacity=Float(jobs)*efficiency
        let staff=0.12+0.88*min(1,Float(workers)/Float(jobs))
        let operational=capacity*staff*clamp(reliability,0,1)*Float(budget)/100
        switch kind {
        case .courthouse:return operational*0.47
        case .cityHall:return operational*0.65
        case .financeBureau:return min(4,operational*0.06)
        case .prosecutorOffice:return operational*0.48
        case .prosecutorGeneral:return operational*0.36
        case .civicHall:return operational*1.34
        case .legalAid:return operational*0.72
        default:return 0
        }
    }
}

enum BusinessFactor:Int,Sendable,CaseIterable {
    case talent,burden,law
    var key:String{switch self{case .talent:"talentScore";case .burden:"businessBurden";case .law:"legalScore"}}
}
struct BusinessResult:Sendable,Equatable,Codable {
    var firms=0,workers=0
    var talent:Float=0,burden:Float=0,law:Float=0
    var police:Float=0,court:Float=0,assistance:Float=0
    var firmTax:Float=0,socialCost:Float=0
    var scores:V3 {V3(talent,burden,law)}
    var score:Float {0.23*talent+0.36*(1-burden)+0.41*law}
    var valid:Bool {
        (0...Town.lotLimit).contains(firms) && (0...300_000_000).contains(workers) &&
        [talent,burden,law,police,court,assistance,socialCost].allSatisfy{(0...1.0001).contains($0)}
        && (-0.201...0.401).contains(firmTax)
    }
}
private struct ClimateSample {
    var covered:Double=0,weight:Double=0,companyTax:Double=0,occupations=0
    var people=0,firms=0,staff=0
    mutating func add(_ l:Lot,_ service:Catchment,_ town:Town) {
        let exposure=Double(l.residents)+Double(l.workers)*0.36
        people+=l.residents
        if exposure>0 {
            weight+=exposure
            covered+=Double(clamp(service.safety,0,1))*exposure
        }
        if l.trading && l.inService {
            let employees=max(1,l.workers)
            firms+=1;staff+=l.workers;occupations+=employees
            companyTax+=Double(town.fiscalPolicy?.corporate[l.product] ?? town.tax)*Double(employees)
        }
    }
    mutating func combine(_ b:Self){
        covered+=b.covered;weight+=b.weight;companyTax+=b.companyTax
        occupations+=b.occupations;people+=b.people;firms+=b.firms;staff+=b.staff
    }
    func result(_ town:Town,_ service:InstitutionalCapacity,court:Float,share:Float)->BusinessResult {
        let policy=town.cityPolicy.talent
        let granted=town.attraction?.recruited ?? 0,missed=town.attraction?.unfunded ?? 0
        let reach=1-Float(missed)/Float(max(granted+missed,1))*0.28
        let talent=clamp(0.24+policy.uplift*2.76*reach+service.registry*0.119,0,1)
        let tax=occupations>0 ? Float(companyTax/Double(occupations))*0.01:Float(town.tax)*0.01
        let police=weight>0 ? Float(covered/weight):0
        let burden=clamp(0.104+0.50*((tax+0.20)/0.60)+0.32*share-0.074*service.registry,0,1)
        let law=min(1,0.06+0.42*police+0.42*court+0.10*service.aid)
        return BusinessResult(firms:firms,workers:staff,talent:talent,burden:burden,law:law,police:police,
                              court:court,assistance:service.aid,firmTax:tax,socialCost:share)
    }
}
struct BusinessClimate:Sendable,Codable,Equatable {
    struct Day:Sendable,Codable,Equatable {
        let day:Int
        var scores:[Float]
    }
    let hour:Int
    let facilities:InstitutionalCapacity
    let city:BusinessResult
    let districts:[BusinessResult]
    var history=[Day]()
    var valid:Bool {
        (0...50_000_000).contains(hour) && facilities.valid && city.valid && districts.count<=128 &&
        districts.allSatisfy(\.valid) && history.count<=30 && history.allSatisfy{v in
            (0...2_100_000).contains(v.day) && v.scores.count<=129 && v.scores.allSatisfy{(0...1.001).contains($0)}
        }
    }
    func result(_ id:Int?)->BusinessResult {
        if let id,districts.indices.contains(id){return districts[id]}
        return city
    }
    func trend(_ id:Int?)->[Float] {
        let k=id.map{$0+1} ?? 0
        return history.compactMap{$0.scores.indices.contains(k) ? $0.scores[k]:nil}
    }
}
extension Town {
    func employerRate(_ id:Int)->Float {
        healthTerms(id) == .publicInsurance ? Float(insurance(id).employer)/100:0
    }
    mutating func surveyBusiness(_ coverage:[Catchment],advance:Bool) {
        var measures=InstitutionalCapacity(),samples=Array(repeating:ClimateSample(),count:districts.count)
        for i in lots.indices {
            let l=lots[i]
            measures.inspect(l,hour:hour,operating:fiscalPolicy?.service[l.kind] ?? budget)
            samples[l.district].add(l,coverage[i],self)
        }
        var queue=governance ?? GovernanceOffice()
        if advance {queue.operate(measures,hour:hour);governance=queue}
        let court=measures.justice(queue)
        var all=ClimateSample(),funded:Double=0
        let locals=samples.indices.map{ i -> BusinessResult in
            let rate=employerRate(i)
            all.combine(samples[i])
            funded+=Double(rate)*Double(samples[i].people)
            return samples[i].result(self,measures,court:court,share:rate)
        }
        let fraction=all.people>0 ? Float(funded/Double(all.people)):employerRate(-1)
        let city=all.result(self,measures,court:court,share:fraction)
        var report=BusinessClimate(hour:hour,facilities:measures,city:city,districts:locals,history:business?.history ?? [])
        if report.history.isEmpty || hour%24==0 {
            if report.history.last?.day==day {report.history.removeLast()}
            report.history.append(.init(day:day,scores:[city.score]+locals.map(\.score)))
            if report.history.count>30 {report.history.removeFirst()}
        }
        business=report
    }
    /// This is the support residents obtain from insured employment and the
    /// local business tax base. Employee income tax still reduces take-home
    /// pay through the household ledger, independently of this component.
    func publicBenefit(_ ward:Int)->Float {
        let rate=business?.result(ward).firmTax ?? Float(tax)/100
        let grant=healthTerms(ward) == .universalCare ? Float(1):employerRate(ward)
        return 0.105*grant+0.12*clamp(rate,-0.2,0.4)
    }
}
