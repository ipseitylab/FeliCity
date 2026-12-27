import Foundation
import Testing
import Metal
import ImageIO
import simd
import enum FelicityContracts.Archive
@testable import Felicity

struct DetailingTests {
    @Test func copiesIncludePlantEquipmentAndUseCampusConstructionPrices() {
        let asset = BuildingAsset(.works, .district)
        var factory = asset.makeLot()
        #expect(factory.duplicationCost == asset.price)
        let equipment = WorksProcess(line: .electricLine, units: [.waterLoop])
        factory.equipment = equipment
        #expect(factory.duplicationCost == asset.price + equipment.investment)

        let unit = CampusUnit.residenceHall
        var dormitory = unit.asset.makeLot()
        dormitory.wing = CampusWing(campus: 1, unit: unit)
        #expect(dormitory.duplicationCost == unit.price)
    }

    @Test @MainActor func duplicatingACourtKeepsAllBlocksButStartsWithNewAccounts() async throws {
        let studio = try Studio(#require(MTLCreateSystemDefaultDevice()), initial: .newCity)
        var city = City(land: flatLab(), plan: Plan())
        let asset = BuildingAsset(.apartment, .district)
        var original = asset.makeLot(road: 0)
        original.pattern = .housingCourt
        original.cash = 912_345
        original.stock = [.grain: 34]
        city.town.lots = [original]
        city.town.nextID = 2
        city.town.exchange.accountEdit(prior: [], now: [original])
        try studio.changeCity(city)
        studio.groupIDs = [1]
        studio.focusPoint = original.center
        studio.shift = 80
        studio.moveBuildings(copy: true)
        try await waitForEdits(studio)
        try #require(studio.city.town.lots.count == 2)
        let copy = studio.city.town.lots[1]
        #expect(copy.id == 2 && copy.center == [80, 0] && copy.blockCount == 3)
        #expect(copy.footprint == original.footprint && copy.housing == original.housing)
        #expect(copy.duplicationCost == HousingCourt(edition: .district).construction(asset.price))
        #expect(copy.stock.isEmpty && copy.cash == asset.makeLot().cash)
        try studio.city.town.validate()
        studio.city.town.nextID = 999_999_999
        studio.shift = 80
        studio.moveBuildings(copy: true)
        try await waitForEdits(studio)
        #expect(studio.message == "capacity" && studio.city.town.lots.count == 2)
    }

    @Test func regularAndJitteredArrays()throws {
        var options=DetailingOptions()
        options.layout = .detailLine;options.spacing=5;options.extent=30
        let base=ObjectSite(kind:.lamp,point:[150,20],yaw:.pi/2)
        let line=try options.array(base,day:0,seed:0)
        #expect(line.count==7)
        #expect(distance(line.last!.point,[150,50])<0.0001)
        options.layout = .detailArc;options.sweep=180
        let arc=try options.array(base,day:1,seed:0)
        #expect(arc.count==19 && arc.first!.point==base.point)
        #expect(arc.allSatisfy{abs(distance($0.point,[120,20])-30)<0.001})
        options.layout = .detailRing
        let ring=try options.array(base,day:0,seed:22)
        #expect(ring.count==38 && Set(ring.map(\.point)).count==38)
        let chord=distance(ring[0].point,ring[1].point)
        #expect(abs(distance(ring[0].point,ring.last!.point)-chord)<0.001)
        options.jitter=60
        let scattered=try options.array(base,day:0,seed:22)
        #expect(scattered != ring)
        #expect(try scattered==options.array(base,day:0,seed:22))
    }
    @Test func cultivationAndStorage()throws {
        let device=try #require(MTLCreateSystemDefaultDevice())
        let canopy=try CanopyFrame(device)
        var options=DetailingOptions()
        options.evergreens=40;options.treeDensity=110;options.treeAge=0
        let trees=options.forest(around:.zero,radius:160,scale:4,day:20,seed:123)
        let pines=trees.filter{$0.planting?.evergreen==true}
        #expect((320...390).contains(pines.count))
        #expect(trees.allSatisfy{$0.valid && length($0.point)<=160})
        var pine=try #require(pines[0].planting)
        #expect(pine.growth(on:20,exposure:0).y<pine.growth(on:4000,exposure:0).y)
        #expect(pine.growth(on:20,exposure:1).z>0)
        pine.locked=true;pine.immune=true
        #expect(pine.growth(on:20,exposure:1)==pine.growth(on:4000,exposure:0))
        var city=try City.start(sample:false)
        city.decor.sites=[ObjectSite(kind:.lamp,point:.zero),ObjectSite(kind:.stone,point:.zero)]+trees
        canopy.update(city,revision:11)
        #expect(Int(canopy.count)==trees.count+1)
        let data=canopy.buffer.contents().assumingMemoryBound(to:V4.self)
        #expect(data[0]==V4(0,1,0,0) && data[1].x==(trees[0].planting?.evergreen==true ? 1:2))
        let archive=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
        defer{try? FileManager.default.removeItem(at:archive)}
        try WorldFile.write(city,to:archive)
        let loaded=try WorldFile.read(archive)
        #expect(loaded.decor.sites==city.decor.sites)
        city.decor.sites=(0..<Scenery.siteLimit).map{i in
            ObjectSite(kind:.tree,point:[Float(i),Float(-i)],height:hashF(i),yaw:hashF(i*31),size:3+hashF(i*137),planting:options.plant(i,day:i))
        }
        #expect(try PropertyListEncoder().encode(city.decor).count<=Archive.maximumPart)
    }
    @Test func transformAndBlueprint()throws {
        var city=try City.start(sample:false)
        let trees=DetailingOptions().forest(around:[-210,58],radius:23,scale:1,day:0,seed:10)
        let sites=trees+[ObjectSite(kind:.lamp,point:[-225,58],height:0.25,yaw:0.25,size:7,color:0xf1a655)]
        let pivot=V2(-220,58)
        let drawing=try Drawing.capture(sites,at:pivot,day:69,id:"terrace")
        let loaded=try Drawing.load(JSONEncoder().encode(drawing))
        let pasted=loaded.run(at:pivot,angle:0,day:270)
        #expect(pasted.last==sites.last)
        #expect(pasted[0].planting?.age(on:270)==trees[0].planting?.age(on:69))
        let mirrored=loaded.run(at:pivot,angle:0,day:270,mirror:true)
        #expect(mirrored.last?.point==V2(-215,58))
        #expect(throws:(any Error).self){try Drawing.capture([ObjectSite(kind:.customModel,point:pivot)],at:pivot,day:0,id:"m")}
        let t=DetailTransform(pivot:pivot,translation:[10,0],yaw:.pi/2,rise:1,mirror:true,alignment:.detailPlane,tint:0x6b7b8d)
        let moved=t.transformed(sites,land:city.land)
        #expect(distance(moved.last!.point,[-210,63])<0.0001)
        #expect(moved.last?.color==0x6b7b8d)
        let heights=moved.map{$0.height+city.land.h($0.point)}
        #expect(heights.max()!-heights.min()!<0.00001)
        var history=History();city.decor.sites=sites
        try history.push(Edit(sites,moved))
        city.decor.sites=moved
        #expect(history.move(&city,undo:true) && city.decor.sites==sites)
        #expect(history.move(&city,undo:false) && city.decor.sites==moved)
    }
    @Test func transitAndTopographicMap()throws {
        var city=try City.start(sample:false)
        let line=Line(id:1,mode:.bus,stops:[[6040,-2080],[6200,-2130],[6290,-2150]],paint:0x1267ac,express:true)
        city.town.lines=[line,Line(id:2,mode:.train,stops:[[6040,-2080],[6340,-2400]],paint:0x148555),
                         Line(id:3,mode:.train,stops:[[10000,4000],[11000,4100]],paint:0xaa4411,enabled:false)]
        let survey=MapSurveyExport(city,style:.mapTransit,wholeMap:false)
        #expect(survey.size<1024 && survey.origin.x>5000)
        let svg=survey.svg()
        #expect(svg.contains("#1267ac") && svg.contains("#148555") && !svg.contains("#aa4411"))
        #expect(svg.components(separatedBy:"<circle").count==4)
        let png=try survey.png()
        let source=try #require(CGImageSourceCreateWithData(png as CFData,nil))
        let image=try #require(CGImageSourceCreateImageAtIndex(source,0,nil))
        #expect(image.width==4096 && image.height==4096)
        #expect(MapSurveyExport(city,style:.mapTopography,wholeMap:true).size==WorldScale.side)
        #expect(throws:(any Error).self){try survey.png(side:16384)}
    }
    @Test @MainActor func workshopUndo()async throws {
        let studio=try Studio(#require(MTLCreateSystemDefaultDevice()))
        studio.changeTool(.workshop)
        studio.chooseDetailTool(.placeModel)
        studio.detail = .lamp
        studio.detailing.layout = .detailLine
        studio.detailing.extent=30;studio.detailing.spacing=6
        let p=V2(-154,101)
        studio.workClick(p)
        try await studio.waitForEdits()
        #expect(studio.city.decor.sites.count==6)
        studio.chooseDetailTool(.editDetails)
        studio.detailing.pick = .detailMarquee
        studio.workClick(p-1);studio.workClick(p+[13,1])
        #expect(studio.selectedDetails.count==3)
        studio.rise=1.5;studio.depth=8
        studio.moveDetails(copy:true);try await studio.waitForEdits()
        #expect(studio.city.decor.sites.count==9 && studio.city.decor.sites.last?.height==1.5)
        studio.chooseDetailTool(.removeDetail)
        studio.detailing.filter = .tree
        studio.radius=90;studio.workClick(p)
        #expect(studio.city.decor.sites.count==9)
        studio.detailing.filter = .lamp
        studio.workClick(p);try await studio.waitForEdits()
        #expect(studio.city.decor.sites.isEmpty)
        studio.move(true);try await studio.waitForEdits()
        #expect(studio.city.decor.sites.count==9)
    }
}

struct ManualPlacementTests {
    @Test func changingLayoutAfterSelectingAnOfficeStillProducesASavableCourt() throws {
        let asset = BuildingAsset(.apartment, .district)
        var permit = ManualPlacement(asset)
        permit.select(.office)
        permit.level = 3
        var lot = asset.makeLot(road: 0)
        lot.pattern = .housingCourt
        permit.apply(&lot)
        #expect(lot.kind == .apartment && lot.blockCount == 3 && lot.level == 3)
        var city = City(land: flatLab(), plan: Plan())
        city.town.lots = [lot]
        city.town.nextID = 2
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
        defer { try? FileManager.default.removeItem(at: url) }
        try WorldFile.write(city, to: url)
        #expect(try WorldFile.read(url).town.lots.first?.compound == lot.compound)
    }

    @Test func manualOccupancy()throws {
        let asset=BuildingAsset(.cottage,.district)
        var lot=asset.makeLot(at:[-150,-30])
        var permit=ManualPlacement(asset)
        permit.select(.office)
        permit.overrideResidents=true;permit.homes=195
        permit.overrideJobs=true;permit.workplaces=27
        permit.lock=true;permit.level=4;permit.protect=true
        permit.apply(&lot)
        #expect(lot.kind == .office && lot.appearance==asset && lot.footprint==asset.footprint)
        #expect(lot.level==4 && lot.customization?.levelLock==true && lot.customization?.protectedLease==true)
        #expect(lot.standardHomes==195 && lot.fixedJobs==27)
        var city=City(land:flatLab(),plan:Plan())
        city.town.lots=[lot];city.town.nextID=2;city.town.clearance=ClearancePolicy(ruins:true,vacancy:true)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        let state=try WorldFile.read(url)
        let read=try #require(state.town.lots.first)
        #expect(read.customization==lot.customization && read.appearance==asset && state.town.clearance==city.town.clearance)
    }
    @Test func clearsOnlyUnoccupiedSites()throws {
        var town=Town()
        town.hour=191
        let homes=BuildingAsset(.apartment,.district)
        var ruined=homes.makeLot();ruined.damaged=true;ruined.stock=[.grain:17]
        var neglected=homes.makeLot(id:2);neglected.marketOutlook=LeaseOutlook(stable:0,hardship:171)
        var shop=BuildingAsset(.retail,.local).makeLot(id:3);shop.enterprise=Enterprise(insolventSince:120)
        var occupied=ruined;occupied.id=4;occupied.residents=7
        var protected=ruined;protected.id=5;protected.customization=PropertyRules(protectedLease:true)
        var school=BuildingAsset(.school,.district).makeLot(id:6);school.damaged=true
        town.lots=[ruined,neglected,shop,occupied,protected,school]
        town.exchange.accountEdit(prior:[],now:town.lots)
        town.setbacks=[2,5];town.clearance=ClearancePolicy(ruins:true,vacancy:true)
        let before=town.clearAbandoned()
        #expect(before==0)
        town.hour=192
        let count=town.clearAbandoned()
        #expect(count==3 && town.lots.map(\.id)==[4,5,6])
        #expect(town.clearance?.lastCount==3 && town.setbacks==[5])
        #expect(town.exchange.stock(town.lots)==town.exchange.balance)
    }
    @Test func clearanceInClock()throws {
        var city=City(land:flatLab(),plan:Plan())
        try city.plan.make(.straight,[[-100,0],[100,0]],Section(),city.land)
        let net=try Network(city.plan)
        let graph=StreetGraph(city.plan,net)
        var ruined=BuildingAsset(.office,.local).makeLot(at:[-38,23])
        ruined.damaged=true;ruined.stock=[.timber:9]
        city.town.hour=23;city.town.lots=[ruined];city.town.nextID=2
        city.town.exchange.accountEdit(prior:[],now:[ruined])
        city.town.clearance=ClearancePolicy(ruins:true)
        #expect(city.reconcilePeople(graph)==true)
        let report=try city.advanceClock(graph,network:net)
        #expect(report.rebuild && city.town.lots.isEmpty)
        #expect(city.town.clearance?.lastCount==1)
        #expect(city.town.exchange.stock(city.town.lots)==city.town.exchange.balance)
    }
}

extension ManualPlacementTests {
    @Test func searchAndInstanceTint()throws {
        let words=try Words(),model=BuildingAsset(.cottage,.district)
        #expect(CatalogueQuery("22 × 23 #homes").matches(model,words:words))
        #expect(!CatalogueQuery("22x23 #homes glass").matches(model,words:words))
        #expect(!CatalogueQuery("22x23 #homes heritage").matches(model,words:words))
        var lot=model.makeLot()
        lot.tint=0xb47549
        var stock=Neighborhood()
        let form=stock.library.model(BuildingForm(model))
        let site=LibrarySite(lot,3,height:form.height,spans:form.spans)
        stock.library.place(site,tint:lot.tint)
        let buffers=try UrbanBuffers(#require(MTLCreateSystemDefaultDevice()),stock)
        let gpu=buffers.sites.contents().assumingMemoryBound(to:LibrarySite.self)
        #expect(buffers.siteCount>0 && MemoryLayout<LibrarySite>.stride==48)
        for i in 0..<buffers.siteCount {
            let v=gpu[i].spans
            #expect((v.y>>24)==0xb4 && (v.z>>24)==0x75 && (v.w>>24)==0x49)
            #expect((v.w&0x00ffffff)<=1920)
        }
    }
}
