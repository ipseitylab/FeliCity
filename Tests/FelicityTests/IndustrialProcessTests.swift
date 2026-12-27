import Foundation
import simd
import Testing
@testable import Felicity

struct IndustrialProcessTests {
    private func parcel(_ id:Int,_ type:Use,_ product:Product?=nil)->Lot {
        var l=Lot(id:id,kind:type,center:[0,0],tangent:[1,0],road:1,index:0,district:0,born:-27)
        l.workers=type.jobs;l.reliability=1;l.quality=0.81;l.output=product
        return l
    }
    @Test func productionMeshesFollowEquipmentAndIgnoreTemporaryStaffing(){
        var works=parcel(1,.works,.steel)
        for scale in BuildingEdition.allCases {
            works.edition=scale;works.equipment=nil
            let before=BuildingForm(works,60),exhaust=Exterior(before)
            works.workers=0
            #expect(before==BuildingForm(works,80))
            works.equipment = .clean
            let after=BuildingForm(works,80),refit=Exterior(after)
            #expect(before != after && exhaust.height>refit.height)
            #expect(!exhaust.vertices.contains{$0.w==Float(Finish.solar)})
            #expect(refit.vertices.contains{$0.w==Float(Finish.solar)})
            #expect(refit.vertices.allSatisfy{abs($0.x)<=refit.w && abs($0.z)<=refit.d})
            let mesh=refit.vertices
            let zeroArea=stride(from:0,to:mesh.count,by:3).contains{j in
                length_squared(cross(mesh[j+1].xyz3-mesh[j].xyz3,mesh[j+2].xyz3-mesh[j].xyz3))<0.0000000001
            }
            #expect(!zeroArea)
        }
    }
    @Test func impactTracksActivityEquipmentAndSource() {
        var steel=parcel(1,.works,.steel)
        var assembly=parcel(2,.works,.electronics)
        let old=steel.siteEmissions
        #expect(old.x>0 && old.y>0)
        #expect(assembly.siteEmissions.x==0 && assembly.siteEmissions.y==0)
        let water=steel.utilityScale.y,power=steel.utilityScale.x
        steel.equipment=WorksProcess(units:[.flueFilter,.waterLoop])
        #expect(steel.process.line == .traditionalLine)
        #expect(steel.siteEmissions.x<old.x*0.2 && steel.siteEmissions.y<old.y*0.3)
        #expect(steel.siteEmissions.z==old.z)
        #expect(steel.utilityScale.y<water && steel.utilityScale.x>power)
        steel.equipment = .clean
        #expect(steel.siteEmissions.x<old.x*0.02 && steel.siteEmissions.z<old.z*0.1)
        #expect(steel.worksWaste<assembly.worksWaste)
        steel.enterprise=Enterprise()
        #expect(steel.siteEmissions == .zero)
        assembly.workers=0
        #expect(assembly.siteEmissions == .zero)
        var plant=parcel(3,.power)
        plant.plant=Engineering(generator:.coalPlant)
        #expect(plant.siteEmissions.x>0)
        plant.plant=Engineering(generator:.hydroelectric)
        #expect(plant.siteEmissions.x==0 && plant.siteEmissions.y==0)
    }

    @Test func retrofitCostsOnceAndChargesTheCompanyForOperation()throws {
        var town=Town()
        town.lots=[parcel(1,.works,.grain)]
        var newCity=town
        try newCity.refitIndustry([0],process:.clean)
        #expect(newCity.unlimited && newCity.balance==0 && newCity.lots[0].process == .clean)
        town.population=12_500
        try town.pay(0)
        let initial=town.balance
        #expect(initial>0 && !town.unlimited)
        try town.refitIndustry([0,0],process:.clean)
        try town.refitIndustry([0],process:.clean)
        #expect(initial-town.balance==WorksProcess.clean.investment)
        let graph=StreetGraph(Plan(),try Network(Plan()))
        var cost:Int64=0
        for hour in 1...24 {
            let conditions=TradeConditions(hour:hour,graph:graph,lots:town.lots)
            town.exchange.clear(&town.lots,graph:graph,conditions:conditions)
            let a=try #require(town.lots[0].enterprise?.ledger)
            cost+=a.processExpense ?? 0
            #expect(a.residual==0)
        }
        #expect(cost==WorksProcess.clean.daily)
        var priced=town
        try priced.pay(priced.balance)
        var rejected=false
        do {try priced.refitIndustry([0],process:WorksProcess())}catch{rejected=true}
        #expect(rejected && priced.lots[0].process == .clean)
    }

