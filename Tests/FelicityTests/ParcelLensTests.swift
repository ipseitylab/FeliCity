import Foundation
import Testing
@testable import Felicity

struct ParcelLensTests {
    private func lot(_ id:Int,_ kind:Use)->Lot {
        var l=Lot(id:id,kind:kind,center:[0,0],tangent:[1,0],road:id,index:0,district:0,born:-13)
        l.quality=0.79;l.reliability=1
        return l
    }

    @Test func publicGoodsAndNuisanceArePricedSeparately() {
        var home=lot(1,.tower)
        home.residents=201
        var field=EcologyCell()
        let baseline=ParcelValue(field,lot:home)
        let catchment=Catchment(care:0.85,safety:0.61,education:0.97,park:0.8,shop:3,station:0.86)
        let connected=ParcelValue(field,lot:home,catchment:catchment)
        #expect(connected.price>baseline.price && connected.shade>baseline.shade)
        field.pollution=[0.9,0.5,0.8,0]
        field.climate.x=0.6
        let exposed=ParcelValue(field,lot:home,catchment:catchment)
        #expect(exposed.price<baseline.price)
        #expect(exposed.occupancy==connected.occupancy)
        #expect(field.healthy<EcologyCell().healthy)
    }

    @Test func authoredSurveyOverridesSeedAndMetalReceivesBoth()throws {
        var city=try City.start(sample:false),history=History()
        let survey=ResourceSurvey(city.land)
        let field=survey.vein(-1,0)
        #expect(survey.sample(field.center).kind==field.kind)
        #expect(survey.sample(field.center).grade==field.grade)
        #expect(survey.vein(-1,0)==field)
        #expect(survey.vein(-1,0) != survey.vein(0,0))
        let p=field.center
        let chosen:Deposit=field.kind == .aquifer ? .oil:.aquifer
        try city.coat(.deposit(chosen,255),from:p,to:p,radius:27,history:&history)
        let layer=ResourceSurvey(city.land)
        #expect(layer.sample(p).kind==chosen)
        #expect(layer.wellFlow(p)==(chosen == .aquifer ? 2:1))
        #expect(layer.productivity(.oil,at:p)==(chosen == .oil ? 1.8:1))
        #expect(layer.productivity(.ore,at:p)==1)
        city.rig.camera.focus=xyz(p,10)
        city.rig.camera.range=160
        var samples=FieldSamples(DistrictWindow(.geology,city,revision:0))
        samples.resources(city.land)
        #expect(samples.shapes.contains{$0.style.z==5 && $0.style.w==Float(field.kind.rawValue)})
        #expect(samples.shapes.contains{$0.style.z==6 && $0.style.w==Float(chosen.rawValue)})
        #expect(history.move(&city,undo:true))
        let restored=ResourceSurvey(city.land)
        #expect(restored.sample(p).kind==field.kind)
    }

    @Test func localPurchasesNeedConnectedShopsAndKeepTheBooksBalanced() {
        var home=lot(1,.tower),grocer=lot(2,.retail)
        home.residents=211;grocer.output = .food;grocer.workers=6
        let cases=[false,true]
        for connected in cases {
            var market=HouseholdMarket()
            market.network=[1:0,2:connected ? 0:1]
            market.enroll(home,actual:false)
            market.enroll(grocer,actual:false)
            let result=market.allocate(grocer,price:390,stock:3,capacity:30)
            #expect(result.sold==(connected ? 3:0))
            #expect((result.missed>0)==connected)
            let district=market.sales[0]
            #expect(district?.groceries==Int64(result.sold*390))
            #expect(district?.valid==true)
            #expect(market.funding==market.leakage+Int64(result.sold*390))
        }
    }

    @Test func procurementConfirmationDoesNotCountRetailOrOldDeliveries()throws {
        let land=Land(bed:Array(repeating:Float(5),count:Land.count),water:Array(repeating:.zero,count:Land.count))
        var plan=Plan()
        try plan.make(.straight,[[-180,0],[180,0]],Section.preset(.street),land)
        let graph=StreetGraph(plan,try Network(plan))
        var store=lot(1,.retail)
        store.output = .food;store.workers=24;store.stock=[.food:2]
        var lots=[store],commerce=Commerce()
        commerce.mined=2
        let position=try #require(graph.closest([0,0]))
        lots[0].index=graph.nodes[position].index
        var town=Town()
        town.lots=lots;town.hour=9
        town.gateways=[OutsideLink(id:1,mode:.highwayGate,road:1,far:false,capacity:1)]
        var c=TradeConditions(graph,town,households:false)
        commerce.clear(&lots,graph:graph,conditions:c)
        let opening=try #require(lots[0].enterprise)
        #expect(opening.orders>5 && opening.fulfilled==5)
        #expect(opening.lostSales==opening.orders-5 && opening.received==0)
        c.hour+=2;commerce.imports=false
        commerce.clear(&lots,graph:graph,conditions:c)
        let closing=try #require(lots[0].enterprise)
        #expect(closing.received==5 && closing.fulfilled==0)
        #expect(closing.ledger.residual==0)
        #expect(commerce.balance==commerce.stock(lots))
    }
}
