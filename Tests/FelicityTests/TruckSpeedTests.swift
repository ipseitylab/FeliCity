import Foundation
import simd
import Testing
@testable import Felicity

struct TruckSpeedTests {
    private func delivery(_ model:VehicleModel,limit:Int,orders:[SectionOrder]?=nil) throws -> (City,StreetGraph) {
        let land=flatLab()
        var plan=Plan()
        try plan.make(.straight,[[-750,0],[750,0]],.preset(.avenue),land)
        plan.roads[0].orders=orders
        let graph=StreetGraph(plan,try Network(plan))
        var town=Town()
        town.rules[1]=Control(speed:limit)
        town.vehicles=FleetSelection(enabled:[.freightDuty:[model]])
        var locations=[Int:Int]()
        for id in 1...2 {
            let x:Float=id==1 ? -630:630
            let index=try #require(graph.closest([x,0]))
            let lot=Lot(id:id,kind:id==1 ? .works:.warehouse,center:[x,25],tangent:[1,0],
                        road:1,index:graph.nodes[index].index,district:0,born:0)
            town.lots.append(lot)
            locations[id]=index
        }
        town.nextID=3
        town.exchange.serial=2
        town.exchange.incoming=[Shipment(source:1,destination:2,amount:24,item:.grain,due:40,serial:1,state:.loading)]
        var city=City(land:land,plan:plan,town:town)
        city.traffic.options=TrafficOptions(speedBiasPercent:0)
        city.traffic.freight(&city.town,graph:graph,locations:locations,closures:[],seed:false,land:land)
        try #require(city.traffic.running.first?.model==model)
        return (city,graph)
    }

    @Test(arguments:[VehicleModel.tractorTrailer,.boxTruck,.voltTruck,.cargoVan], [30,50,80,110])
    func dispatchedTruckUsesTheOpenRoad(_ model:VehicleModel,_ limit:Int)throws {
        var (city,graph)=try delivery(model,limit:limit)
        var samples=[Float]()
        for _ in 0..<1000 {
            let m=try #require(city.traffic.running.first)
            if m.position.x>150 {break}
            if m.position.x >= -150 {samples.append(m.rate*3.6)}
            city.tickTraffic(0.1,graph)
        }
        let desired=min(Float(limit),TravelProfile(user:.freightTruck,stock:model).speed*3.6,model.topSpeed)
        let lowest=try #require(samples.min()),highest=try #require(samples.max())
        #expect(lowest>desired-1)
        #expect(highest<=desired+0.1)
        #expect(city.traffic.running.first?.driver?.cargoID==1)
        let pace=try #require(city.traffic.running.first?.driver?.pace)
        let sign=try #require(pace.posted)
        #expect(abs(sign*3.6-Float(limit))<0.1 && abs(pace.target*3.6-desired)<0.1)
        #expect(pace.reason==(limit>90 ? .paceCruise:.pacePosted))
    }