    private func street()throws->StreetGraph {
        let land=Land(bed:Array(repeating:Float(3),count:Land.count),water:Array(repeating:.zero,count:Land.count))
        var plan=Plan()
        try plan.make(.straight,[[-620,0],[620,0]],Section.preset(.street),land)
        let library=try Network(plan,land:land)
        return StreetGraph(plan,library)
    }
    private func locate(_ sites:inout [Lot],on graph:StreetGraph)throws {
        for i in sites.indices {
            let x=Float(i)*60-431
            let node=try #require(graph.closest([x,0]))
            sites[i].center=[x,24];sites[i].index=graph.nodes[node].index
        }
    }
    @Test func foodDistrictSuppliesHomesThroughPhysicalShops()throws {
        let graph=try street()
        var town=Town()
        town.lots=(1...3).map{parcel($0,.works)}
        town.lots.append(parcel(4,.retail))
        let line=ProductionDistrict(family:.mealsChain,terms:.cityMakers)
        try town.commission([0,1,2,3],program:line)
        #expect(town.lots.map(\.product)==[.grain,.livestock,.food,.food])
        for id in 5...12 {
            var l=parcel(id,.tower);l.residents=220
            town.lots.append(l)
        }
        try locate(&town.lots,on:graph)
        town.exchange.imports=false
        var manufacturing=0,retail:Int64=0
        var moved=Set<Product>()
        for hour in 1...20 {
            let c=TradeConditions(hour:hour,graph:graph,lots:town.lots)
            town.exchange.clear(&town.lots,graph:graph,conditions:c)
            manufacturing+=town.lots[2].enterprise?.manufactured ?? 0
            let a=try #require(town.exchange.posted)
            moved.formUnion(town.exchange.incoming.filter{$0.journey != nil}.map(\.item))
            retail+=a.districtSales?[0]?.groceries ?? 0
            #expect(a.customerResidual==0 && a.domesticResidual==0 && a.residual==0)
            #expect(town.exchange.balance==town.exchange.stock(town.lots))
            #expect(town.lots.compactMap(\.enterprise).allSatisfy{$0.orders==$0.fulfilled+$0.lostSales})
        }
        #expect(retail>0 && manufacturing>0)
        #expect(moved == Set([.grain,.livestock,.food]))
        #expect(town.exchange.imported==0)
    }

    @Test func supplyChainsIncludeAllStagesAndRespectLicences()throws {
        for focus in SupplyFocus.allCases {
            var covered=Set<Product>()
            for p in focus.stages {
                #expect(p.ingredient.allSatisfy{covered.contains($0)})
                covered.insert(p)
            }
            #expect(covered.count==focus.stages.count && focus.stages.last==focus.final)
        }
        var quarry=parcel(1,.works)
        try quarry.specialize(.quarry,hour:0)
        let ore=quarry.product
        let order=ProductionDistrict(family:.mealsChain,equipment:.clean)
        order.apply(&quarry,step:1)
        #expect(quarry.product==ore && quarry.process == .clean)
    }

    @Test func partialDeliveryAndRetoolingKeepUnsoldGoods()throws {
        let graph=try street()
        var lots=[parcel(1,.works,.oil),parcel(2,.works,.plastic),parcel(3,.retail,.food)]
        lots[0].stock[.food]=4;lots[1].stock[.food]=5
        lots[2].purchaseTerms = .cityMakers
        try locate(&lots,on:graph)
        var town=Town()
        town.lots=lots
        town.gateways=[OutsideLink(id:1,mode:.highwayGate,road:1,far:false)]
        town.exchange.mined=9
        let conditions=TradeConditions(graph,town,households:false)
        town.exchange.clear(&town.lots,graph:graph,conditions:conditions)
        let basket=town.exchange.incoming.filter{$0.destination==3}
        #expect(basket.count==2 && Set(basket.map(\.source))==[1,2])
        let shop=try #require(town.lots[2].enterprise)
        #expect(shop.fulfilled==9 && shop.lostSales==shop.orders-9)
        #expect(town.exchange.balance==town.exchange.stock(town.lots))
    }
}
