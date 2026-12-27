import Foundation
import Metal
import simd
import Testing
@testable import Felicity

@Suite(.serialized)
struct IndustrialEstateTests {
    private func street() throws -> (City,Network,StreetGraph) {
        let land=Land(bed:Array(repeating:Float(3),count:Land.count),water:Array(repeating:.zero,count:Land.count))
        var city=City(land:land,plan:Plan(),town:Town(sandbox:true))
        try city.plan.make(.straight,[[-595,0],[595,0]],.preset(.street),land)
        let net=try Network(city.plan,land:land)
        return (city,net,StreetGraph(city.plan,net))
    }
    @Test func localChainsReachCustomers() throws {
        let (_,_,graph)=try street()
        for f in SupplyFocus.allCases where f.anchor != nil {
            var town=Town(sandbox:true)
            func add(_ use:Use,_ branch:SpecialUse?=nil) throws {
                let id=town.lots.count+1,x=Float(id)*18-528
                let node=try #require(graph.closest([x,0]))
                var lot=BuildingAsset(use,.district).makeLot(id:id,at:[x,24],road:graph.nodes[node].road,index:graph.nodes[node].index,born:-72)
                try lot.specialize(branch,hour:0)
                lot.workers=lot.jobs;lot.reliability=1;lot.quality=0.84
                lot.residents=lot.housing
                town.lots.append(lot)
            }
            for _ in f.industrialStages {try add(.works)}
            for p in f.stages {
                if let component=p.componentFactory {try add(.works,component)}
                else if p == .chipIP {try add(.office,.chipDesign)}
                else if p != f.final && !f.industrialStages.contains(p) {
                    let supplier=try #require(SpecialUse.allCases.first{$0.sector?.contains(p)==true})
                    try add(.works,supplier)
                    town.lots[town.lots.count-1].output=p
                }
            }
            let anchor=try #require(f.anchor)
            let maker=town.lots.count
            try add(anchor.target,anchor)
            if let shop=f.shop {try add(.retail,shop)}
            let store=town.lots.count-1
            try town.commission(Array(town.lots.indices),program:ProductionDistrict(family:f,terms:.cityMakers))
            #expect(town.lots.prefix(f.industrialStages.count).map(\.product)==f.industrialStages)
            #expect(town.lots[maker].ingredientsToBuy==f.final.ingredient)
            #expect(town.lots[store].storefront)
            // The hourly durable-goods budget must cover at least one car at retail.
            for _ in 0..<32 {try add(.tower)}
            var market=Commerce();market.imports=false
            var traded=Set<Product>(),receipts:Int64=0,made=0
            var delivered=0,sold=0
            for h in 1...120 {
                market.process(&town.lots,graph:graph,hour:h)
                let audit=try #require(market.posted)
                #expect(audit.residual==0 && audit.customerResidual==0 && audit.domesticResidual==0)
                #expect(market.balance==market.stock(town.lots))
                #expect(market.incoming.allSatisfy{($0.journey != nil || $0.item.digital) && $0.item != .autoService})
                traded.formUnion(market.incoming.map(\.item))
                if f.shop != nil {
                    let shop=town.lots[store]
                    delivered+=shop.enterprise?.received ?? 0
                    sold+=shop.enterprise?.counter ?? 0
                    #expect(sold<=delivered)
                    #expect(delivered-sold==shop.stock[f.final,default:0])
                }
                receipts+=town.lots[store].enterprise?.ledger.retail ?? 0
                made+=town.lots[maker].enterprise?.manufactured ?? 0
            }
            if f.shop != nil {#expect(sold>0 && delivered>0)}
            #expect(receipts>0 && made>0,"No final sales in \(f)")
            #expect(traded==Set(f.shop==nil ? f.industrialStages:f.stages))
            #expect(market.imported==0)
        }
    }
    @Test func shortageAndNoCustomers() throws {
        let (_,_,graph)=try street()
        var lots=[Lot]()
        for branch in [SpecialUse.autoRepair,.phoneFactory,.evFactory,.bakery,.agricultural] {
            var lot=BuildingAsset(branch.target,.district).makeLot(id:lots.count+1)
            try lot.specialize(branch,hour:0)
            if branch == .agricultural {lot.output = .preparedMeals}
            lot.reliability=1;lot.workers=lot.jobs
            for p in lot.recipe.dropLast() {lot.stock[p]=4}
            if branch == .autoRepair {lot.stock[.autoParts]=10}
            lots.append(lot)
        }
        var market=Commerce()
        market.imports=false;market.changes=market.stock(lots)
        market.process(&lots,graph:graph,hour:1)
        #expect(lots.allSatisfy{$0.enterprise?.manufactured==0})
        #expect(lots[0].stock[.autoParts]==10 && lots[0].stock[.autoService]==nil)
        #expect(market.balance==market.stock(lots))
    }
    @Test func fittedPlotsAndReplacement() throws {
        var (city,net,graph)=try street()
        let boundary=Boundary(ring:[[-502,8],[509,8],[509,80],[100,80],[100,49],[-96,49],[-96,95],[-502,95]])
        let family=SupplyFocus.evChain
        let area=PlanningArea(id:1,outline:boundary,district:0,base:.works,production:ProductionDistrict(family:family),yardLimit:IndustrialYard(width:52,depth:93))
        _=try city.town.regulate(area,land:city.land)
        let reserved=PlanningArea(id:2,outline:Boundary(ring:[[215,42],[302,42],[302,93],[215,93]]),district:0,base:.retail,growth:false)
        _=try city.town.regulate(reserved,land:city.land)
        for h in 1...72 {
            city.town.hour=h*6
            _=city.town.developSites(net,graph,land:city.land)
        }
        let sites=city.town.lots
        #expect(Set(sites.filter{$0.kind == .works}.map(\.product))==Set(family.industrialStages))
        #expect(sites.contains{$0.kind == .warehouse})
        #expect(Set(sites.compactMap{$0.yard?.depth}).count>=3)
        let occupied=sites.reduce(Float.zero){$0+$1.footprint.x*$1.footprint.y}
        #expect(Double(occupied)/boundary.area>0.65)
        for l in sites {
            #expect(boundary.encloses(Plot(l)) && !reserved.outline.intersects(Plot(l)))
            #expect(!sites.contains{$0.id != l.id && Plot($0).overlaps(Plot(l))})
            #expect(l.footprint.x<=52 && l.footprint.y<=93)
        }
        city.town.lots.removeAll{$0.product == .batteryPack}
        for h in 73...145 {
            city.town.hour=h*6
            _=city.town.developSites(net,graph,land:city.land)
        }
        #expect(city.town.lots.contains{$0.product == .batteryPack && $0.kind == .works})
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        let loaded=try WorldFile.read(url)
        #expect(loaded.town.lots==city.town.lots && loaded.town.regions==city.town.regions)
    }
    @Test func manualPlotAndPaintProtection() throws {
        var (c,net,g)=try street()
        let yard=IndustrialYard(width:81,depth:74)
        try c.town.zone([0,-22],as:.works,in:0,net:net,streets:g,land:c.land,edition:.regional,yard:yard)
        try c.town.designate([0],as:.evFactory)
        let lot=c.town.lots[0]
        #expect(lot.footprint==yard.size && lot.jobs>SpecialUse.evFactory.employment)
        let district=PlanningArea(id:1,outline:.disc(at:lot.center,radius:141),district:0,base:.works,specialization:.quarry)
        _=try c.town.regulate(district,land:c.land)
        #expect(c.town.lots[0]==lot)
        let nearby=c.town.proposal([44,-19],asset:BuildingAsset(.retail,.district),district:0,net:net,streets:g,land:c.land)
        #expect(nearby.issue=="plotOccupied")
        #expect(!IndustrialYard(width:800,depth:22).valid)
        #expect(!PlanningArea(id:8,outline:district.outline,district:0,base:.works,specialization:.evFactory).valid)
        let words=try Words()
        for b in SpecialUse.allCases where b.individual {
            #expect(b.fascia.utf16.allSatisfy{StencilAtlas.index[$0] != nil})
            #expect(!words.text(b.label,true).hasPrefix("[") && !words.text(b.label,false).hasPrefix("["))
        }
    }
    @Test func compactDistrictReservesAllInputs() throws {
        var (city,net,graph)=try street()
        let outline=Boundary(ring:[[-135,8],[135,8],[135,70],[-135,70]])
        let family=SupplyFocus.evChain
        let area=PlanningArea(id:1,outline:outline,district:0,base:.works,
                              production:ProductionDistrict(family:family),yardLimit:.init(width:100,depth:100))
        _=try city.town.regulate(area,land:city.land)
        for tick in 1...42 {
            city.town.hour=tick*6
            _=city.town.developSites(net,graph,land:city.land)
        }
        let stages=Set(city.town.lots.filter{$0.kind == .works}.map(\.product))
        #expect(stages==Set(family.industrialStages))
        #expect(city.town.lots.allSatisfy{outline.encloses(Plot($0)) && $0.footprint.y>50})
    }
    @Test @MainActor func agriculturalProcessingAndRetail() throws {
        var (city,net,graph)=try street()
        let outline=Boundary(ring:[[-401,8],[401,8],[401,87],[-401,87]])
        let area=PlanningArea(id:1,outline:outline,district:0,base:.works,specialization:.agricultural,yardLimit:IndustrialYard())
        _=try city.town.regulate(area,land:city.land)
        for tick in 1...42 {
            city.town.hour=tick*6
            _=city.town.developSites(net,graph,land:city.land)
        }
        let works=city.town.lots.filter{$0.kind == .works}
        #expect(Set(works.map(\.product))==Set(SpecialUse.agricultural.sector ?? []))
        #expect(works.allSatisfy{$0.industry == .agricultural})
        #expect(works.first{$0.product == .flour}?.recipe == [.grain])
        let kitchen=try #require(works.first{$0.farmKitchen})
        #expect(kitchen.recipe == [.vegetables,.livestock,.flour])
        #expect(kitchen.areaID==area.id && BuildingForm(kitchen,city.town.hour+4).yield == .preparedMeals)
        #expect(!BuildingAsset.catalogue.contains{$0.id.contains("centralKitchen")})
        #expect(SupplyFocus.kitchenChain.anchor==nil && SupplyFocus.kitchenChain.shop == .mealCounter)
        #expect(!SupplyFocus.districtChoices.contains(.breadChain))
        #expect(SpecialUse.bakery.primary == .commercial)
        #expect(!city.town.lots.contains{$0.product == .bread || $0.kind.primary == .commercial})
        try city.town.zone([0,-25],as:.retail,in:0,net:net,streets:graph,land:city.land,instant:true,edition:.district)
        let store=city.town.lots.count-1
        try city.town.designate([store],as:.bakery)
        try city.town.zone([78,-25],as:.retail,in:0,net:net,streets:graph,land:city.land,instant:true,edition:.district)
        let counter=city.town.lots.count-1
        try city.town.designate([counter],as:.mealCounter)
        for i in city.town.lots.indices {
            let jobs=city.town.lots[i].jobs
            city.town.lots[i].workers=jobs
            city.town.lots[i].reliability=1
        }
        var trade=Commerce()
        trade.imports=false
        for h in 1...24 {trade.process(&city.town.lots,graph:graph,hour:city.town.hour+h)}
        #expect((city.town.lots[store].stock[.bread] ?? 0)>0)
        #expect((city.town.lots[counter].stock[.preparedMeals] ?? 0)>0)
        let suppliers=ChainLinks(city.town.lots[counter],in:city.town,inbound:true).peers
        #expect(!suppliers.isEmpty && suppliers.allSatisfy{$0.farmKitchen})
        #expect(trade.imported==0 && trade.balance==trade.stock(city.town.lots))
        if let folder=ProcessInfo.processInfo.environment["FEL_INDUSTRY_CAPTURE"] {
            city.town.environment.solarClock=true
            city.town.environment.lockedWeather = .sunshine
            let world=try BuiltWorld(city)
            let camera=try FieldCamera(#require(MTLCreateSystemDefaultDevice()),["Felicity","industry",folder],width:1600,height:980)
            let site=kitchen.center
            let kitchenView=Camera(focus:[site.x,7,site.y-kitchen.footprint.y*0.13],yaw:2.64,pitch:0.36,range:kitchen.footprint.x*1.28)
            try camera.take("farmKitchen",city,world,kitchenView)
            let aerial=Camera(focus:[clamp(site.x,-270,270),6,28],yaw:2.56,pitch:0.72,range:193)
            try camera.take("farmDistrict",city,world,aerial)
        }
    }

    @Test func oldKitchensKeepTheirOrders() throws {
        var lot=BuildingAsset(.works,.local).makeLot(id:15)
        try lot.specialize(.agricultural,hour:12)
        lot.output = .preparedMeals
        lot.stock=[.preparedMeals:12,.flour:4]
        let data=try JSONEncoder().encode(lot)
        let legacy=String(decoding:data,as:UTF8.self).replacingOccurrences(of:"agricultural",with:"centralKitchen")
        let migrated=try JSONDecoder().decode(Lot.self,from:Data(legacy.utf8))
        #expect(migrated==lot && migrated.farmKitchen)
        #expect(migrated.jobs==42 && migrated.skill==2)
    }
    @Test func customYardRetainsIndustrialUse() throws {
        let asset=BuildingAsset(.works,.local)
        var permit=ManualPlacement(asset)
        permit.select(.retail)
        var normal=asset.makeLot(id:1)
        var expanded=normal
        expanded.yard=IndustrialYard()
        permit.apply(&normal)
        permit.apply(&expanded)
        #expect(normal.kind == .retail)
        #expect(expanded.kind == .works)
        #expect(expanded.footprint == IndustrialYard().size)
        #expect(!SupplyFocus.districtChoices.contains(.kitchenChain))
    }
    @Test func showroomUsesDeliveredStock() throws {
        #expect(SpecialUse.evFactory.tradingPartner == .evDealer)
        #expect(SpecialUse.evDealer.tradingPartner == .evFactory)
        #expect(SpecialUse.phoneShop.tradingPartner == .phoneFactory)
        for size in BuildingEdition.allCases {
            var lot=BuildingAsset(.retail,size).makeLot(id:7)
            try lot.specialize(.evDealer,hour:0)
            let layout=try #require(lot.salesDisplay)
            #expect(lot.dispatchYard==nil && !lot.drivePlan.through)
            let display=DispatchSite(id:lot.id,index:0,site:LibrarySite(lot,0,height:9),layout:layout)
            for n in [0,1,7,2,0] {
                lot.stock[.electricCar]=n
                #expect(display.parked(in:[lot])==min(layout.capacity,n))
            }
            for i in 0..<layout.capacity {
                let p=layout.spot(i)
                #expect(p.x-1.01>lot.drivePlan.aisle+lot.drivePlan.width/2)
                #expect(p.z+2.43<lot.footprint.y/2 && p.x+1.01<lot.footprint.x/2)
            }
        }
    }
    @Test func finishedVehiclesHoldAndReleaseSpace() throws {
        var (city,net,graph)=try street()
        let asset=BuildingAsset(.works,.regional,branch:.evFactory)
        let size=try #require(PlanningSelection().manualYard(asset))
        try city.town.zone([0,-22],as:.works,in:0,net:net,streets:graph,land:city.land,instant:true,edition:.regional,yard:size)
        try city.town.designate([0],as:.evFactory)
        var lot=city.town.lots[0]
        let layout=try #require(lot.dispatchYard)
        let bank=DispatchSite(id:lot.id,index:0,site:LibrarySite(lot,0,height:18),layout:layout)
        #expect(layout.capacity>60 && bank.parked(in:[lot])==0)
        lot.workers=lot.jobs;lot.reliability=1
        for part in lot.recipe {lot.stock[part]=200}
        var lots=[lot]
        var trade=Commerce();trade.imports=false;trade.changes=trade.stock(lots)
        for h in 1...18 {trade.process(&lots,graph:graph,hour:h)}
        let count=bank.parked(in:lots)
        #expect(count==layout.capacity/3*3 && count==lots[0].stock[.electricCar])
        #expect(lots[0].enterprise?.manufactured==0)
        #expect(BuildingForm(lots[0],22)==BuildingForm(lot,22))
        lots[0].stock[.electricCar,default:0]-=6
        #expect(bank.parked(in:lots)==count-6)
        trade.changes=(trade.changes ?? 0)-6
        trade.process(&lots,graph:graph,hour:19)
        #expect(bank.parked(in:lots)==count && trade.balance==trade.stock(lots))
        for size in [V2(19,21),V2(24,24),V2(36,29),V2(36,120),V2(120,29),V2(120,120)] {
            let layout=DispatchYard(size)
            #expect(layout.capacity>=3)
            var inside=true
            for i in 0..<layout.capacity {
                let v=layout.spot(i)
                if abs(v.x)+0.98>size.x/2 || abs(v.z)+2.37>size.y/2 {inside=false}
            }
            #expect(inside)
        }
    }
    @MainActor @Test func streetViews() throws {
        guard let folder=ProcessInfo.processInfo.environment["FEL_INDUSTRY_CAPTURE"] else{return}
        var (city,net,g)=try street()
        let buildings:[(SpecialUse,Float,BuildingEdition,IndustrialYard?)]=[
            (.bakery,0,.district,nil),(.phoneShop,-25,.district,nil),(.autoRepair,26,.district,nil),
            (.evDealer,-55,.regional,nil),(.mealCounter,52,.district,nil),
            (.agricultural,90,.regional,nil),(.phoneFactory,145,.regional,.init(width:58,depth:52)),
            (.evFactory,246,.regional,.init(width:112,depth:104))]
        city.town.hour=12
        for (branch,x,size,yard) in buildings {
            try city.town.zone([x,-21],as:branch.target,in:0,net:net,streets:g,land:city.land,instant:true,edition:size,yard:yard)
            let i=city.town.lots.count-1
            try city.town.designate([i],as:branch)
            if branch == .agricultural {city.town.lots[i].output = .preparedMeals}
            if branch == .evDealer {city.town.lots[i].stock[.electricCar]=3}
        }
        let factory=city.town.lots.count-1
        let ev=city.town.lots[factory]
        let yard=try #require(ev.dispatchYard)
        city.town.lots[factory].stock[.electricCar]=yard.capacity*4/5
        city.town.environment.solarClock=true
        city.town.environment.lockedWeather = .sunshine
        let world=try BuiltWorld(city)
        let camera=try FieldCamera(#require(MTLCreateSystemDefaultDevice()),["Felicity","industry",folder],width:1600,height:980)
        for (branch,x,_,_) in buildings {
            let site=try #require(city.town.lots.first{$0.industry==branch})
            let industrial=branch.primary == .industrial
            let pose=Camera(focus:[x,industrial ? 9:6.6,site.center.y+site.footprint.y*0.19],
                            yaw:0.53,pitch:industrial ? 0.43:0.12,range:site.footprint.x*1.02)
            try camera.take(site.farmKitchen ? "centralKitchen":branch.rawValue,city,world,pose)
        }
        let showroom=try #require(city.town.lots.firstIndex{$0.industry == .evDealer})
        let shop=city.town.lots[showroom]
        let curb=Camera(focus:[shop.center.x+4,5.42,shop.center.y+6],yaw:-0.46,pitch:0.17,range:24.5)
        try camera.take("showroom",city,world,curb)
        city.town.lots[showroom].stock[.electricCar]=0
        try camera.take("showroomEmpty",city,world,curb)
        let fromStreet=ev.center.y
        let view=Camera(focus:[ev.center.x,7,fromStreet+3],yaw:0.64,pitch:0.734,range:163)
        try camera.take("evAerial",city,world,view)
        try camera.take("evStreet",city,world,Camera(focus:[ev.center.x-22,13,fromStreet+19],yaw:0.31,pitch:0.125,range:56))
        try camera.take("evDispatch",city,world,Camera(focus:[ev.center.x+29,5,fromStreet+24],yaw:-0.63,pitch:0.47,range:58))
        city.town.lots[factory].stock[.electricCar]=0
        try camera.take("evEmpty",city,world,view)
        city.town.hour=22
        try camera.take("night",city,world,Camera(focus:[0,6.5,-16],yaw:0.36,pitch:0.09,range:24))
    }
}