    @Test func legacyHaulKeepsItsPositionAndDeliversOnce()throws {
        var (city,graph)=try delivery(.tractorTrailer,limit:100)
        for _ in 0..<140 {city.tickTraffic(0.1,graph)}
        var old=try #require(city.traffic.running.first)
        old.cruise=10
        old.rate=min(old.rate,old.cruise)
        let trip=Journey(points:old.route,roads:[],seconds:0,stops:old.stops,guide:old.guide)
        old.operation=OperatingCurve(trip,stock:.tractorTrailer,speed:10)
        city.traffic.running[0]=old
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:file)}
        try WorldFile.write(city,to:file)
        var loaded=try WorldFile.read(file)
        let next=try #require(loaded.traffic.running.first)
        #expect(next.driver?.id==old.driver?.id && next.driver?.cargoID==1)
        #expect(old.driver?.pace != nil && next.driver?.pace==nil)
        #expect(next.position==old.position && next.rate==old.rate && next.stops==old.stops)
        #expect(next.cruise==TravelProfile.freightSpeed)
        for stop in next.stops {#expect(next.operation?.squared[stop]==0)}
        var peak:Float=0
        for _ in 0..<3000 {
            guard let truck=loaded.traffic.running.first else{break}
            if truck.driver?.cargoID==1 {peak=max(peak,truck.rate)}
            loaded.tickTraffic(0.1,graph)
        }
        #expect(peak>24.5 && peak<=25.01)
        #expect(loaded.traffic.running.isEmpty)
        #expect(loaded.traffic.cargoReceipts?.count==1)
        loaded.traffic.postFreight(&loaded.town)
        #expect(loaded.town.exchange.incoming.first?.status == .received)
    }

    @Test func weatherAndWearStillRestrictCruise()throws {
        var (city,graph)=try delivery(.boxTruck,limit:80)
        city.town.environment.wet=1
        city.town.wear[1]=0.5
        for _ in 0..<1000 {
            guard let truck=city.traffic.running.first,truck.position.x<0 else{break}
            city.tickTraffic(0.1,graph)
        }
        let truck=try #require(city.traffic.running.first)
        #expect(abs(truck.position.x)<3)
        #expect(abs(truck.rate*3.6-54.4)<0.5)
        #expect(truck.driver?.pace?.reason == .paceConditions)
    }

    @Test(arguments:[VehicleModel.tractorTrailer,.boxTruck])
    func brakesBeforeReducedSpeedSection(_ model:VehicleModel)throws {
        let order=SectionOrder(station:0.55,sign:1,speed:30,span:ControlSpan(0.5,0.6))
        var (city,graph)=try delivery(model,limit:100,orders:[order])
        var before:Float=0,entering:Float?,lowest=Float.infinity,peakBrake:Float=0,after:Float=0
        var anticipated=false
        for _ in 0..<1000 {
            let truck=try #require(city.traffic.running.first)
            let x=truck.position.x,speed=truck.rate*3.6
            if x>460 {break}
            if x < -200 {before=max(before,speed)}
            if x < -50 && truck.driver?.pace?.reason == .paceAhead {anticipated=true}
            if x>=0 && x<140 {
                if entering==nil {entering=speed}
                lowest=min(lowest,speed)
            }
            if x>400 {after=max(after,speed)}
            city.tickTraffic(0.1,graph)
            if x > -190 && x<125 {
                let next=try #require(city.traffic.running.first)
                peakBrake=max(peakBrake,(truck.rate-next.rate)*10)
            }
        }
        #expect(before>88 && anticipated)
        let entry=try #require(entering)
        #expect(entry<=31)
        #expect(lowest>28 && lowest<=30.1)
        #expect(peakBrake<3.9)
        #expect(after>85)
    }

    @Test func speedReasonsHaveLabelsInBothLanguages()throws {
        let words=try Words()
        for key in RoadPace.Reason.allCases.map({$0.rawValue})+["paceTarget","limit","speedBiasShare","speedBiasHelp"] {
            #expect(words.text(key,false) != words.text(key,true))
        }
        #expect(words.missing.isEmpty)
    }

    @Test(arguments:[30,50,80,110])
    func cruiseErrorOnlyChangesThePostedLimit(_ limit:Int)throws {
        var (city,graph)=try delivery(.tractorTrailer,limit:limit)
        var options=TrafficOptions()
        options.speedBiasShare=100
        city.traffic.options=options
        let target=min(Float(limit)*1.02,90)
        var samples=[Float]()
        for _ in 0..<1000 {
            let m=try #require(city.traffic.running.first)
            if m.position.x>100 {break}
            if m.position.x >= -100 {samples.append(m.rate*3.6)}
            city.tickTraffic(0.1,graph)
        }
        #expect(!samples.isEmpty && samples.allSatisfy{abs($0-target)<0.02})
        let pace=try #require(city.traffic.running.first?.driver?.pace)
        #expect(pace.reason==(limit>90 ? .paceCruise:.paceBias))
        #expect(abs((pace.posted ?? 0)*3.6-Float(limit))<0.02)
        city.town.environment.wet=1
        city.tickTraffic(0.1,graph)
        let wet=try #require(city.traffic.running.first?.driver?.pace)
        #expect(wet.reason == .paceConditions)
        #expect(abs(wet.target*3.6-min(Float(limit),90)*0.82)<0.02)
    }
}
