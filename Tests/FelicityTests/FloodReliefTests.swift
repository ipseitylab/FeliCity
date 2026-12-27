import Testing
import Foundation
import simd
@testable import Felicity

struct FloodReliefTests {
    @Test func outfallWillNotFollowItsOwnFlood()throws {
        var land=flatLab(4.5)
        let p=V2(-180,30)
        Land.box(p,p,80){k,_ in land.water[k]=[1.3,0,0,0.131]}
        #expect(land.shorePoint(p,role:.riverOutfall,reach:128)==nil)
        var fitting=Engineering(tap:p)
        fitting.connectWater(.treatment,at:[0,0],on:land)
        #expect(fitting.tap==p && !fitting.automaticWater)
        let shore=V2(74,0)
        Land.box(shore,shore,24){k,_ in land.bed[k] = -2;land.water[k]=[2,0,0,0]}
        fitting.autoTap=true
        fitting.connectWater(.treatment,at:[0,0],on:land)
        let point=try #require(fitting.tap)
        #expect(point.x>0 && land.h(point)<0 && fitting.automaticWater)
    }
    @Test func sharingOneVolumeAndRecovery()throws {
        var l=try MotorLab([.power,.waterworks,.treatment,.apartment])
        let p=V2(-221,-77),key=Land.index(p)
        l.city.land.bed[key] = -2
        l.city.land.water[key]=[2,0,0,0]
        var service=ServiceDispatch(l.graph,l.city.town)
        service.spills=[(p,19_000_000,0.12,true,0),(p,19_000_000,0.12,true,0)]
        service.bill.discharged=38_000_000
        service.routeEffluent(l.city.land,untreated:0)
        let out=service.surface.reduce(Int64(0)){$0+$1.amount}
        #expect(out>0 && out<3_000_000 && out==service.bill.discharged)
        #expect((service.bill.reclaimed ?? 0)+out==38_000_000)
        for order in service.surface {l.city.land.meterWater(order)}
        #expect(l.city.land.depth(p)<2.188 && l.city.land.depth(p)>2.18)
        let previous=l.city.land.water[key]
        var next=ServiceDispatch(l.graph,l.city.town)
        next.spills=service.spills
        next.bill.discharged=31_000_000
        next.routeEffluent(l.city.land,untreated:0)
        for order in next.surface {l.city.land.meterWater(order)}
        #expect(abs(previous.x-l.city.land.water[key].x)<0.00001)
    }
    @Test func drainageUsesRealSewerCapacity()throws {
        var l=try MotorLab([.power,.waterworks,.treatment,.apartment])
        l.city.town.lots[1].plant=Engineering(intake:.well)
        l.city.town.lots[2].plant=Engineering(treatment:.inlandTreatment)
        let p=l.city.town.lots[3].center
        let index=Land.index(p)
        l.city.land.water[index]=[1.8,0,0,0.04]
        let original=l.city.land.water[index]
        var measured:Int64=0
        for i in 1...12 {
            l.city.town.hour=i
            try l.city.town.assess(l.graph,land:l.city.land)
            let bill=try #require(l.city.town.reports)
            #expect(bill.residual==0 && bill.bands.allSatisfy{$0.residual==0} && bill.endingSewage>=0)
            measured+=bill.runoff ?? 0
            l.city.applyIntakes()
            let recovered=Double(original.x-l.city.land.water[index].x)*16
            #expect(abs(recovered-Double(measured)*0.000001)<0.00001)
        }
        #expect(measured>0 && l.city.land.water[index].w<original.w)
        l.city.town.lots[2].plant?.capacity=0
        l.city.town.lots[1].plant?.capacity=0
        l.city.land.water[index]=original
        l.city.town.hour=24
        try l.city.town.assess(l.graph,land:l.city.land)
        l.city.applyIntakes()
        #expect(l.city.land.water[index]==original)
    }
}
