import Foundation
import CivicCore
import simd

enum HealthPolicy:String,Codable,CaseIterable,Sendable {
    case universalCare,publicInsurance,marketCare
}
enum Specialty:String,Codable,CaseIterable,Sendable {
    case generalCare,emergencyCare,cardiology,paediatrics,orthopaedics,neuroscience,oncology,obstetrics,surgicalCare,rehabilitation
    var tariff:Int64 {
        switch self {
        case .generalCare:4100
        case .paediatrics,.rehabilitation:5200
        case .obstetrics,.orthopaedics:7300
        case .emergencyCare:8200
        case .neuroscience,.oncology:11400
        case .cardiology,.surgicalCare:9400
        }
    }
    var code:String {
        switch self {
        case .generalCare:"GENERAL"
        case .emergencyCare:"EMERGENCY"
        case .cardiology:"HEART"
        case .paediatrics:"CHILDREN"
        case .orthopaedics:"ORTHO"
        case .neuroscience:"NEURO"
        case .oncology:"ONCOLOGY"
        case .obstetrics:"MATERNITY"
        case .surgicalCare:"SURGERY"
        case .rehabilitation:"REHAB"
        }
    }
}
struct MedicalTeam:Codable,Equatable,Sendable {
    var consultations=0
    var referrals=0
    var recovered=0
    var expertUntil=0
    var requestedRate=100
    var training=0
    var activeClinics=0
    var beds=0
    var lab=false
    var quality=0
    var patientRevenue:Int64=0
    var cityRevenue:Int64=0
    var insuranceRevenue:Int64?
    var waived:Int64=0
    var ceiling:Int {100+(stars-1)*25}
    var stars:Int {
        let aptitude=training+consultations*3+recovered*5
        let experience=aptitude>=1050 ? 5:aptitude>=475 ? 4:aptitude>=150 ? 3:aptitude>=36 ? 2:1
        let standard=quality>=88 && lab && beds>0 ? 5:quality>=75 && (lab || beds>0) ? 4:quality>=57 ? 3:quality>=38 ? 2:1
        return min(standard,experience)
    }
    var valid:Bool {
        [consultations,referrals,recovered,training].allSatisfy{(0...100_000_000_000).contains($0)} &&
        (0...50_010_000).contains(expertUntil) && (50...200).contains(requestedRate) && (0...100).contains(quality) &&
        (0...256).contains(activeClinics) && (0...100_000).contains(beds) &&
        [patientRevenue,cityRevenue,waived,insuranceRevenue ?? 0].allSatisfy{(0...100_000_000_000_000_000).contains($0)}
    }
    func price(_ department:Specialty)->Int64 {
        department.tariff*Int64(min(ceiling,requestedRate))/100
    }
}
struct Admission:Codable,Equatable,Sendable {
    let actor:Int
    let unit:Specialty
    let discharge:Int
    var valid:Bool {actor>0 && actor<2_147_483_648 && (0...50_010_000).contains(discharge)}
}
struct CareReceipt:Codable,Equatable,Sendable {
    let actor,provider,hour:Int
    let unit:Specialty
    let terms:HealthPolicy
    let amount,patient,subsidy,relief:Int64
    let admitted:Bool
    var contract:CoverageTerms?
    var valid:Bool {
        (1...Int(Int32.max)).contains(actor) && provider>0 && provider<1_000_000_000 && (0...50_000_000).contains(hour)
          && [amount,patient,subsidy,relief].allSatisfy{(0...1_000_000).contains($0)} && amount==patient+subsidy+relief
          && contract.map{$0.valid && $0.policy==terms && $0.refund(amount)==subsidy} != false
    }
}
struct HealthSystem:Codable,Equatable,Sendable {
    static let expertContract=168
    static let expertHourly:Int64=3400
    var teams=[Specialty:MedicalTeam]()
    var admissions=[Admission]()
    var latest:CareReceipt?
    var missed=0
    var expertCost:Int64=0
    var active:[Specialty]{Specialty.allCases.filter{(teams[$0]?.activeClinics ?? 0)>0}}
    var level:Int {
        let count=active.count
        guard count>0 else{return 1}
        let avg=active.reduce(0){$0+(teams[$1]?.stars ?? 0)}/count
        return min(5,avg,count+1)
    }
    var beds:Int {teams.values.reduce(0){$0+$1.beds}}
    var valid:Bool {
        teams.values.allSatisfy(\.valid) && admissions.count<=4096 && admissions.allSatisfy(\.valid) &&
          (latest?.valid ?? true) && (0...100_000_000_000).contains(missed) && (0...100_000_000_000_000_000).contains(expertCost)
    }
    mutating func update(_ members:[Lot],at hour:Int,people:inout Population,book:inout CivicJournal) {
        var staff=[Specialty:Float](),capacity=[Specialty:Float]()
        let lab=members.contains{$0.wing?.unit == .diagnosticLab}
        for key in Array(teams.keys) {
            teams[key]?.activeClinics=0;teams[key]?.beds=0;teams[key]?.lab=lab
        }
        for l in members {
            guard let w=l.wing,let specialty=w.specialty else{continue}
            var team=teams[specialty] ?? MedicalTeam()
            team.lab=lab
            if w.unit != .bedTower {team.activeClinics+=1}
            if w.unit == .bedTower || w.unit == .urgentCentre {team.beds+=l.beds}
            let count=Float(max(1,l.jobs))
            capacity[specialty,default:0]+=count
            staff[specialty,default:0]+=Float(min(l.workers,l.jobs))*clamp(l.reliability,0,1)
            teams[specialty]=team
        }
        var waiting=[Admission]()
        for stay in admissions {
            if stay.discharge>hour {
                guard people.find(stay.actor) != nil else{continue}
                if people.stayUntil(stay.actor)==nil {people.stay(stay.actor,until:stay.discharge)}
                waiting.append(stay)
            }
            else if people.treat(stay.actor,change:16,on:hour/24) {teams[stay.unit]?.recovered+=1}
        }
        admissions=waiting
        for key in Specialty.allCases where teams[key] != nil {
            var team=teams[key]!
            let ratio=(staff[key] ?? 0)/max(1,capacity[key] ?? 1)
            let expert=team.expertUntil>hour && team.activeClinics>0
            if expert {
                expertCost+=Self.expertHourly;book.extra+=Self.expertHourly*24
                team.training+=1
            }
            let score=Int(ratio*58)+(lab ? 9:0)+(expert ? 18:0)+(team.beds>0 ? 5:0)
            team.quality=team.activeClinics>0 ? min(100,28+score+min(15,team.consultations/8)):0
            teams[key]=team
        }
    }
    mutating func treat(_ person:Int,at provider:Lot,policy:HealthPolicy,people:inout Population,
                        hour:Int,urgent:Bool,cover:CoverageTerms?=nil)->CareReceipt? {
        guard let i=people.find(person) else{return nil}
        let r=people[i]
        let unit=provider.wing?.specialty ?? .emergencyCare
        var team=teams[unit] ?? MedicalTeam()
        let current=admissions.filter{$0.unit==unit}.count
        let rest=urgent || r[6]<48
        let admitted=rest && admissions.count<4096 && current<team.beds && !admissions.contains{$0.actor==person}
        let expert=team.expertUntil>hour
        let bonus=(expert ? 7:0)+(team.lab ? 4:0)+team.stars*2
        let recovered=people.treat(person,change:(urgent ? 19:7)+bonus,on:hour/24)
        guard recovered else{return nil}
        if admitted {
            let discharge=hour+max(6,36-bonus)
            admissions.append(Admission(actor:person,unit:unit,discharge:discharge))
            people.stay(person,until:discharge)
        }else if rest {team.referrals+=1}
        let bill=team.price(unit)+(admitted ? 7600:0)
        let plan=cover ?? CoverageTerms(subscriber:.individual,policy:policy,shares:InsuranceShares())
        let result=CareReceipt.issue(person,provider:provider.id,hour:hour,unit:unit,plan:plan,
            amount:bill,admitted:admitted,people:&people)
        team.consultations+=1;team.cityRevenue+=result.municipalPayment
        if policy == .publicInsurance {team.insuranceRevenue=(team.insuranceRevenue ?? 0)+result.subsidy}
        team.patientRevenue+=result.patient;team.waived+=result.relief
        if !admitted && r[6]<65 && people[i][6]>=65 {team.recovered+=1}
        teams[unit]=team
        latest=result
        return result
    }
}
extension CampusWing {
    var specialty:Specialty? {
        switch unit {
        case .urgentCentre,.medicalPad:.emergencyCare
        default:clinic
        }
    }
}
extension Town {
    func healthTerms(_ district:Int)->HealthPolicy {
        let city=cityPolicy.health ?? .publicInsurance
        return districts.indices.contains(district) ? districts[district].health ?? city:city
    }
    /// Attribute coverage to the patient's home, including emergencies
    /// attended in a different district. Cover and fee are fixed at arrival.
    mutating func clinicalResponse(_ person:Int,base:Int,home:Int?,people:inout Population,defaultGain:Int,
                                   expense:inout Int64,slots:[Int:Int]?=nil) {
        guard let k=people.find(person),lots.indices.contains(base) else{return}
        let lot=lots[base],r=people[k]
        let address=slots.map{$0[r.home]} ?? lots.firstIndex{$0.id==r.home}
        let ward=(address ?? home).flatMap{lots.indices.contains($0) ? lots[$0].district:nil} ?? lot.district
        let plan=CoverageTerms(subscriber:CareReceipt.sponsor(r,lots,indices:slots),policy:healthTerms(ward),shares:insurance(ward))
        let receipt:CareReceipt
        if let id=lot.wing?.campus,let i=campuses?.firstIndex(where:{$0.id==id}),
           let invoice=campuses?[i].medicine?.treat(person,at:lot,policy:plan.policy,people:&people,hour:hour,urgent:true,cover:plan) {
            receipt=invoice
        }else {
            guard people.treat(person,change:defaultGain,on:day) else{return}
            receipt=CareReceipt.issue(person,provider:lot.id,hour:hour,unit:.emergencyCare,
                plan:plan,amount:Specialty.emergencyCare.tariff,admitted:false,people:&people)
        }
        receipt.book(&lots,at:base,ward:ward,ledger:&healthFund)
        expense+=receipt.municipalPayment
    }
}
