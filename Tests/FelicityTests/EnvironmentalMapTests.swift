import Foundation
import Metal
import simd
import Testing
@testable import Felicity

@Suite(.serialized)
struct EnvironmentalMapTests {
    private func district() throws -> MotorLab {
        var lab=try MotorLab([.works,.works,.works,.works,.works,.retail,.apartment,.school,.clinic,.power],step:64)
        lab.city.town.hour=12
        lab.city.town.environment.wind=[1,0]
        lab.city.town.environment.windspeed=10
        lab.city.town.environment.solarClock=true
        lab.city.town.environment.lockedWeather = .sunshine
        let stages:[Product]=[.oil,.petrochemical,.plastic,.metal,.electronics,.electronics]
        for (i,product) in stages.enumerated() {
            lab.city.town.lots[i].output=product
            lab.city.town.lots[i].workers=56
        }
        return lab
    }
    @Test func layersReachableAndLocalized()throws {
        let visible=Set(ServiceLayer.groups.flatMap{$0.2}+ServiceLayer.classes)
        let catalogue=Set(ServiceLayer.allCases.filter{$0 != .normal})
        #expect(visible==catalogue)
        let words=try Words(),lab=try district()
        for mode in catalogue {
            #expect(!mode.icon.isEmpty)
            #expect(!words.text(mode.title,true).hasPrefix("[") && !words.text(mode.title,false).hasPrefix("["))
            if !mode.survey {continue}
            let window=DistrictWindow(mode,lab.city,revision:1)
            var sample=FieldSamples(window)
            if mode.roads {sample.roads(lab.city.town,lab.graph,traffic:lab.city.traffic)}
            else {sample.survey(lab.city,graph:lab.graph)}
            let valid=sample.shapes.allSatisfy{$0.style.y.isFinite && (0...1).contains($0.style.y)}
            #expect(valid)
        }
    }
    @Test func policyScopeUndoAndPersistence()throws {
        var city=try district().city
        let rules=Set(Abatement.allCases)
        let wide=OrdinanceEdit.environment(nil,[],[.stackScrubbers])
        let local=OrdinanceEdit.environment(1,[],rules)
        wide.apply(to:&city.town);local.apply(to:&city.town)
        let code=EnvironmentalPolicy(city.town)
        #expect(code.measures(1)==rules && code.measures(0)==[.stackScrubbers])
        #expect(code.factors(1).x==code.factors(0).x && code.factors(1).w<code.factors(0).w)
        var factory=city.town.lots[1]
        factory.district=1
        #expect(code.dailyCost(factory)==rules.reduce(Int64.zero){$0+$1.daily})
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer{try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        var restored=try WorldFile.read(url)
        #expect(EnvironmentalPolicy(restored.town).measures(1)==rules)
        local.apply(to:&restored.town,reverse:true)
        wide.apply(to:&restored.town,reverse:true)
        #expect(EnvironmentalPolicy(restored.town).measures(1).isEmpty)
    }
    @Test func windTransportAndAbatement()throws {
        let lab=try district()
        let town=lab.city.town
        let p=town.lots[1].center
        func solve(_ direction:V2,_ rules:Set<Abatement>)throws->Environment {
            var air=town.environment,t=town
            air.wind=direction
            OrdinanceEdit.environment(nil,[],rules).apply(to:&t)
            for hour in 12...32 {
                try air.transport([town.lots[1]],land:lab.city.land,graph:lab.graph,hour:hour,traffic:[:],fire:nil,policy:EnvironmentalPolicy(t))
            }
            return air
        }
        let east=try solve([1,0],[]),west=try solve([-1,0],[])
        let distance=V2(FieldDomain.pitch,0)
        #expect(east.local(p+distance).pollution.x>west.local(p+distance).pollution.x)
        #expect(east.local(p-distance).pollution.x<west.local(p-distance).pollution.x)
        let before=east.local(p),after=try solve([1,0],Set(Abatement.allCases)).local(p)
        #expect(before.pollution.x>after.pollution.x && before.pollution.y>after.pollution.y)
        #expect(before.pollution.z>after.pollution.z && before.climate.x>after.climate.x)
        let preview=try #require(WindGuide(p,weather:east,source:1,scale:24))
        var home=town.lots[6]
        home.center=p+distance
        #expect(preview.affected(home))
        home.center=p-distance
        #expect(!preview.affected(home))
    }
    @Test func twoWayShipmentAndRecipeSelection()throws {
        var town=try district().city.town
        let plant=town.lots[4],retail=town.lots[5]
        town.exchange.incoming=[Shipment(source:plant.id,destination:retail.id,amount:4,item:.electronics,due:17)]
        let up=ChainLinks(plant,in:town,inbound:true)
        let down=ChainLinks(plant,in:town,inbound:false)
        #expect(Set(up.peers.map(\.product))==[.metal,.plastic])
        #expect(up.shipments.isEmpty && up.missing.isEmpty)
        #expect(down.peers.map(\.id)==[retail.id] && down.shipments.count==1)
        #expect(ChainLinks(retail,in:town,inbound:true).shipments==down.shipments)
        town.lots[3].damaged=true
        #expect(ChainLinks(plant,in:town,inbound:true).missing==[.metal])
    }
    @Test @MainActor func windOverlayCapture()throws {
        guard let folder=ProcessInfo.processInfo.environment["FEL_INDUSTRY_CAPTURE"] else{return}
        let lab=try district()
        var city=lab.city
        for hour in 12...36 {
            try city.town.environment.transport(city.town.lots,land:city.land,graph:lab.graph,hour:hour,traffic:[:],fire:nil)
        }
        let world=try BuiltWorld(city)
        let camera=try FieldCamera(#require(MTLCreateSystemDefaultDevice()),["Felicity","wind",folder],width:1400,height:840)
        let pose=Camera(focus:[-118,2,23],yaw:0,pitch:1.11,range:466)
        try camera.take("windEast",city,world,pose,layer:.windField)
        // Recompute the second field from the same initial state. Simply
        // flipping the arrow would keep the previous 25 hours of exposure.
        let east=city.town.environment
        city.town.environment=lab.city.town.environment
        city.town.environment.wind=[-1,0]
        for hour in 12...36 {
            try city.town.environment.transport(city.town.lots,land:city.land,graph:lab.graph,hour:hour,traffic:[:],fire:nil)
        }
        let probe=city.town.lots[1].center+V2(FieldDomain.pitch,0)
        #expect(abs(east.local(probe).pollution.x-city.town.environment.local(probe).pollution.x)>0.00001)
        try camera.take("windWest",city,world,pose,layer:.windField)
        var diagonal=pose;diagonal.yaw=0.66
        try camera.take("windRotated",city,world,diagonal,layer:.windField)
        try camera.take("upstream",city,world,pose,layer:.supplier,selection:city.town.lots[4].center)
    }
}
