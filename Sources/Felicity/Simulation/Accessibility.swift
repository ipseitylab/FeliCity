import Foundation
import simd
import CivicCore
import FelicityContracts

struct PropertyRules:Codable,Equatable,Sendable {
    var housing:Int?,jobs:Int?,floors:Int?
    var shell:CommunityShell?
    var architecture:Architecture?
    var exterior:Use?
    var levelLock=false
    var protectedLease=false
    var valid:Bool {
        exterior?.category != 3 && (0...2000).contains(housing ?? 0) && (0...3000).contains(jobs ?? 0) && (1...120).contains(floors ?? 1)
    }
}
struct FiscalPolicy:Codable,Equatable,Sendable {
    var education=Array(repeating:0,count:5)
    var corporate=[Product:Int]()
    var service=[Use:Int]()
    var valid:Bool {
        education.count==5 && education.allSatisfy{(-20...30).contains($0)} && corporate.values.allSatisfy{(-20...40).contains($0)} &&
        service.values.allSatisfy{(50...150).contains($0)}
    }
}
struct PlaceLedger:Codable,Equatable,Sendable {
    var payroll:Int64=0,consumption:Int64=0,rent:Int64=0,tax:Int64=0
    var deaths=0,skills=0
    var earners:Int?
    var insurance:Int64?
    var requests:Int?,patient:Int?,enrolled:Int?
    var schooling:SchoolRecords?
    init(_ site:FelPlace) {
        if site.companyPaid>0 {insurance=site.companyPaid}
        enrolled=site.enrolled>0 ? Int(site.enrolled):nil
        if site.residents>0 {schooling=SchoolRecords(site)}
        requests=Int(site.unwell);patient=Int(site.patient)
        payroll=site.payroll;consumption=site.consumption;rent=site.leases;tax=site.incomeTax
        deaths=Int(site.deaths);skills=Int(site.educated);earners=Int(site.earners)
    }
}
struct Catchment:Sendable {
    var care:Float=0,safety:Float=0,education:Float=0,collection:Float=0,park:Float=0
    var nursery=0,school=0,middle=0,senior=0,college=0
    var nextNursery=0,nextSchool=0,nextMiddle=0,nextSenior=0,nextCollege=0
    var accessToSchools=V4.zero
    var shop:Int=0,leisure:Int=0,shelter:Int=0
    var welfare:Float=0,station:Float=0,fire:Float=0,heating:Float=0
    var access:V4{V4(care,safety,education,collection)}
}
extension Lot {
    /// Match the responder roster used by dispatch. Custody transport
    /// and courts are important services but cannot send patrol cars.
    var responder:Use? {
        switch kind {
        case .police,.policeHQ:return .police
        case .fire,.fireBase:return .fire
        default:return nil
        }
    }
    var responseStrength:Float {
        guard availableVehicles>0 else{return 0}
        let crew=fixedJobs>0 ? Float(max(0,workers-deliveryStaff))/Float(fixedJobs):1
        // Dispatch retains a standby shift even when regular posts are vacant.
        return crew<0.22 ? 0.33:crew<0.6 ? 0.68:1
    }
    var coverageStrength:Float {
        switch serviceArea {
        case .police,.fire:return responder == nil ? 0:responseStrength
        case .clinic,.garbage:return responseStrength
        default:return 1
        }
    }
}
/// Rebuild when the site list, public connections, service level, or damage changes.
/// The index is derived from the current graph and is never serialized.
struct ServiceCoverage:Codable,Sendable {
    struct Source:Sendable {
        var point:V2
        var district,id,component:Int
        var kind:Use
        var stage:TeachingStage?
        var institution:Int
        var multiplier:Float
        var allowed:Set<Int>
    }
    var values=[Catchment]()
    var entrances=[PassengerAccess]()
    var scheduleKey:Int?
    var network:ObjectIdentifier?
    private var digest:UInt64=0
    var wireless:RadioFootprint?
    var facilities=[Int]()
    init(){}
    init(from decoder:Decoder)throws{}
    func encode(to encoder:Encoder)throws{var c=encoder.singleValueContainer();try c.encode(1)}
    static func signature(_ town:Town,_ graph:StreetGraph)->UInt64{
        var key=UInt64(town.lots.count)
        for l in town.lots {
            let grid=graph.component[l.road] ?? 0
            let code=UInt64(truncatingIfNeeded:l.id &* 131 &+ l.district &* 211 &+ grid &* 419 &+ l.level)
            let place=UInt64(l.center.x.bitPattern)<<32 | UInt64(l.center.y.bitPattern)
            key=(key &* 1099511628211) ^ code ^ place
            key &+= UInt64(truncatingIfNeeded:l.kind.hashValue)
            if let site=l.leisureSite {key ^= UInt64(truncatingIfNeeded:site.hashValue)}
            if l.kind == .telecom {key ^= UInt64(truncatingIfNeeded:l.engineer.phone.hashValue)}
            key ^= UInt64(l.coverageStrength.bitPattern)<<17
            if let w=l.wing {
                key ^= UInt64(w.performance*89)
                if w.unit.seats>0 && l.campusOpen(at:town.hour) {key ^= 0x3d6ce837}
            }
            if let b=l.campus {key ^= UInt64(truncatingIfNeeded:b.hashValue)}
            if l.inService && l.born+3<=town.hour {key ^= 0x9d96e46cce6fdb89}
        }
        return key
    }
    init(_ town:Town,_ graph:StreetGraph,key:UInt64,entrances:[PassengerAccess]){
        digest=key
        self.entrances=entrances
        scheduleKey=PassengerAccess.scheduleKey(town)
        network=ObjectIdentifier(graph.mobility)
        facilities=town.lots.indices.filter {i in
            let kind=town.lots[i].serviceArea
            return kind == .telecom || kind == .fire || kind == .police || town.lots[i].kind.daySchool
        }
        var list=[Source]()
        var byComponent=[Int:[Int]]()
        for l in town.lots where l.inService && l.born+3<=town.hour {
            guard let component=graph.component[l.road] else{continue}
            if let w=l.wing,w.unit.seats>0,!l.campusOpen(at:town.hour) {continue}
            if let w=l.wing,(l.serviceArea == .university || l.serviceArea == .school),w.unit.seats==0 {continue}
            switch l.serviceArea {
            case .clinic,.fire,.police,.school,.university,.garbage,.park,.retail,.organic,.department,.leisure,.hotel,.shelter,.stadium,.heating,.mixed:
                break
            default:continue
            }
            let coverage=l.coverageStrength
            guard coverage>0 else{continue}
            let factor=(0.86+0.14*Float(l.level))*l.efficiency*coverage
            byComponent[component,default:[]].append(list.count)
            list.append(Source(point:l.center,district:l.district,id:l.id,component:component,kind:l.serviceArea,stage:l.teachingStage,
                               institution:l.wing?.campus ?? -l.id,multiplier:factor,allowed:l.civic.serves))
        }
        let start=list
        let grouped=byComponent
        let lots=town.lots
        let components=graph.component
        let stops=PassengerAccess.Index(entrances)
        values=Array(repeating:Catchment(),count:lots.count)
        values.withUnsafeMutableBufferPointer{b in
            guard let base=b.baseAddress else{return}
            nonisolated(unsafe) let target=base
            let jobs=min(64,max(1,lots.count/96))
            DispatchQueue.concurrentPerform(iterations:jobs){k in
                for index in (k*lots.count/jobs)..<((k+1)*lots.count/jobs) {
                    let l=lots[index]
                    guard let component=components[l.road] else{continue}
                    let sources=grouped[component] ?? []
                    var a=Catchment(),shop:Float=0,leisure:Float=0
                    a.station=stops.score(at:l.center,component:component)
                    var nursery=SchoolOptions(),primary=SchoolOptions(),junior=SchoolOptions(),senior=SchoolOptions(),college=CollegeOptions()
                    for n in sources {
                        let p=start[n]
                        if !p.allowed.isEmpty && !p.allowed.contains(l.district){continue}
                        let d=distance_squared(p.point,l.center)
                        if d>6_250_000 && sources.count>48 && p.stage==nil {continue}
                        let factor:Float=p.multiplier*(l.district==p.district ? 1:0.55)
                        let q=min(1,exp(-sqrt(d)/310)*factor)
                        switch p.kind {
                        case .clinic:a.care=max(a.care,q)
                        case .fire:a.fire=max(a.fire,q)
                        case .police:a.safety=max(a.safety,q)
                        case .school,.university:
                            if q>a.education {a.education=q}
                            if let stage=p.stage {
                                let match=stage.coverage(sqrt(d),stage == .higher ? 1:factor)
                                switch stage {
                                case .preschool:nursery.include(p.id,match)
                                case .primary:primary.include(p.id,match)
                                case .junior:junior.include(p.id,match)
                                case .senior:senior.include(p.id,match)
                                case .higher:college.include(p.id,institution:p.institution,value:0.92+0.08*q)
                                }
                            }
                        case .garbage:a.collection=max(a.collection,q)
                        case .retail,.organic,.department,.mixed:
                            if q>shop && p.id != l.id {a.shop=p.id;shop=q}
                        case .park,.leisure,.hotel,.stadium:
                            if q>leisure {a.leisure=p.id;leisure=q}
                            if p.kind == .park {a.park=max(a.park,q)}
                        case .shelter:if q>a.welfare {a.shelter=p.id;a.welfare=q}
                        case .heating:a.heating=max(a.heating,min(1,factor/(1+d/620000)))
                        default:break
                        }
                    }
                    a.school=primary.first;a.nextSchool=primary.alternate
                    a.nursery=nursery.first;a.nextNursery=nursery.alternate
                    a.middle=junior.first;a.nextMiddle=junior.alternate
                    a.senior=senior.first;a.nextSenior=senior.alternate
                    a.accessToSchools=V4(nursery.score,primary.score,junior.score,senior.score)
                    a.college=college.first;a.nextCollege=college.alternate
                    target[index]=a
                }
            }
        }
    }
    func matches(_ signature:UInt64,_ count:Int)->Bool{values.count==count && digest==signature}
}
extension Town {
    mutating func coverage(_ graph:StreetGraph)->[Catchment] {
        let key=ServiceCoverage.signature(self,graph)
        let entrances=PassengerAccess.entrances(self,graph)
        if let old=services,old.matches(key,lots.count),old.entrances==entrances {
            let schedule=PassengerAccess.scheduleKey(self)
            services?.scheduleKey=schedule
            services?.network=ObjectIdentifier(graph.mobility)
            return old.values
        }
        let next=ServiceCoverage(self,graph,key:key,entrances:entrances);services=next;return next.values
    }
}
extension Use {
    var qualification:Int {
        switch self {
        case .university,.tech,.finance,.corporate,.clinic,.hospital,.college,.observatory,.traumaBase:return 4
        case .office,.bank,.heating,.telecom,.airport,.power,.school,.kindergarten,.middleSchool,.seniorHigh,.hotel:return 3
        case .retail,.garage,.park,.warehouse,.garbage,.maintenance:return 1
        default:return 2
        }
    }
}
extension Lot {
    func leasePrice(landValue: Float) -> Int32 {
        let lease: Float = kind == .affordable ? 760 : 980 + quality * 920 + Float(level * 75) + landValue * 620
        let split: Float = sharing > 0 ? Float(standardHomes) / Float(max(1, residents)) : 1
        return Int32(lease * (industry?.rent ?? 1) * split)
    }
}
extension City {
    @discardableResult
    mutating func reconcilePeople(_ graph:StreetGraph,advance:Bool=false,insideTick:Bool=false,landings:[Int:AirLease]=[:])->Bool {
        var book=CivicJournal(landings:landings)
        return reconcilePeople(graph,advance:advance,insideTick:insideTick,book:&book)
    }
    mutating func reconcilePeople(_ graph:StreetGraph,advance:Bool,insideTick:Bool,book:inout CivicJournal)->Bool {
        let landings=book.landings
        var universities=UniversitySession(town)
        var tick=FelCycle()
        tick.hour=Int32(clamping:town.hour);tick.advance=advance ? 1:0
        tick.refresh=advance ? 0:1
        if advance {tick.dividendFund=town.exchange.dividendFund ?? 0}
        tick.serial=Int32(clamping:census.serial)
        tick.populationCap=Int32(Population.limit)
        tick.maxTrips=Int32(Population.limit)
        if advance,town.campuses?.contains(where:{$0.flights?.passengerService==true})==true {tick.moveLimit=4096}
        tick.wet=town.environment.wet;tick.snow=town.environment.snow
        let catchments=town.coverage(graph)
        let fiscal=town.fiscalPolicy ?? FiscalPolicy()
        let tax=fiscal.education.map{Int32(clamping:$0)}
        guard tax.count==5 else{return false}
        let count=town.lots.count
        let resources=town.environment
        let cold=clamp((15-resources.temperature)/38,0,1)
        let service=town.budget
        let plans=town.districts.indices.map{town.healthTerms($0) == .publicInsurance ? town.insurance($0):nil}
        var places=[FelPlace](unsafeUninitializedCapacity:count){array,n in
            for i in 0..<count {
                let h=town.lots[i],a=catchments[i]
                var p=FelPlace()
                p.id=Int32(h.id);p.component=Int32(graph.component[h.road] ?? 0)
                p.district=Int32(h.district);p.capacity=Int32(h.housing)
                p.hoursCut=Int32(h.hoursCut)
                p.jobs=Int32(h.jobs);p.staff=Int32(clamp(h.workers,0,h.jobs))
                p.target=Int32(clamp(h.residents,0,h.housing))
                if h.wing?.unit == .residenceHall {p.capacity=p.target}
                if advance,!landings.isEmpty,let lease=landings[h.id] {
                    p.airGate=Int32(lease.terminal);p.airSeats=Int32(lease.count)
                }
                if advance,let grant=h.tenancy {
                    p.sponsored=Int32(clamping:grant.sponsored)
                    p.grant=Int32(clamping:grant.incentive)
                }
                p.category=Int32(h.kind.category);p.service=h.kind == .post || h.kind == .postHub ? 2:h.kind.category==3 ? 1:0
                p.skill=Int32(h.skill);p.spaces=Int32(h.spaces);p.road=Int32(h.road);p.zone=Int32(RegionalGrid.page(h.center))
                p.streetIndex=Int32(graph.address(h) ?? -1);p.tax=Int32(town.districts[h.district].tax)
                p.taxClass=(tax[0],tax[1],tax[2],tax[3],tax[4])
                if let shares=plans[h.district] {
                    p.healthPersonal=Int32(shares.patient);p.healthWork=Int32(shares.employer)
                    p.healthPublic=Int32(shares.government)
                }
                p.healthClass=h.insuranceClass.rawValue
                let field=resources.local(h.center)
                let landValue=ParcelValue(field,lot:h,catchment:a).index
                p.rent=h.leasePrice(landValue:landValue)
                p.utility=Int32(530+cold*415+(1-h.reliability)*305)
                p.wage=Int32(8300+h.level*325+h.skill*320)
                h.settlement?.schooling?.restore(&p)
                p.nursery=Int32(a.nursery);p.nursery2=Int32(a.nextNursery)
                p.senior=Int32(a.senior);p.senior2=Int32(a.nextSenior)
                p.school=Int32(a.school);p.middle=Int32(a.middle);p.university=Int32(a.college)
                p.school2=Int32(a.nextSchool);p.middle2=Int32(a.nextMiddle);p.university2=Int32(a.nextCollege)
                if h.inService && h.born+3<=town.hour && h.teachingStage != nil {
                    p.places=Int32(h.teachingSeats)
                    p.enrolled=min(p.places,Int32(clamping:h.settlement?.enrolled ?? 0))
                    p.opening=h.born+3==town.hour ? 1:0
                }
                if h.wing != nil {universities.prepare(h,hour:town.hour,place:&p)}
                p.shop=Int32(a.shop);p.leisure=Int32(a.leisure)
                p.welfare=Int32(a.welfare*Float(service)*38);p.shelter=Int32(a.shelter)
                p.x=h.center.x;p.z=h.center.y;p.quality=h.quality
                if let travel=h.workTravel,travel.current(at:town.hour) {p.commute=travel.cost}
                p.care=min(1,a.care*0.74+h.quality*0.26);p.education=a.education
                p.air=field.pollution.x+field.pollution.z*0.16;p.noise=min(1,field.climate.x)
                p.warmth=1-cold*(1-a.heating)*max(0,1-h.reliability*0.75)
                p.transit=town.lines.isEmpty ? 0:a.station
                p.signal=h.delivery?.signal ?? 0
                array[i]=p
            }
            n=count
        }
        if town.cityPolicy.checkBags {
            places+=town.metroWatch().teams.map{$0.workplace(graph,town:town)}
        }
        guard people.step(&tick,&places,&universities.faculties) else{return false}
        if tick.dividends>0 {
            guard tick.dividends<=tick.dividendFund else{return false}
            town.exchange.dividendFund=tick.dividendFund-tick.dividends
        }
        town.recordScreeners(places.dropFirst(count),advance:advance)
        if tick.moveLimit>0 && tick.departures>0 {
            town.departingResidents(people,graph,total:Int(tick.departures))
        }
        census.serial=Int(tick.serial);census.deaths+=Int(tick.deaths)
        census.births+=Int(tick.births);census.departures+=Int(tick.departures);census.arrivals+=Int(tick.arrivals)
        census.dates=town.day;census.skilled=Int(tick.skilled);census.sick=Int(tick.sick)
        if advance || census.settlement==nil {census.settlement=Accounts(tick)}
        town.employed=Int(tick.employed);town.workingAge=Int(tick.workingAge)
        var schoolReport=SchoolCensus()
        var premium=Array(repeating:HealthPremium(),count:town.districts.count),payrollCost:Int64=0
        for i in 0..<count {
            let p=places[i]
            schoolReport.count(p,stage:p.places>0 ? town.lots[i].teachingStage:nil)
            town.lots[i].workers=Int(p.filled);town.lots[i].residents=Int(p.residents)
            if advance {
                town.lots[i].settlement=PlaceLedger(p)
                if p.members>0 {premium[town.lots[i].district].collect(p)}
                if p.companyPaid>0 {
                    payrollCost+=p.companyPaid
                    if !town.lots[i].trading {town.lots[i].cash-=p.companyPaid}
                }
                if p.residents==0 {town.lots[i].pulse=nil}
                else if p.voices>0 {
                    let sample=V3(Float(p.purchasing),Float(p.morale),Float(p.wellness))/Float(1000*p.voices)
                    let share=min(1,Float(p.voices)/Float(max(1,p.residents)))
                    town.lots[i].pulse=ResidentPulse(prior:town.lots[i].pulse?.mean,sample:sample,fraction:share)
                }
            }
        }
        if advance {
            guard universities.settle(&town,places:places,cycle:tick,book:&book) else{return false}
            guard premium.reduce(Int64.zero,{$0+$1.resident})==tick.healthPremium,
                  premium.reduce(Int64.zero,{$0+$1.employer})==payrollCost else{return false}
            if town.healthFund==nil {town.healthFund=MedicalLedger()}
            town.healthFund?.contribute(premium,hour:town.hour)
        }
        if advance || town.schoolReport==nil {town.schoolReport=schoolReport}
        if town.population != people.count {
            if insideTick {town.population=people.count}else{town.reconcile()}
        }
        return census.net==people.count && town.population==people.count && census.settlement?.residual==0
    }
}
