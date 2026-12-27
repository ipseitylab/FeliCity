import Foundation
import simd
import CivicCore

/// Rolling household observations. The native settlement already visits
/// each household, so a citywide survey never needs a second resident scan.
struct ResidentPulse:Sendable,Codable,Equatable {
    var mean:V3
    init(prior:V3?,sample:V3,fraction:Float){
        let t=1-exp(-max(0.02,fraction)*1.38)
        mean=prior.map{lerp($0,sample,t)} ?? sample
    }
    var valid:Bool{mean.x.isFinite && mean.y.isFinite && mean.z.isFinite && simd_reduce_min(mean)>=0 && simd_reduce_max(mean)<=1.001}
}
enum CitySense:String,Sendable,CaseIterable,Codable {
    case opportunity,wellBeing,security
    var index:Int {switch self{case .opportunity:0;case .wellBeing:1;case .security:2}}
    var symbols:String {switch self{case .opportunity:"chart.line.uptrend.xyaxis";case .wellBeing:"heart.fill";case .security:"shield.lefthalf.filled"}}
    var weights:V4 {
        switch self{
        case .opportunity:V4(0.36,0.28,0.2,0.16)
        case .wellBeing:V4(0.36,0.25,0.23,0.16)
        case .security:V4(0.34,0.26,0.25,0.15)
        }
    }
    var factors:[String]{
        switch self {
        case .opportunity:["purchasingPower","careerAccess","educationAccess","dailyAccess"]
        case .wellBeing:["residentMood","cleanQuiet","healthAccess","greenComfort"]
        case .security:["communitySafety","rescueReadiness","serviceStability","roadSafety"]
        }
    }
}
struct CityExperience:Codable,Sendable,Equatable {
    var benefits=V4.zero,comfort=V4.zero,security=V4.zero
    subscript(_ sense:CitySense)->V4{
        switch sense {case .opportunity:benefits;case .wellBeing:comfort;case .security:security}
    }
    var values:V3{
        V3(dot(benefits,CitySense.opportunity.weights),
           dot(comfort,CitySense.wellBeing.weights),
           dot(security,CitySense.security.weights))
    }
    var valid:Bool{
        [benefits,comfort,security].allSatisfy{v in (0..<4).allSatisfy{(0...1.001).contains(v[$0])}}
    }
    mutating func add(_ point:CityExperience,weight:Float){
        benefits+=point.benefits*weight
        comfort+=point.comfort*weight
        security+=point.security*weight
    }
    mutating func normalize(_ count:Int){
        let n=Float(max(1,count))
        benefits/=n;comfort/=n;security/=n
    }
    func individual(_ person:Resident,card:FelCard)->Self{
        var result=self
        let gross=Int64(card.income)+Int64(card.welfare)+Int64(card.pension)
        let discretionary=gross-Int64(card.tax)-Int64(card.rent)-Int64(card.utilities)
        if card.nextDay>0 && Int64(card.rent)+gross>0 {
            let resource=0.43+Float(discretionary)/22000+clamp(Float(person.savings)/980000,-0.2,0.21)
            result.benefits.x=clamp(resource-(card.flags&1==1 ? 0.2:0),0,1)
        }
        if (18..<66).contains(person.years) {
            result.benefits.y=person.employer>0 || card.flags&32 != 0 ? 1:0
        }
        result.comfort.x=Float(card.happiness)*0.001
        result.comfort.z=clamp(0.54*Float(person.fitness)/100+0.46*comfort.z,0,1)
        if card.flags&1>0 {result.security.z*=0.52}
        return result
    }
}
struct CommunitySurvey:Codable,Sendable,Equatable {
    struct DistrictResult:Codable,Sendable,Equatable {
        var residents=0
        var scores=CityExperience()
    }
    struct Day:Codable,Sendable,Equatable {
        let day:Int
        let city:V3
        let districts:[V3]
        var valid:Bool{
            guard (0...2_100_000).contains(day),districts.count<=128 else{return false}
            return (districts+[city]).allSatisfy{v in (0..<3).allSatisfy{(0...1.001).contains(v[$0])}}
        }
    }
    var hour=0
    var city=DistrictResult()
    var districts=[DistrictResult]()
    var recent=[Day]()
    var valid:Bool{
        recent.count<=30 && recent.allSatisfy(\.valid) && (0...50_000_000).contains(hour)
        && districts.count<=128 && (districts+[city]).allSatisfy{$0.scores.valid && (0...Population.limit).contains($0.residents)}
        && districts.reduce(0){$0+$1.residents}==city.residents
    }
    func result(_ district:Int?)->DistrictResult{
        if let district,districts.indices.contains(district){return districts[district]}
        return city
    }
    func history(_ district:Int?,sense:CitySense)->[Float]{
        recent.compactMap{v in
            guard let district else{return v.city[sense.index]}
            return v.districts.indices.contains(district) ? v.districts[district][sense.index]:nil
        }
    }
}
extension Town {
    func experience(_ l:Lot,_ services:Catchment)->CityExperience{
        func norm(_ v:Float)->Float{clamp(v,0,1)}
        let home=l.pulse?.mean ?? V3(norm(0.68-Float(districts[l.district].tax-8)*0.012),l.quality,0.84)
        let air=environment.local(l.center)
        let reliability=l.delivery.map{min($0.water,$0.electric,0.12+0.88*$0.drain)} ?? l.reliability
        let record=l.desk
        let exposed=l.damaged ? Float(0.08):1
        let communications=l.delivery?.businessAccess ?? 0
        let phone=l.delivery?.network?.speech ?? 0
        let career=norm(1-unemployment)
        let paid=norm(home.x-Float(districts[l.district].tax-8)*0.003)
        let school=norm(services.education*0.85+communications*0.15)
        let access=norm((services.shop>0 ? Float(0.34):0)+services.station*0.27+communications*0.17+services.collection*0.22)
        let convenience=norm(access*0.84+publicBenefit(l.district))
        let environmentScore=norm(1-0.56*air.pollution.x-0.42*air.pollution.y-0.34*air.climate.x-0.3*air.pollution.z)
        let parks=norm(services.park*0.52+air.amenity.y*0.33+(services.leisure>0 ? 0.15:0))
        let health=norm(home.z*0.61+services.care*0.39)
        let safety=norm((1-record.crime)*0.73+services.safety*0.27)
        let readiness=norm((services.fire*0.42+services.care*0.26+record.availability*0.24+0.08*phone)*(1-record.fire))
        let stable=norm(reliability*0.75+Float(1)/(4+Float(max(0,l.delivery?.outage ?? 0))))
        let vehicleLoad=Float(fieldTraffic?[l.road] ?? 0)
        let hazard=incidents[l.road] != nil || frontageIncidents?[l.id] != nil ? Float(0.58):0
        let streets=norm(1-hazard-(wear[l.road] ?? 0)*0.22-vehicleLoad/(vehicleLoad+138)*0.24)
        let rules=cyclePolicy(l.district)
        let loss=rules.sharing == .suspended ? Float(0.052):0
        let risk=rules.entryRisk(l)
        let clutter=cycleReport?.local(l.district).safetyLoss ?? 0
        return CityExperience(benefits:V4(paid,career,school,convenience),
            comfort:V4(norm(home.y),norm(environmentScore-loss),health,parks)*exposed,
            security:V4(safety,norm(readiness-risk),stable,norm(streets-clutter))*exposed)
    }
    func experience(_ l:Lot)->CityExperience{
        let index=lots.firstIndex{$0.id==l.id}
        let values=services?.values ?? []
        return experience(l,index.flatMap{values.indices.contains($0) ? values[$0]:nil} ?? Catchment())
    }
    mutating func recordOutlook(_ graph:StreetGraph,advance:Bool=false){
        // A change in service district, staffing or a disabled building can
        // invalidate reach without changing the number of lots.
        let coverage=self.coverage(graph)
        surveyBusiness(coverage,advance:advance)
        var survey=CommunitySurvey(hour:hour,districts:Array(repeating:.init(),count:districts.count))
        for i in lots.indices where lots[i].residents>0 {
            let l=lots[i],ward=l.district
            let result=experience(l,coverage[i])
            survey.districts[ward].scores.add(result,weight:Float(l.residents))
            survey.districts[ward].residents+=l.residents
        }
        for i in survey.districts.indices {
            let n=survey.districts[i].residents
            survey.city.scores.add(survey.districts[i].scores,weight:1)
            survey.city.residents+=n
            survey.districts[i].scores.normalize(n)
        }
        survey.city.scores.normalize(survey.city.residents)
        survey.recent=outlook?.recent ?? []
        if survey.city.residents>0 && (survey.recent.isEmpty || hour%24==0) {
            if survey.recent.last?.day==day {survey.recent.removeLast()}
            survey.recent.append(.init(day:day,city:survey.city.scores.values,districts:survey.districts.map{$0.scores.values}))
            if survey.recent.count>30 {survey.recent.removeFirst()}
        }
        outlook=survey
        happiness=survey.city.scores.values.y
    }
}
