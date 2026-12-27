import Foundation
import Metal
import simd
import Testing
@testable import Felicity

@Suite(.serialized)
struct AdvancedIndustryTests {
    private func street() throws -> (City,Network,StreetGraph) {
        let land=Land(bed:Array(repeating:Float(3),count:Land.count),water:Array(repeating:.zero,count:Land.count))
        var city=City(land:land,plan:Plan(),town:Town(sandbox:true))
        try city.plan.make(.straight,[[-595,0],[595,0]],.preset(.street),land)
        let net=try Network(city.plan,land:land)
        return (city,net,StreetGraph(city.plan,net))
    }
    private func site(_ branch:SpecialUse,_ id:Int,_ product:Product?=nil)throws -> Lot {
        var l=BuildingAsset(branch.primary.principal,.district).makeLot(id:id,at:[Float(id)*21-290,24],road:1,index:5+id,born:0)
        try l.specialize(branch,hour:0)
        if let product {l.output=product}
        l.workers=l.jobs;l.reliability=1;l.quality=1
        return l
    }
    @Test func areasAndServices() throws {
        #expect(Set(ServiceField.allCases.flatMap(\.branches))==Set(LandUse.business.branches+LandUse.commercial.branches))
        #expect(!ServiceField.creativeSector.branches.contains(.policyInstitute))
        #expect(SpecialUse.policyInstitute.individual && SpecialUse.policyInstitute.field == .creativeSector)
        #expect(SpecialUse.mobilePay.field == .knowledgeSector)
        #expect(SpecialUse.gameStudio.field == .creativeSector)
        let words=try Words()
        for key in Product.allCases.map(\.rawValue)+SpecialUse.allCases.map(\.label)+ServiceLayer.allCases.map(\.title) {
            #expect(!words.text(key,true).hasPrefix("[") && !words.text(key,false).hasPrefix("["),"\(key)")
        }
        for branch in SpecialUse.allCases where branch.advancedSector || [.creativeStudio,.modelLab,.chipDesign].contains(branch) {
            var (city,net,g)=try street()
            let outline=Boundary(ring:[[-370,8],[370,8],[370,100],[-370,100]])
            let area=PlanningArea(id:1,outline:outline,district:0,base:branch.primary.principal,specialization:branch,yardLimit:branch.advancedSector ? IndustrialYard(width:87,depth:86):nil)
            _=try city.town.regulate(area,land:city.land)
            for tick in 1...44 {
                city.town.hour=tick*6
                _=city.town.developSites(net,g,land:city.land)
            }
            let lots=city.town.lots
            #expect(!lots.isEmpty && lots.allSatisfy{$0.industry==branch && outline.encloses(Plot($0))})
            let products=Set(lots.map(\.product))
            #expect(products==Set(branch.sector ?? [branch.product(1)!]),"\(branch)")
        }
    }
    @Test func cloudModelsAndDownstream() throws {
        let (_,_,graph)=try street()
        var lots=[Lot]()
        let chain=Product.aiService.supplyStages
        for p in chain {
            let branch=try #require(SpecialUse.allCases.first{b in
                b.sector?.contains(p)==true || (b.primary == .business && b.product(0)==p)
            },"\(p)")
            try lots.append(site(branch,lots.count+1,p))
        }
        var trade=Commerce()
        trade.imports=false
        var seen=Set<Product>(),output=0
        for hour in 1...216 {
            trade.process(&lots,graph:graph,hour:hour)
            seen.formUnion(trade.incoming.map(\.item))
            #expect(trade.balance==trade.stock(lots))
            #expect(trade.posted?.residual==0 && trade.posted?.domesticResidual==0)
            #expect(trade.incoming.allSatisfy{($0.journey==nil)==$0.item.digital})
            output+=lots.last?.enterprise?.manufactured ?? 0
        }
        #expect(output>0)
        for l in lots.suffix(6) {
            #expect(l.enterprise?.solvent==true,"\(l.product) with \(l.cash) in cash and \(l.stock)")
        }
        #expect(seen==Set(chain.dropLast()))
        #expect(trade.imported==0)
        let cloud=try #require(lots.first{$0.industry == .cloudDistrict})
        #expect(cloud.enterprise?.computeHours != nil)
        let model=try #require(lots.first{$0.industry == .modelLab})
        var town=Town();town.lots=lots
        let users=ChainLinks(model,in:town,inbound:false).peers
        #expect(users.contains{$0.product == .aiService} && users.contains{$0.product == .software})
    }
    @Test func paymentsAndPublicProcurement() throws {
        let (_,_,graph)=try street()
        var lots=try [site(.financialCentre,1),site(.internetHub,2),site(.mobilePay,3),site(.bakery,4)]
        lots[3].stock[.flour]=42
        var trade=Commerce();trade.imports=false;trade.changes=42
        var home=BuildingAsset(.tower,.regional).makeLot(id:5,road:1,index:5)
        home.residents=home.housing;lots.append(home)
        for id in 6...9 {home.id=id;lots.append(home)}
        var mobile=false,used=false
        for hour in 1...42 {
            let start=lots[3].stock[.mobileSettlement] ?? 0
            trade.process(&lots,graph:graph,hour:hour)
            mobile=mobile || trade.incoming.contains{$0.item == .mobileSettlement && $0.destination==4}
            if (lots[3].stock[.mobileSettlement] ?? 0)<start {used=true}
            #expect(trade.balance==trade.stock(lots))
        }
        #expect(mobile && used)
        var town=Town()
        town.hour=25
        var clinic=BuildingAsset(.clinic,.local).makeLot(id:1,road:1,index:5)
        clinic.reliability=1
        town.lots=[clinic]
        for p in [Product.biologicDrug,.novelDrug,.medicalDevice] {
            var plant=try site(.lifeScience,town.lots.count+1,p)
            plant.stock[p]=1;town.lots.append(plant)
        }
        var book=CivicJournal()
        town.exchange.changes=3
        town.businesses(&book,graph:graph)
        #expect(town.lots.dropFirst().allSatisfy{$0.stock[$0.product]==0})
        #expect(book.upkeep==24*(Product.biologicDrug.value+Product.novelDrug.value+Product.medicalDevice.value))
        #expect(town.exchange.balance==town.exchange.stock(town.lots))
        #expect(town.exchange.posted?.residual==0)
    }
    @Test func legacyDataCentreFollowsPowerFibreAndCardWear()throws {
        let (_,_,g)=try street()
        var legacy=try site(.cloudDistrict,1)
        legacy.output = .connectivity
        legacy.stock=[.gpuBoard:1,.connectivity:18]
        legacy.delivery=Availability(electric:1,water:1,signal:0,fixedAccess:1)
        let saved=try JSONEncoder().encode(legacy)
        var sites=try [JSONDecoder().decode(Lot.self,from:saved)]
        #expect(sites[0].product == .connectivity)
        sites[0].setCompute(true)
        var trade=Commerce()
        trade.imports=false;trade.changes=19
        var policy=trade.customs;policy.exports=false;trade.ramp=policy
        sites[0].delivery?.electric=0
        trade.process(&sites,graph:g,hour:1)
        #expect(sites[0].stock[.gpuBoard]==1 && sites[0].stock[.cloudCompute]==nil)
        sites[0].delivery?.electric=1
        sites[0].delivery?.fixedAccess=0
        trade.process(&sites,graph:g,hour:2)
        #expect(sites[0].stock[.gpuBoard]==1 && sites[0].stock[.cloudCompute]==nil)
        sites[0].delivery?.fixedAccess=1
        trade.process(&sites,graph:g,hour:3)
        #expect(sites[0].stock[.gpuBoard]==0 && sites[0].enterprise?.computeHours==167)
        #expect((sites[0].stock[.cloudCompute] ?? 0)>0)
        sites[0].setCompute(false)
        trade.process(&sites,graph:g,hour:4)
        #expect(sites[0].enterprise?.computeHours==167 && sites[0].id==legacy.id)
        #expect(trade.balance==trade.stock(sites))
    }
    @Test func shipRequiresSeaExport() throws {
        let (_,_,g)=try street()
        var town=Town()
        var dock=try site(.dryDock,1)
        dock.stock=[.hullBlock:2,.marineDrive:2,.marineSystems:2]
        town.lots=[dock];town.exchange.changes=6;town.exchange.imports=false
        var book=CivicJournal()
        for h in 1...24 {
            town.hour=h;town.businesses(&book,graph:g)
            #expect(town.lots[0].stock[.merchantShip]==1 && town.exchange.incoming.isEmpty)
        }
        town.gateways=[OutsideLink(id:1,mode:.seaLane,road:1,far:true)]
        town.hour=25;town.businesses(&book,graph:g)
        #expect(town.exchange.exported==1 && town.lots[0].stock[.merchantShip]==0)
        #expect(town.lots[0].enterprise?.ledger.outside==Product.merchantShip.value)
        #expect(town.exchange.posted?.residual==0 && town.exchange.balance==town.exchange.stock(town.lots))
    }
    @Test func ownershipAndEnforcement() throws {
        let (_,_,g)=try street()
        var town=Town()
        town.hour=240
        town.lots=try [site(.modelLab,1),site(.modelLab,2),site(.aiStudio,3),site(.modelLab,4)]
        for i in town.lots.indices {
            var firm=Enterprise()
            firm.control=CompanyControl(parent:i==3 ? 2:1,dailyLocal:i==3 ? 200000:400000,measured:town.lots[i].product)
            town.lots[i].enterprise=firm
        }
        let report=CompetitionReview(town)
        let group=try #require(report.groups.first{$0.id==1})
        let model=try #require(group.markets.first{$0.product == .foundationModel})
        #expect(abs(model.share-0.8)<0.0001 && model.hhi==6800)
        let minorityFine=town.enforceCompetition(.corporateFine,group:2)
        #expect(!minorityFine)
        let issued=town.enforceCompetition(.corporateFine,group:1)
        #expect(issued)
        let pendingSplit=town.enforceCompetition(.breakUp,group:1)
        #expect(!pendingSplit)
        var book=CivicJournal()
        town.businesses(&book,graph:g)
        #expect(book.competitionFines==60000 && town.exchange.posted?.residual==0)
        let repeatFine=town.enforceCompetition(.corporateFine,group:1)
        #expect(!repeatFine)
        town.hour+=1;town.businesses(&book,graph:g)
        #expect(book.competitionFines==0)
        let cash=town.lots.map(\.cash),stock=town.lots.map(\.stock)
        let split=town.enforceCompetition(.breakUp,group:1)
        #expect(split)
        #expect(town.lots.map(\.cash)==cash && town.lots.map(\.stock)==stock)
        #expect(town.lots.map(\.owner)==[0,0,0,2])
        let during=CompetitionReview(town).cityEfficiency
        #expect(during<report.cityEfficiency)
        town.hour+=168
        #expect(CompetitionReview(town).cityEfficiency>during)
        let saved=try JSONEncoder().encode(town.lots)
        let copy=try JSONDecoder().decode([Lot].self,from:saved)
        #expect(copy.map(\.owner)==[0,0,0,2])
    }

    @Test func missionAssemblyAdmissionAndReturn() throws {
        var city=try City.alder()
        city.town.hour=12
        let i=try #require(city.town.lots.firstIndex{$0.kind == .works})
        try city.town.lots[i].specialize(.spaceport,hour:0)
        city.town.lots[i].workers=50;city.town.lots[i].reliability=1
        let id=city.town.lots[i].id
        let unprepared=city.town.scheduleEvent(.orbitalLaunch,after:4,at:id)
        #expect(!unprepared)
        var lots=[city.town.lots[i]],market=Commerce()
        lots[0].stock=[.launchVehicle:3,.orbitalSatellite:2]
        market.changes=5;market.imports=false
        let (_,_,g)=try street()
        market.process(&lots,graph:g,hour:11)
        market.process(&lots,graph:g,hour:12)
        #expect(lots[0].stock[.launchService]==1 && market.balance==market.stock(lots))
        city.town.lots[i].stock[.launchService]=1
        let booked=city.town.scheduleEvent(.orbitalLaunch,after:4,at:id)
        #expect(booked)
        let overlap=city.town.scheduleEvent(.stadiumGame,after:6)
        #expect(!overlap)
        city.town.hour=13
        city.eventTrips()
        let show=try #require(city.town.market.performance)
        let actor=try #require(show.reserved.first)
        let person=try #require(city.people.find(actor))
        let cash=city.people[person].savings
        city.people.arrive(actor,at:id,day:0)
        var ledger=CivicJournal()
        city.admitAudience(&ledger)
        #expect(ledger.collections==0)
        city.town.hour=16
        city.admitAudience(&ledger)
        _=city.town.venueTickets()
        #expect(city.people[person].savings==cash-Int64(show.price*100))
        #expect(city.town.market.performance?.launched==true && city.town.market.attendance>0)
        #expect(city.town.lots[i].stock[.launchService]==0 && city.town.market.valid)
        let sales=city.town.lots[i].visitorSales
        #expect(sales==Product.launchService.value)
        city.town.hour=17
        _=city.town.venueTickets()
        #expect(sales==city.town.lots[i].visitorSales)
        city.town.hour=19;city.eventTrips()
        #expect(city.people.plannedVisits().contains{$0.actor==actor && $0.destination==city.people[person].home})
        _=city.town.venueTickets()
        #expect(city.town.market.performance==nil)
    }
    @Test func launchRetiresMissionValueExactlyOnceAtSettlement() throws {
        let (city,_,graph)=try street()
        var town=city.town
        town.hour=12
        town.lots=[try site(.spaceport,1)]
        town.lots[0].stock=[.launchService:1]
        town.lots[0].inventory=1
        town.exchange.changes=1
        town.exchange.imports=false
        let booked=town.scheduleEvent(.orbitalLaunch,after:4,at:1)
        try #require(booked)
        for hour in 16...17 {
            town.hour=hour
            _=town.venueTickets()
            town.exchange.process(&town.lots,graph:graph,hour:hour)
            let statement=try #require(town.lots[0].enterprise?.ledger)
            let missions=hour==16 ? 1:0
            #expect(statement.outside==Int64(missions)*Product.launchService.value)
            #expect(statement.assets == -statement.outside && statement.tax==0)
            #expect(town.exchange.quotes?[.launchService]?.sold==missions)
            #expect(town.exchange.consumed==1 && town.exchange.balance==town.exchange.stock(town.lots))
            #expect(statement.residual==0)
        }
    }
    @Test func launchDisplayFollowsStockAndFlight() throws {
        for edition in BuildingEdition.allCases {
            var (city,_,_)=try street()
            city.town.hour=12
            var lot=try site(.spaceport,1)
            lot.center = .zero
            let layout=LaunchLayout(lot.footprint*0.5,edition)
            let pad=LaunchSite(id:lot.id,index:0,site:LibrarySite(lot,0,height:100),layout:layout)
            city.town.lots=[lot]
            let first=LaunchDisplay.offset
            let hull=first+(edition == .regional ? 1:0)
            var plume:LaunchPlume?
            func draw(_ city:City)->[[V4]] {
                var models=Array(repeating:[V4](),count:first+LaunchDisplay.meshes.count)
                plume=city.drawLaunch(&models,sites:[pad],matrix:matrix_identity_float4x4)
                return models
            }
            #expect(draw(city).allSatisfy { $0.isEmpty })
            city.town.lots[0].stock[.launchService]=1
            city.town.lots[0].inventory=1
            city.town.exchange.changes=1
            let ready=draw(city)
            #expect(plume==nil)
            let position=try #require(ready[hull].first)
            #expect(ready.filter{!$0.isEmpty}.count==1 && ready[hull].count==2)
            let scheduled=city.town.scheduleEvent(.orbitalLaunch,after:4)
            try #require(scheduled)
            #expect(draw(city)[hull].first==position)
            city.town.hour=16
            _=city.town.venueTickets()
            #expect(city.town.lots[0].stock[.launchService]==0)
            city.calendar.within=CityCalendar.units/4
            let flight=draw(city)
            let airborne=try #require(flight[hull].first)
            #expect(airborne.y>position.y)
            let effects=try #require(plume)
            #expect(effects.nozzle.y==airborne.y && effects.nozzle.w==0.25 && effects.mount.y<position.y)
            city.town.hour=17
            #expect(draw(city).allSatisfy { $0.isEmpty })
            #expect(plume==nil)
        }
    }
    @Test func launchRangeProtectsOpenGround() throws {
        for size in BuildingEdition.allCases {
            var (city,net,g)=try street()
            let asset=BuildingAsset(.works,size,branch:.spaceport)
            let yard=try #require(asset.standardYard)
            #expect(yard.valid && !yard.ordinary && yard.fits(asset))
            #expect(!yard.fits(BuildingAsset(.works,size)))
            let plan=city.town.proposal([0,-22],asset:asset,district:0,net:net,streets:g,land:city.land,yard:IndustrialYard())
            try #require(plan.valid && plan.lot.footprint==yard.size)
            try city.town.zone([0,-22],as:.works,in:0,net:net,streets:g,land:city.land,instant:true,edition:size,yard:yard)
            try city.town.designate([0],as:.spaceport)
            let lot=city.town.lots[0],plot=Plot(lot)
            #expect(lot.center==plan.lot.center && lot.footprint==plan.lot.footprint)
            let layout=LaunchLayout(plot.half,size)
            #expect(simd_reduce_min(plot.half-abs(layout.pad))>80)
            let point=lot.center+lot.tangent*layout.pad.x+perp(lot.tangent)*layout.pad.y
            #expect(city.town.lot(at:point)==0)
            let check=city.town.proposal([plot.half.x-34,-18],asset:BuildingAsset(.works,.local),district:0,net:net,streets:g,land:city.land,parcels:ParcelIndex(city.town.lots))
            #expect(check.issue=="plotOccupied")
            for legacy in [false,true] {
                var form=BuildingForm(asset)
                if legacy {form.yard=IndustrialYard(width:120,depth:115)}
                let mesh=Exterior(form)
                let extent=mesh.vertices.reduce(V2.zero){simd_max($0,abs($1.xyz3.plane))}
                #expect(simd_reduce_max(extent-mesh.half)<0.03)
                if !legacy && size == .regional {#expect(mesh.height>145 && mesh.height<170)}
            }
        }
    }

    @MainActor @Test func launchGrounds()throws {
        guard let folder=ProcessInfo.processInfo.environment["FEL_INDUSTRY_CAPTURE"] else{return}
        let camera=try FieldCamera(#require(MTLCreateSystemDefaultDevice()),["Felicity","industry",folder],width:1920,height:1200)
        for size in [BuildingEdition.regional,.district] {
            var (city,net,g)=try street()
            city.town.hour=12
            camera.revision+=1
            let asset=BuildingAsset(.works,size,branch:.spaceport)
            let yard=try #require(asset.standardYard)
            // A flat coastal plain with a tidal inlet beyond the rear fence.
            let coast = -yard.size.y-105
            for i in 0..<Land.count {
                let q=Land.point(i)
                let h=clamp((max(q.y-coast,coast-295-q.y)+noise(q/118)*49+noise(q/28)*8)*0.062,-6,3)
                city.land.bed[i]=h
                city.land.water[i].x=max(0,-h)
            }
            try city.town.zone([0,-28],as:.works,in:0,net:net,streets:g,land:city.land,instant:true,edition:size,yard:yard)
            try city.town.designate([0],as:.spaceport)
            city.town.environment.solarClock=true;city.town.environment.lockedWeather = .sunshine
            city.town.lots[0].reliability=1;city.town.lots[0].workers=100
            let lot=city.town.lots[0],p=lot.center
            let world=try BuiltWorld(city),heavy=size == .regional
            let layout=LaunchLayout(lot.footprint*0.5,size)
            let centre=lot.center+lot.tangent*layout.pad.x+perp(lot.tangent)*layout.pad.y
            func view(_ x:Float,_ y:Float,_ z:Float,_ yaw:Float,_ pitch:Float,_ range:Float)->Camera {
                Camera(focus:[centre.x+x,y,centre.y+z],yaw:yaw,pitch:pitch,range:range)
            }
            let scene=view(10,heavy ? 74:41,0,-0.43,0.18,heavy ? 258:145)
            if heavy {try camera.take("padEmpty",city,world,scene)}
            city.town.lots[0].stock[.launchService]=1
            city.town.lots[0].inventory=1
            city.town.exchange.changes=1
            try camera.take(heavy ? "heavy":"slender",city,world,scene)
            if heavy {
                try camera.take("tower",city,world,view(14,103,0,-0.41,0.06,126))
                try camera.take("table",city,world,view(7,29,0,-0.46,0.23,120))
                try camera.take("basePlan",city,world,Camera(focus:[p.x,10,p.y],yaw:0.04,pitch:1.26,range:724))
                try camera.take("profile",city,world,view(13,66,0,0.72,0.26,262))
                try camera.take("coast",city,world,view(-57,26,51,-0.55,0.45,542))
                try camera.take("tankFarm",city,world,view(-70,12,137,-0.83,0.31,226))
                let booked=city.town.scheduleEvent(.orbitalLaunch,after:4)
                try #require(booked)
                let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
                defer{try? FileManager.default.removeItem(at:url)}
                try WorldFile.write(city,to:url)
                let copy=try WorldFile.read(url)
                #expect(copy.town.market.performance?.kind == .orbitalLaunch)
                #expect(copy.town.lots[0].footprint==yard.size)
                let flight=view(-25,78,39,-0.43,0.215,408)
                try camera.take("spaceport",city,world,flight)
                city.town.hour=16
                _=city.town.venueTickets()
                if let path=ProcessInfo.processInfo.environment["FEL_LAUNCH_DEMO"] {
                    var demo=city
                    demo.rig.camera=flight
                    demo.rig.marks=[flight,scene,view(5,155,5,-0.52,0.09,330),
                                    Camera(focus:[p.x,10,p.y],yaw:0.04,pitch:1.26,range:724)]
                    demo.calendar.rate = .growth
                    let target=URL(fileURLWithPath:path)
                    try WorldFile.write(demo,to:target)
                    let restored=try WorldFile.read(target)
                    #expect(restored.town.market.performance?.launched==true && restored.rig.camera==flight)
                    #expect(restored.town.lots[0].stock[.launchService,default:0]==0)
                    let reloaded=try BuiltWorld(restored)
                    camera.revision+=1
                    try camera.take("demoStart",restored,reloaded,restored.rig.camera)
                    camera.revision+=1
                }
                for (name,phase) in [("ignition",0.072),("liftoff",0.225),("launch",0.342),("ascent",0.438)] {
                    city.calendar.within=Int(phase*Double(CityCalendar.units))
                    try camera.take(name,city,world,flight)
                }
                city.calendar.within=Int(0.483*Double(CityCalendar.units))
                try camera.take("climb",city,world,view(5,155,5,-0.52,0.025,330))
                try camera.take("flame",city,world,view(2,108,2,0.29,0.02,191))
                if let film=ProcessInfo.processInfo.environment["FEL_LAUNCH_FILM"] {
                    let reel=try FieldCamera(#require(MTLCreateSystemDefaultDevice()),["Felicity","industry",film],width:1600,height:1000)
                    for frame in 0..<180 {
                        let t=max(0,Float(frame-12)/167)
                        city.calendar.within=Int(t*0.552*Float(CityCalendar.units))
                        let tracking=smooth((t-0.31)/0.69)
                        let camera=view(-17+tracking*22,63+140*tracking,40-19*tracking,-0.43,0.24-tracking*0.27,361+53*tracking)
                        try reel.take(String(format:"flight-%04d",frame),city,world,camera)
                    }
                }
            }
        }
    }
    @MainActor @Test func campusViews()throws {
        guard let folder=ProcessInfo.processInfo.environment["FEL_INDUSTRY_CAPTURE"] else{return}
        var (city,net,g)=try street()
        let branches:[SpecialUse]=[.cloudDistrict,.chipPark,.lifeScience,.dryDock,.shipbuilding,.orbitalPark,.displayWorks,.opticsWorks,.chipDesign,.creativeStudio,.modelLab,.mobilePay,.policyInstitute]
        city.town.hour=12
        var cursor:Float = -554
        for b in branches {
            let asset=BuildingAsset(b.primary.principal,.regional,branch:b)
            let yard=b.primary == .industrial ? asset.standardYard ?? IndustrialYard(width:81,depth:76):nil
            let width=yard?.size.x ?? asset.footprint.x
            cursor+=width/2
            try city.town.zone([cursor,-22],as:asset.use,in:0,net:net,streets:g,land:city.land,instant:true,edition:.regional,yard:yard)
            let i=city.town.lots.count-1
            try city.town.designate([i],as:b)
            city.town.lots[i].workers=80;city.town.lots[i].reliability=1
            if b == .orbitalPark {city.town.lots[i].output = .launchVehicle}
            cursor+=width/2+15
        }
        city.town.environment.solarClock=true;city.town.environment.lockedWeather = .sunshine
        let world=try BuiltWorld(city)
        let camera=try FieldCamera(#require(MTLCreateSystemDefaultDevice()),["Felicity","industry",folder],width:1600,height:980)
        for site in city.town.lots {
            let b=try #require(site.industry)
            let office=b.primary == .business
            let c=Camera(focus:[site.center.x,office ? 14:8,site.center.y],yaw:0.57,pitch:office ? 0.22:0.52,range:max(site.footprint.x,site.footprint.y)*(office ? 1.84:1.35))
            try camera.take(b.rawValue,city,world,c)
        }
    }
}
