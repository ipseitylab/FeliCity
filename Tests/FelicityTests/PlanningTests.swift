import Testing
import simd
import Foundation
import FelicityContracts
@testable import Felicity

@Suite(.serialized)
struct PlanningTests {
    @Test func occupiedZonedHousingExpandsWithEducationAndLandValue() throws {
        let lab=try MotorLab([.apartment,.school,.park])
        var town=lab.city.town
        town.lots[0].born=0
        town.lots[0].areaID=1
        let shape=Boundary(ring:[[-510,-90],[-110,-90],[-110,90],[-510,90]])
        town.areas=[PlanningArea(id:1,outline:shape,district:0,base:.apartment,edition:.district)]
        let original=town.lots[0]
        let week=7*24
        #expect(!original.readyToExpand(week,cover:Catchment(),value:1))
        var educated=Catchment()
        educated.education=1
        #expect(!original.readyToExpand(week,cover:educated,value:0.2))
        #expect(!original.readyToExpand(week-1,cover:educated,value:1))
        var book=CivicJournal()
        town.hour=week
        town.areas?[0].growth=false
        town.advanceSpecialties(lab.graph,&book)
        #expect(!book.newStructures && town.lots[0].level==1)
        town.areas?[0].growth=true
        town.lots[0].customization=PropertyRules(levelLock:true)
        town.advanceSpecialties(lab.graph,&book)
        #expect(!book.newStructures && town.lots[0].level==1)
        town.lots[0].customization=nil
        town.advanceSpecialties(lab.graph,&book)
        #expect(book.newStructures && town.lots[0].level==2)
        #expect(town.lots[0].standardHomes>original.standardHomes)
        var high=original
        high.level=5
        #expect(high.standardHomes==79 && high.occupiedFloors==6)
        #expect(high.footprint==original.footprint)
        let before=Exterior(BuildingForm(original,week)),after=Exterior(BuildingForm(high,week))
        #expect(after.height>before.height)
        high.customization=PropertyRules(housing:71,floors:4)
        #expect(high.standardHomes==71 && BuildingForm(high,week).floors==4)
        high.customization=nil
        try high.specialize(.greenHousing,hour:week)
        #expect(!high.canExpandHousing)
    }

