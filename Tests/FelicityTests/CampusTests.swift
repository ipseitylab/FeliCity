import Foundation
import Testing
import simd
import FelicityContracts
@testable import Felicity

@Suite(.serialized) struct CampusTests {
    func site()throws->(City,Network,StreetGraph) {
        var c=City(land:flatLab(),plan:Plan(),town:Town(sandbox:true))
        try c.plan.make(.straight,[[-800,0],[800,0]],Section.preset(.street),c.land)
        let net=try Network(c.plan,land:c.land)
        let area=Boundary(ring:[[-390,-10],[270,-10],[270,270],[-390,270]])
        _=try c.town.reserveCampus(.medicalPark,area,land:c.land)
        return (c,net,StreetGraph(c.plan,net))
    }
    @Test func actualClinicAndGarage()throws {
        var (c,n,g)=try site()
        func propose(_ p:V2,_ u:CampusUnit)->BuildingProposal {
            let survey=CampusSurvey(town:c.town,land:c.land,net:n,streets:g,
                                    parcels:ParcelIndex(c.town.lots),group:c.town.estates[0])
            return survey.propose(p,CampusPlacement(unit:u,clinic:.cardiology),district:1)
        }
        try c.town.addWing(propose([0,24],.outpatientHall))
        try c.town.addWing(propose([93,23],.bedTower))
        let garage=propose([0,97],.motorCourt)
        #expect(garage.issue==nil)
        try c.town.addWing(garage)
        #expect(propose([0,97],.bedTower).issue=="plotOccupied")
        #expect(propose([504,12],.urgentCentre).issue=="outsideCampus")
        c.town.hour+=4;c.town.connect(g)
        let lot=c.town.lots[2]
        let path=try #require(lot.wing?.approach)
        #expect(path.count>5 && path.metres>63)
        #expect(!path.intersects(Plot(c.town.lots[0])))
        let drive=try #require(PropertyDrive(lot,along:g,land:c.land))
        let at=try #require(g.address(lot))
        #expect(distance(path[0].plane,g.nodes[at].xyz.plane)<16)
        let curb=g.nodes[at].xyz
        var trip=Journey(points:[curb-[25,0,0],curb],roads:[lot.road],seconds:3,segments:[lot.road,lot.road],
                         guide:Itinerary(user:.privateCar,distance:25))
        trip.enter(drive,slot:7)
        try trip.guide?.validate()
        #expect(distance(trip.points.last!,drive.berth(7).position)<0.005)
        #expect(!trip.points.contains{Plot(c.town.lots[0]).contains($0.plane)})
        #expect(trip.points.count>=path.count)
        let before=c.town.rapid
        let w=try BuiltWorld(c)
        #expect(w.geometry.cache.estates.accessOnly(path[3].plane,0.2))
        try c.town.validateCampuses()
        #expect(before==c.town.rapid)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(c,to:url)
        let loaded=try WorldFile.read(url)
        #expect(loaded.town.campuses==c.town.campuses)
        #expect(loaded.town.lots[2].wing==lot.wing)
    }
    @Test func clinicalReceiptsAndExpertise()throws {
        var (c,n,g)=try site()
        for (p,u) in [(V2(-120,23),CampusUnit.specialistClinic),(V2(-50,23),.bedTower),(V2(28,23),.diagnosticLab)] {
            let survey=CampusSurvey(town:c.town,land:c.land,net:n,streets:g,parcels:ParcelIndex(c.town.lots),group:c.town.estates[0])
            try c.town.addWing(survey.propose(p,CampusPlacement(unit:u,clinic:.cardiology),district:2))
        }
        var people:Population=[Resident(1,4,0,37*365,200000,2,29,1)]
        for k in c.town.lots.indices {
            c.town.lots[k].workers=c.town.lots[k].jobs;c.town.lots[k].reliability=1
        }
        var hospital=HealthSystem(),journal=CivicJournal()
        let provider=c.town.lots[0]
        hospital.teams[.cardiology]=MedicalTeam(expertUntil:120,requestedRate:200)
        hospital.update(c.town.lots,at:10,people:&people,book:&journal)
        let opening=people[0].savings
        let first=try #require(hospital.treat(1,at:provider,policy:.universalCare,people:&people,hour:11,urgent:true))
        #expect(first.valid && first.patient==0 && first.subsidy==first.amount)
        #expect(people[0].savings==opening && people[0].fitness>29)
        #expect(first.admitted && hospital.admissions.count==1 && hospital.beds==228)
        #expect(people.stayUntil(1)==hospital.admissions.first?.discharge)
        let second=try #require(hospital.treat(1,at:provider,policy:.publicInsurance,people:&people,hour:12,urgent:false))
        // With no employer there is no firm-funded entitlement.
        #expect(second.valid && second.subsidy==second.amount*40/100)
        #expect(second.contract?.subscriber == .individual && second.municipalPayment==0)
        let third=try #require(hospital.treat(1,at:provider,policy:.marketCare,people:&people,hour:13,urgent:false))
        #expect(third.valid && third.subsidy==0 && third.patient==third.amount)
        #expect(opening-people[0].savings==second.patient+third.patient)
        #expect(journal.extra==HealthSystem.expertHourly*24)
        let early=try #require(hospital.teams[.cardiology])
        #expect(early.stars==1 && early.price(.cardiology)==Specialty.cardiology.tariff)
        for h in 11...77 {hospital.update(c.town.lots,at:h,people:&people,book:&journal)}
        #expect(hospital.admissions.isEmpty && hospital.teams[.cardiology]!.stars>=2)
        #expect(hospital.teams[.cardiology]!.price(.cardiology)>Specialty.cardiology.tariff)
        let delta=OrdinanceEdit.medicine(nil,nil,.marketCare),override=OrdinanceEdit.medicine(2,nil,.universalCare)
        delta.apply(to:&c.town);override.apply(to:&c.town)
        #expect(c.town.healthTerms(2) == .universalCare && c.town.healthTerms(1) == .marketCare)
        override.apply(to:&c.town,reverse:true);delta.apply(to:&c.town,reverse:true)
        #expect(c.town.healthTerms(2) == .publicInsurance && c.town.council==nil)
    }
    @Test func airsideConnectedOperations()throws {
        let land=flatLab()
        let net=try Network(Plan(),land:land),area=Boundary(ring:[[-985,-535],[985,-535],[985,440],[-985,440]])
        var a=Airfield()
        let defs:[(AirsideKind,V2,V2)]=[
            (.runwayStrip,[-935,-400],[935,-400]),(.contactStand,[0,-160],[0,-94]),
            (.taxiStrip,[-864,-160],[770,-160]),(.taxiStrip,[-864,-160],[-864,-400]),
            (.freightStand,[245,-160],[245,-80])]
        for (j,d) in defs.enumerated(){
            try a.pave(a.design(d.0,from:d.1,to:d.2,in:area,land:land,net:net,lots:[],rail:Railway()))
            if j<3 {#expect(a.board.isEmpty)}
        }
        #expect(a.board.count==2 && a.valid(in:area))
        try a.createRoute(.passengerJet,localName:"Orchid")
        let line=try #require(a.carriers.first)
        #expect(a.issue(line)=="needTower")
        a.tower=true;a.hangar=true;a.passenger=4
        #expect(a.issue(line)==nil)
        let sortie=try #require(a.safeDeparture(line,at:100))
        #expect(sortie.valid && sortie.ground.links==[2,3,4,1])
        a.aircraft.append(sortie)
        #expect(a.safeDeparture(line,at:101)==nil)
        #expect(throws:(any Error).self){try a.lift(4)}
        #expect(sortie.position(at:100) != nil && sortie.position(at:Double(sortie.length)+101)==nil)
        let peak=try #require(sortie.points.map(\.y).max())
        #expect(peak>280)
        let arrival=sortie.began+Double(sortie.length)
        let docked=try #require(sortie.position(at:arrival))
        #expect(distance(docked.origin,sortie.points[0])<0.001 && docked.speed<0.01)
        let window=Double(sortie.times[sortie.pushed+1])
        var previous=try #require(sortie.position(at:arrival-window))
        for i in 1...100 {
            let current=try #require(sortie.position(at:arrival-window*(1-Double(i)/100)))
            #expect(dot(previous.dir,current.dir)>0.94)
            #expect(dot((current.origin-previous.origin).plane,current.dir) >= -0.0001)
            previous=current
        }
        a.aircraft=[];try a.lift(4)
        #expect(a.board.isEmpty && a.issue(line)=="needTaxiway")
    }
}
extension CampusTests {
    @Test func fieldTripsBookingsAndAnnualReport()throws {
        var city=try CampusInspection.build()
        try CampusInspection.advance(&city,hours:34)
        let estates=city.town.estates
        let medical=try #require(estates.first{$0.kind == .medicalPark}?.medicine)
        #expect(medical.teams.values.reduce(0){$0+$1.consultations}>0)
        #expect(medical.latest?.valid==true)
        for kind in [Use.school,.middleSchool] {
            let school=try #require(city.town.lots.first{$0.kind == kind && $0.edition == .regional})
            #expect(school.wing==nil)
            let enrolled=try #require(school.settlement?.enrolled)
            #expect(enrolled>0 && enrolled<=school.teachingSeats)
        }
        let campus=try #require(estates.first{$0.kind == .universityPark})
        var program=try #require(campus.college)
        #expect(program.enrolled>0 && program.exchange>0 && program.beds>0)
        var book=CivicJournal()
        var members=city.town.members(campus.id)
        for k in members.indices {
            let current=members[k]
            members[k].workers=current.jobs
            if current.wing?.unit.seats ?? 0 > 0 {members[k].settlement?.enrolled=60}
        }
        // This fixture drives faculty operations without a resident clock.
        // Supply a registrar's return and verify that only the certified
        // candidates are counted, regardless of total student headcount.
        let previous = program.graduates
        for hour in city.town.hour+1...campus.founded+AcademicYear.hours {
            let offer = UniversityOffer(program, active:members)
            var round = UniversityRound(seats:offer.staffedSeats)
            if hour == campus.founded + AcademicYear.hours - 2 {
                round.admissions = true
                round.registrations[.taughtMaster] = DegreeRoll(graduates:13)
            }
            _ = program.update(offer,campus.kind,id:campus.id,founded:campus.founded,hour:hour,
                               round:round,housing:UniversityHousing(),book:&book)
        }
        #expect(program.lastClass==13 && program.graduates==previous+13)
        #expect(program.valid && program.cycle==2 && program.lastClass>0 && program.level>1)
        #expect(program.works>0 && !program.catalogue.isEmpty && program.athletics.tournaments==4)
        #expect(program.programs[.computing]?.publications ?? 0 > 0)
        let airport=try #require(estates.first{$0.kind == .airPortCity})
        let serving=city.town.members(airport.id)
        var hub=try #require(airport.flights)
        #expect(serving.allSatisfy{$0.reliability>0.1} && hub.ready && hub.movements>0)
        let prior=try #require(hub.aircraft.first)
        let inUse=prior.ground.strip
        var before=airport
        before.flights?.pavements.removeAll{$0.id==inUse}
        let change=EstateChange(old:before,new:airport)
        #expect(change.removesLivePavement(in:city.town,reverse:true))
        #expect(!change.removesLivePavement(in:city.town,reverse:false))
        #expect(!before.valid)
        for _ in 0..<3 {
            let aircraft=try #require(hub.aircraft.first)
            let end=aircraft.began+Double(aircraft.length)+15
            city.town.hour+=420
            hub.operate(serving,town:city.town,at:end,book:&book)
            #expect(hub.valid(in:airport.area))
            #expect(hub.aircraft.count==1)
        }
        #expect(hub.carriers.allSatisfy{$0.departed>0} && hub.freight>0 && hub.passengers>0)
    }
    @Test func changingDepartmentKeepsLiveAccounts()throws {
        var (city,n,g)=try site()
        let survey=CampusSurvey(town:city.town,land:city.land,net:n,streets:g,parcels:ParcelIndex(city.town.lots),group:city.town.estates[0])
        try city.town.addWing(survey.propose([0,24],CampusPlacement(unit:.specialistClinic,clinic:.cardiology),district:0))
        let lot=city.town.lots[0]
        let initial=try #require(lot.wing)
        var final=initial;final.clinic = .oncology
        let delta=WingAssignment(lot:lot.id,before:initial,after:final)
        delta.apply(to:&city.town,reverse:false)
        #expect(city.town.lots[0].wing?.clinic == .oncology)
        city.town.lots[0].cash+=4300
        city.town.lots[0].workers=21
        delta.apply(to:&city.town,reverse:true)
        #expect(city.town.lots[0].wing?.clinic == .cardiology)
        #expect(city.town.lots[0].workers==21 && city.town.lots[0].cash==lot.cash+4300)
    }
}
extension CampusTests {
    @Test func onSiteVisitSurvivesReloadAndSuppressesTheNightlyTrip()throws {
        var (c,n,g)=try site()
        let survey=CampusSurvey(town:c.town,land:c.land,net:n,streets:g,parcels:ParcelIndex(c.town.lots),group:c.town.estates[0])
        try c.town.addWing(survey.propose([0,24],CampusPlacement(unit:.specialistClinic,clinic:.cardiology),district:0))
        try c.town.zone([220,-18],as:.apartment,in:0,net:n,streets:g,land:c.land,instant:true,edition:.district)
        c.town.lots[1].residents=18;c.town.reconcile()
        c.town.hour=22
        let initial=c.reconcilePeople(g)
        #expect(initial)
        let l=c.town.lots[0]
        let p=try #require(c.people.member(c.town.lots[1].id))
        let actor=p.number
        c.people.arrive(actor,at:l.id,day:0)
        let first=c.people.stay(actor,until:26)
        let shorter=c.people.stay(actor,until:23)
        #expect(first && shorter)
        #expect(c.people.stayUntil(actor)==26)
        let denied=c.people.returnTrip(actor,from:l.id,at:23)
        #expect(!denied)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(c,to:url)
        c=try WorldFile.read(url)
        for h in 23...26 {
            c.town.hour=h
            let balanced=c.reconcilePeople(g,advance:true)
            #expect(balanced)
            #expect(c.people.stayUntil(actor)==26)
            #expect(c.people.card(actor)?.location==Int32(l.id))
        }
        let count=c.people.visits
        let released=c.people.returnTrip(actor,from:l.id,at:26)
        #expect(released)
        #expect(c.people.visits==count+1 && c.people.stayUntil(actor)==nil)
        let again=c.people.returnTrip(actor,from:l.id,at:26)
        #expect(!again)
        c.people.arrive(actor,at:p.home,day:1,status:2)
        let inTransit=c.people.stay(actor,until:30)
        #expect(!inTransit)
    }
}
extension CampusTests {
    @Test func bundledCitiesReopenWithRoutesAndReservations()throws {
        for item in PlayableCity.allCases {
            var city=try item.read()
            let graph=StreetGraph(city.plan,try Network(city.plan,land:city.land))
            city.town.connect(graph)
            let success=city.reconcilePeople(graph)
            #expect(success && city.people.validReservations,"\(item.rawValue)")
            #expect(city.rig.marks.count==item.views.count)
            switch item {
            case .southbank:
                #expect(city.town.cycling?.valid==true && (city.town.cycling?.bays.count ?? 0)>=4)
                #expect(city.town.lots.filter{$0.kind.daySchool && $0.wing==nil && graph.address($0) != nil}.count==4)
                #expect(city.town.schoolReport?.adults ?? 0>0)
            case .skyport:
                let field=try #require(city.town.estates.last?.flights)
                #expect(field.ready && field.carriers.map(\.type)==AviationInspection.equipment)
                #expect(field.movements>0 && field.longest>=3599)
                let towers=city.town.lots.filter{$0.kind == .telecom}
                #expect(Set(towers.map{$0.engineer.phone})==Set(ExchangeNode.stations))
                #expect(towers.contains{($0.transmitter?.clients ?? 0)>0})
            case .interchange:
                #expect(city.plan.roads.filter{$0.connector?.bend != nil}.count==8)
                #expect(city.plan.roads.filter{$0.connector?.bend?.form == .skyRamp}.count==4)
                #expect(city.traffic.running.filter{$0.highway==nil}.count==64)
                #expect(city.traffic.running.contains{$0.highway?.through==true})
            case .expressway:
                #expect(city.plan.roads.compactMap(\.connector).count==4)
                #expect(city.plan.roads.first?.openings?.count==1)
                #expect(city.traffic.running.count>0)
            case .turnout:
                #expect(city.town.environment.fires?.sites.isEmpty==false)
                #expect(city.traffic.running.contains{$0.model == .ladderTruck && ($0.driver?.dwell ?? 0)>0})
            case .academy:
                #expect(city.town.estates.count==3)
                #expect(city.town.lots.filter{$0.wing != nil}.count==31)
                #expect(city.town.estates[2].flights?.ready==true)
            case .station:
                #expect(city.town.rapid.stations.count==12)
            case .parking:
                let parking=city.traffic.running.filter{$0.highway==nil}
                #expect(parking.count==2)
                for v in parking {
                    let driver=try #require(v.driver)
                    let rider=try #require(driver.passengerID)
                    let spot=try #require(driver.parking)
                    #expect(city.people.card(rider)?.parked==Int64(spot.key))
                }
            case .harbor:
                let h=city.town.waterfront
                #expect(h.parts.contains{$0.kind == .oceanTerminal} && h.services.filter{$0.hull == .oceanCarrier}.count==7)
                try city.town.validatePortLinks()
            case .signals:
                #expect(city.traffic.running.first?.driver?.stageStop != nil)
            case .junction,.turbine,.busway,.skyBRT,.courts,.street,.hubAirport,.diamond:
                #expect(city.workshop==item)
                let original=city.town.hour
                _=try city.advanceClock(graph)
                #expect(city.town.hour==original+1)
                try city.town.validateBoardings()
            }
        }
    }
}
