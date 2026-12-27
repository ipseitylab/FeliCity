import Foundation
import CivicCore

enum CarePayer:Int,CaseIterable,Sendable {
    case patient,employer,government
    var label:String {switch self {case .patient:"carePatient";case .employer:"careEmployer";case .government:"carePublic"}}
    var icon:String {switch self {case .patient:"person.fill";case .employer:"briefcase.fill";case .government:"building.columns.fill"}}
}

/// Whole percentage points. Keep one payer fixed whenever possible, so
/// adjusting the second slider never silently changes a third setting.
struct InsuranceShares:Sendable,Codable,Equatable {
    var patient=28,employer=32,government=40
    var valid:Bool {
        (0...100).contains(patient) && (0...100).contains(employer) && (0...100).contains(government) &&
        patient+employer+government==100
    }
    subscript(_ k:CarePayer)->Int {
        get {switch k {case .patient:patient;case .employer:employer;case .government:government}}
        set {switch k {case .patient:patient=newValue;case .employer:employer=newValue;case .government:government=newValue}}
    }
    func setting(_ payer:CarePayer,to value:Int,locking:CarePayer?=nil)->Self {
        guard payer != locking else{return self}
        let locked=locking ?? (payer == .employer ? .government:.employer)
        let others=CarePayer.allCases.filter{$0 != payer && $0 != locked}
        guard let balance=others.first else{return self}
        var next=self
        next[payer]=clamp(value,0,locking==nil ? 100:100-self[locked])
        next[locked]=min(100-next[payer],self[locked])
        next[balance]=100-next[locked]-next[payer]
        return next
    }
}