    @Test func developmentWaitsForDemandEvenWithSavedCredits() throws {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-510,0],[-110,0]],.preset(.street),land)
        let net=try Network(plan,land:land),graph=StreetGraph(plan,net)
        let shape=Boundary(ring:[[-510,-90],[-110,-90],[-110,90],[-510,90]])
        for balance:Float in [0,2] {
            var town=Town()
            var area=PlanningArea(id:1,outline:shape,district:0,base:.apartment,edition:.local)
            area.credits=balance
            _ = try town.regulate(area,land:land)
            town.exchange.demand=DemandCurve(byUse:[.apartment:0])
            for k in 1...14 {
                town.hour=k*6
                let count=town.developSites(net,graph,land:land)
                #expect(count==0)
            }
            #expect(town.areas?.first?.credits==balance)
            town.exchange.demand=DemandCurve(byUse:[.apartment:1])
            town.hour+=6
            let count=town.developSites(net,graph,land:land)
            #expect(count>0)
        }
    }

    private func place(_ kind:Use,id:Int=1)->Lot{
        Lot(id:id,kind:kind,center:[-268,-10],tangent:[1,0],road:1,index:16,district:0,born:-24)
    }
    @Test func specialistIndustryIsNotSoftware()throws{
        var t=Town()
        t.lots=[place(.works),place(.office,id:2)]
        t.nextID=3;t.xp=8100
        t.lots[0].stock=[.metal:13,.plastic:8]
        t.lots[0].output = .textiles
        let old=t.lots[0]
        #expect(throws:(any Error).self){try t.designate([0],as:.industrialTech)}
        #expect(throws:(any Error).self){try t.research(.techParks)}
        for item in [Research.housingTrust,.campusGrant,.gridTech,.techParks,.digitalEconomy] {try t.research(item)}
        #expect(t.points==1)
        try t.designate([0],as:.industrialTech)
        try t.designate([1],as:.softwareCampus)
        #expect(t.lots[0].kind == .works)
        #expect(t.lots[0].product == .electronics)
        #expect(t.lots[0].product.ingredient==[.metal,.plastic])
        #expect(t.lots[0].stock==old.stock && t.lots[0].skill==4)
        #expect(t.lots[0].jobs>old.jobs && t.lots[0].utilityScale.y>2)
        #expect(t.lots[1].kind == .tech && t.lots[1].product == .software)
        let before=t.lots
        #expect(throws:(any Error).self){try t.designate([0,1],as:.industrialTech)}
        #expect(t.lots==before)
        t.lots[0].workers=t.lots[0].jobs;t.lots[0].reliability=1
        let graph=StreetGraph(Plan(),try Network(Plan()))
        t.exchange.changes=21
        t.exchange.process(&t.lots,graph:graph,hour:11)
        #expect((t.lots[0].stock[.plastic] ?? 0)<8)
        #expect(t.exchange.balance==t.exchange.stock(t.lots))
        try t.designate([0],as:nil)
        #expect(t.lots[0].kind==old.kind && t.lots[0].product == .textiles)
    }
    @Test func specialUseFamiliesStayHoused()throws{
        var t=Town(sandbox:true)
        var a=place(.tower);a.residents=213
        t.lots=[a];t.population=213
        let balance=t.balance
        try t.designate([0],as:.cooperative)
        #expect(t.lots[0].housing>=213 && t.lots[0].residents==213)
        try t.designate([0],as:.greenHousing)
        #expect(t.balance==balance && t.lots[0].kind == .eco && t.lots[0].residents==213)
        try t.designate([0],as:nil)
        #expect(t.lots[0].kind == .tower && t.lots[0].housing==255)
    }
    @Test func zoneGeometryAndUndo()throws {
        let bow=Boundary(ring:[[-10,-10],[20,21],[-10,20],[20,-10]])
        #expect(!bow.valid)
        let site=Boundary(ring:[[-510,-90],[-110,-90],[-110,90],[-300,90],[-300,40],[-510,40]])
        #expect(site.valid && site.contains([-450,15]) && !site.contains([-450,63]) && site.contains([-510,0]))
        var city=try City.start(sample:false);city.town=Town(sandbox:true)
        let area=PlanningArea(id:1,outline:site,district:0,base:.works,specialization:.industrialTech)
        let (before,after)=try city.town.regulate(area,land:city.land)
        var command=Edit(sites:before,after:after,balanceChange:0)
        command.polygons=([],[area])
        var history=History()
        try history.push(command)
        history.move(&city,undo:true)
        #expect(city.town.regions.isEmpty)
        history.move(&city,undo:false)
        #expect(city.town.regions==[area])
        try city.plan.make(.straight,[[-500,0],[-154,0]],.preset(.street),city.land)
        let net=try Network(city.plan,land:city.land)
        let roads=StreetGraph(city.plan,net)
        city.town.hour=24
        let built=city.town.developSites(net,roads,land:city.land)
        #expect(built>0)
        #expect(city.town.lots.allSatisfy{$0.areaID==1 && $0.industry == .industrialTech && site.contains($0.center)})
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        let read=try WorldFile.read(url)
        #expect(read.town.regions==city.town.regions && read.town.lots==city.town.lots)
    }
    @Test func zoneBranchesAndRatings()throws{
        for id in SpecialUse.allCases{
            var lot=place(id.primary.principal)
            try lot.specialize(id,hour:0)
            #expect(lot.license?.valid==true)
            lot.workers=lot.jobs;lot.residents=lot.housing;lot.quality=1;lot.reliability=1
            var firm=Enterprise();firm.skills=1;lot.enterprise=firm
            var a=Catchment()
            a.education=1;a.station=1;a.park=1;a.safety=1
            var level=try #require(lot.license)
            for i in 0..<50 {level.evaluate(lot,a,EcologyCell(),i*24)}
            #expect(level.grade==5)
            lot.reliability=0
            for i in 50..<130 {level.evaluate(lot,a,EcologyCell(),i*24)}
            #expect(level.grade==1)
            #expect(level.valid)
        }
    }
}
