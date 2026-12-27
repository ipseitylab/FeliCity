import Foundation
import simd
import Testing
@testable import Felicity

struct RadioTests {
    func service(_ modes:[ExchangeNode],people:Int=420,fibre:Bool=true,dist:Float=71,power:Bool=true)throws->Town {
        let lab=try MotorLab([.tower]+modes.map{_ in Use.telecom},step:55)
        var t=lab.city.town,g=lab.graph
        t.hour=20;t.treaties=GridExchange(road:1,powerBuy:power ? 90000:0,waterBuy:2200)
        t.lots[0].customization=PropertyRules(housing:people)
        t.lots[0].residents=people
        for (index,tech) in modes.enumerated(){
            let i=index+1
            t.lots[i].edition=tech.grade
            t.lots[i].plant=Engineering(transceiver:tech)
            t.lots[i].center=t.lots[0].center+V2(dist,Float(index*16))
        }
        if !fibre {
            g.routing.fibre=Array(repeating:false,count:g.routing.count)
            g.routing.peers=[:]
            for i in g.routing.ducts.indices {g.routing.ducts[i].data=0}
        }
        t.reconcile()
        try t.assess(g,land:lab.city.land)
        try t.validate()
        return t
    }
    @Test func coverageCapacityAndNoNetworkShortcuts()throws {
        let base=try service([.voiceGSM],dist:2700)
        let voice=try #require(base.lots[0].delivery?.network)
        #expect(voice.speech>0.85 && voice.connections==0 && voice.throughput==0)
        #expect(base.lots[0].delivery?.signal==0)
        let far=try service([.urbanNR,.packetUMTS,.satelliteEarth,.municipalWiFi],dist:2700)
        #expect(far.lots[0].delivery?.network?.serving==0)
        let fast=try service([.urbanNR])
        let mobile=try service([.packetUMTS])
        let sky=try service([.satelliteEarth],fibre:false)
        let a=try #require(fast.lots[0].delivery?.network)
        let b=try #require(mobile.lots[0].delivery?.network)
        let c=try #require(sky.lots[0].delivery?.network)
        #expect(a.throughput>c.throughput && c.throughput>b.throughput && b.throughput>0)
        #expect(c.connections>0.9 && c.speech==0 && sky.reports?[.telemetry].used==0)
        #expect(try service([.urbanNR],fibre:false).lots[0].delivery?.signal==0)
        #expect(try service([.satelliteEarth],fibre:false,power:false).lots[0].delivery?.signal==0)
        #expect(try service([.urbanNR],dist:830).lots[0].delivery?.signal==0)
        #expect(fast.reports?[.telemetry].residual==0 && (fast.reports?[.telemetry].used ?? 0)>0)
    }
    @Test func saturationSpillsToNextSiteWithoutDoubleCountingVoice()throws {
        let few=try service([.municipalWiFi],people:400)
        let many=try service([.municipalWiFi,.municipalWiFi,.municipalWiFi,.voiceGSM],people:400)
        let a=try #require(few.lots.first?.delivery?.network)
        let b=try #require(many.lots.first?.delivery?.network)
        #expect(a.connections<0.45 && b.connections>0.98)
        #expect(a.speech==0 && b.speech>0.97)
        let meters=many.lots.compactMap(\.transmitter)
        #expect(meters.allSatisfy{$0.clients<=$0.limit && $0.requests>=$0.clients && $0.valid})
        let initial=try #require(few.lots[1].transmitter)
        #expect(initial.clients==initial.limit && initial.requests>initial.limit)
        let shared=try service([.urbanNR],people:650)
        let report=try #require(shared.reports?.connectivity)
        #expect(report.devices==report.online && report.speech==report.online)
        #expect(shared.lots[1].transmitter?.clients==report.devices)
        #expect(shared.lots[0].delivery?.network?.serving==2)
    }
    @Test func hillShadowAndDistrictRestrictions()throws {
        var lab=try MotorLab([.tower,.telecom],step:310)
        lab.city.town.treaties=GridExchange(road:1,powerBuy:90000,waterBuy:2200)
        lab.city.town.lots[1].plant=Engineering(transceiver:.urbanNR)
        try lab.city.town.assess(lab.graph,land:lab.city.land)
        let initial=try #require(lab.city.town.lots[0].delivery?.network?.throughput)
        lab.city.land.paint(.raise,from:[-192,25],to:[-192,50],radius:57,strength:150)
        try lab.city.town.assess(lab.graph,land:lab.city.land)
        let sheltered=try #require(lab.city.town.lots[0].delivery?.network?.throughput)
        #expect(initial>0 && sheltered<initial*0.6)
        lab.city.town.lots[1].campus=CivicBuilding()
        lab.city.town.lots[1].campus?.serves=[1]
        try lab.city.town.assess(lab.graph,land:lab.city.land)
        #expect(lab.city.town.lots[0].delivery?.network?.serving==0)
    }
}