enum InsuranceClass:Int32,Codable,Sendable,CaseIterable {
    case individual,employed,civilService
    var label:String {switch self {case .individual:"careIndividual";case .employed:"careEmployee";case .civilService:"careOfficial"}}
}
extension Lot {
    var insuranceClass:InsuranceClass {
        guard active,jobs>0 else{return .individual}
        switch kind {
        case .cityHall,.financeBureau,.prosecutorGeneral,.prosecutorOffice,.courthouse,.civicHall,.police,.policeHQ,.jail,.prison:return .civilService
        default:return trading && enterprise?.solvent==false ? .individual:.employed
        }
    }
}
struct CoverageTerms:Sendable,Codable,Equatable {
    var subscriber:InsuranceClass
    var policy:HealthPolicy
    var shares:InsuranceShares
    var covered:Int {
        switch policy {
        case .universalCare:100
        case .marketCare:0
        case .publicInsurance:shares.government+(subscriber == .individual ? 0:shares.employer)
        }
    }
    /// A full contract costs 100 cents per covered person per day. With
    /// no sponsor there is no work contribution. The personal rate also
    /// falls with the reduction in coverage. The base public rate stays put.
    var premium:HealthPremium {
        guard policy == .publicInsurance else{return HealthPremium()}
        let personal=subscriber == .individual ? (shares.patient*(100-shares.employer)+50)/100:shares.patient
        return HealthPremium(insured:1,independent:subscriber == .individual ? 1:0,
            officials:subscriber == .civilService ? 1:0,resident:Int64(personal),
            employer:subscriber == .employed ? Int64(shares.employer):0,
            government:Int64(shares.government),civil:subscriber == .civilService ? Int64(shares.employer):0)
    }
    func refund(_ amount:Int64)->Int64 {amount*Int64(covered)/100}
    var valid:Bool {shares.valid}
}
struct HealthPremium:Sendable,Codable,Equatable {
    var insured=0,independent=0,officials=0
    var resident:Int64=0,employer:Int64=0,government:Int64=0,civil:Int64=0
    var publicCost:Int64 {government+civil}
    var total:Int64 {resident+employer+publicCost}
    var valid:Bool {
        guard (0...100_000_000).contains(insured),(0...insured).contains(independent),
              (0...insured-independent).contains(officials),
              [resident,employer,government,civil].allSatisfy({(0...Int64(insured)*100).contains($0)}) else{return false}
        return civil<=Int64(officials)*100 && employer<=Int64(insured-officials-independent)*100 && total<=Int64(insured)*100
    }
    mutating func collect(_ p:FelPlace){
        insured+=Int(p.members);independent+=Int(p.unsupported);officials+=Int(p.officials)
        resident+=p.personalPaid;employer+=p.workPaid;government+=p.publicPaid;civil+=p.civilPaid
    }
    mutating func merge(_ v:Self) {
        insured+=v.insured;independent+=v.independent;officials+=v.officials
        resident+=v.resident;employer+=v.employer;government+=v.government;civil+=v.civil
    }
}
struct HealthSpending:Sendable,Codable,Equatable {
    var premium=HealthPremium()
    var cases=0
    var billed:Int64=0,patients:Int64=0,insurance:Int64=0,treasury:Int64=0,charity:Int64=0
    var residual:Int64 {billed-patients-insurance-treasury-charity}
    var valid:Bool {
        premium.valid && (0...100_000_000).contains(cases) &&
        [billed,patients,insurance,treasury,charity].allSatisfy{(0...100_000_000_000_000).contains($0)}
        && residual==0
    }
    mutating func record(_ v:CareReceipt){
        cases+=1;billed+=v.amount;patients+=v.patient;charity+=v.relief
        if v.terms == .publicInsurance {insurance+=v.subsidy}else{treasury+=v.subsidy}
    }
    mutating func merge(_ v:Self){
        cases+=v.cases;billed+=v.billed;patients+=v.patients;insurance+=v.insurance
        treasury+=v.treasury;charity+=v.charity;premium.merge(v.premium)
    }
}
/// The fund is legally and arithmetically separate from city revenue.
/// A claims deficit remains visible in the fund. There is no automatic
/// transfer from the treasury when insurance pays out more than it charges.
struct MedicalLedger:Sendable,Codable,Equatable {
    struct Item:Sendable,Codable,Equatable {
        let hour:Int
        var all=HealthSpending()
        var districts=[Int:HealthSpending]()
        var valid:Bool {
            guard (0...50_000_000).contains(hour),all.valid,districts.count<=Town.districtLimit else{return false}
            var total=HealthSpending()
            for (id,x) in districts {
                guard (0..<Town.districtLimit).contains(id),x.valid else{return false}
                total.merge(x)
            }
            return total==all
        }
    }
    var recent=[Item]()
    var receipts:Int64=0,outlays:Int64=0
    var balance:Int64 {receipts-outlays}
    var latest:CareReceipt?
    var valid:Bool {
        recent.count<=24 && recent.allSatisfy(\.valid) && latest?.valid != false &&
        (0...1_000_000_000_000_000_000).contains(receipts) && (0...1_000_000_000_000_000_000).contains(outlays) &&
        zip(recent,recent.dropFirst()).allSatisfy{$0.0.hour<$0.1.hour}
    }
    mutating func index(_ hour:Int)->Int {
        if recent.last?.hour != hour {
            recent.removeAll{$0.hour<=hour-24 || $0.hour>=hour}
            recent.append(Item(hour:hour))
        }
        return recent.count-1
    }
    mutating func contribute(_ perWard:[HealthPremium],hour:Int) {
        let i=index(hour)
        for (id,p) in perWard.enumerated() where p.insured>0 {
            recent[i].all.premium.merge(p)
            recent[i].districts[id,default:HealthSpending()].premium.merge(p)
            receipts+=p.total
        }
    }
    mutating func post(_ v:CareReceipt,ward:Int) {
        let i=index(v.hour)
        recent[i].all.record(v)
        recent[i].districts[ward,default:HealthSpending()].record(v)
        latest=v
        if v.terms == .publicInsurance {outlays+=v.subsidy}
    }
    func lastDay(_ hour:Int,ward:Int?=nil)->HealthSpending {
        var v=HealthSpending()
        for h in recent where h.hour>hour-24 && h.hour<=hour {
            if let id=ward {if let item=h.districts[id] {v.merge(item)}}
            else {v.merge(h.all)}
        }
        return v
    }
    func publicCost(_ hour:Int)->Int64 {
        guard let last=recent.last,last.hour==hour else{return 0}
        return last.all.premium.publicCost
    }
}
extension Town {
    func insurance(_ ward:Int?=nil)->InsuranceShares {
        let global=council?.insurance ?? InsuranceShares()
        guard let ward,districts.indices.contains(ward),districts[ward].health == .publicInsurance else{return global}
        return districts[ward].insurance ?? global
    }
    func healthCover(_ person:Resident,home:Int?=nil,indices:[Int:Int]?=nil)->CoverageTerms {
        let address=indices.map{$0[person.home]} ?? lots.firstIndex{$0.id==person.home}
        let ward=address.map{lots[$0].district} ?? home ?? -1
        let sponsor=CareReceipt.sponsor(person,lots,indices:indices)
        return CoverageTerms(subscriber:sponsor,policy:healthTerms(ward),shares:insurance(ward))
    }
}
extension CareReceipt {
    static func sponsor(_ person:Resident,_ lots:[Lot],indices:[Int:Int]?)->InsuranceClass {
        guard (18..<66).contains(person.years),person.employer>0 else{return .individual}
        let k=indices.map{$0[person.employer]} ?? lots.firstIndex{$0.id==person.employer}
        guard let i=k,lots.indices.contains(i) else{return .individual}
        return lots[i].insuranceClass
    }
    static func issue(_ person:Int,provider:Int,hour:Int,unit:Specialty,plan:CoverageTerms,
                      amount:Int64,admitted:Bool,people:inout Population)->Self {
        let share=plan.refund(amount)
        let paid=people.debitVisit(person,amount:amount-share,day:hour/24,event:20)
        return Self(actor:person,provider:provider,hour:hour,unit:unit,terms:plan.policy,amount:amount,
                    patient:paid,subsidy:share,relief:amount-paid-share,admitted:admitted,contract:plan)
    }
    func book(_ lots:inout [Lot],at base:Int,ward:Int,ledger:inout MedicalLedger?) {
        lots[base].cash+=patient+subsidy
        if ledger==nil {ledger=MedicalLedger()}
        ledger?.post(self,ward:ward)
    }
    var municipalPayment:Int64 {terms == .universalCare ? subsidy:0}
}
