import Foundation
import Testing
import simd
@testable import Felicity

struct CurbApronTests {
    @Test(arguments:[Float(-1),1])
    func returnWingsAndLevelThroughWalk(_ side:Float)throws {
        var s=Section.preset(.street)
        s.customize()
        var walk=Strip(.sidewalk,width:3.85),park=Strip(.parking)
        walk.paint=0xb9a686
        park.paint=0x514333
        s.parts=[walk,park,Strip(.drive,direction:-1),Strip(.green),Strip(.drive),park,walk]
        var plan=Plan()
        try plan.make(.straight,[[-220,0],[220,0]],s,flatLab())
        let road=try #require(plan.roads.first)
        let lot=BuildingAsset(.mixed,.regional).makeLot(id:10,at:[13.8,(s.half+15.9)*side],
                    axis:[-side,0],road:road.id,index:1,born:-8)
        let net=try Network(plan)
        var cache=EstateIndex(),ribbon=RoadRibbon(road,net,net.fitted(road),[],fine:false)
        cache.connect(lot,lot.drivePlan)
        ribbon.splitCurbs(road,cache)
        let openings=lot.drivePlan.gates
        var previous:Float=0,minHeight:Float=1,wings=0,length:Float=0
        var bank=Neighborhood()
        for i in 1..<ribbon.path.count {
            let a=ribbon.path[i-1].plane,b=ribbon.path[i].plane
            let apron=CurbApron(road:road.id,section:s,estates:cache,a:a,b:b,na:ribbon.normals[i-1],nb:ribbon.normals[i])
            #expect(apron.level(-side) == .zero)
            let grade=apron.level(side)
            #expect(abs(grade.x-previous)<0.068)
            previous=grade.y
            if grade.x != grade.y {wings+=1}
            if apron.openings>0 {length+=distance(a,b)}
            if apron.sides==0 {continue}
            let range=bank.strips(s,slope:apron)
            let strips=bank.profile[range]
            #expect(strips.contains{PavementFinish.swatch($0.surface.x)==park.paint})
            #expect(strips.contains{PavementFinish.swatch($0.surface.x)==0x638249})
            let dropped=strips.filter{$0.surface.y<0}
            #expect(dropped.count==5)
            let edge=try #require(dropped.first),flat=try #require(dropped.dropLast().last)
            let curb=V2(edge.ends.w,edge.surface.z)
            minHeight=min(minHeight,curb.x,curb.y)
            let end=V2(-1-flat.surface.y,flat.surface.z)
            #expect(distance(end,V2(repeating:0.18))<0.001)
            #expect(PavementFinish.swatch(flat.surface.x)==walk.paint)
            #expect(distance(curb,V2(repeating:0.18)-grade*0.139)<0.001)
        }
        #expect(wings>=openings.count*2)
        let target=openings.reduce(Float(0)){$0+2*($1.half+CurbApron.gutter)}
        #expect(abs(length-target)<0.05)
        #expect(abs(minHeight-0.041)<0.001)
    }

    @Test func pairedLobbiesAndObliqueRampsKeepFurnishingsClear() {
        let kinds:[Use]=[.mixed,.apartment,.office,.retail,.affordable,.department,.tower]
        for use in kinds { for edition in BuildingEdition.allCases {
            for id in [1,2,4,9] {
                let lot=BuildingAsset(use,edition).makeLot(id:id,born:0)
                let garage=lot.drivePlan
                let clear=garage.clearForecourt
                let shape=Exterior(BuildingForm(lot,12))
                for p in shape.trees where p.y<0.6 && p.z>garage.d-2.7 {
                    #expect(p.x+0.99<=clear.x || p.x-0.99>=clear.y)
                    #expect(abs(p.x)+0.99<garage.w)
                }
                var spec=BuildingForm(BuildingAsset(.garage,.local))
                spec.drive=garage
                let gate=Exterior(spec)
                #expect(!gate.lamps.isEmpty)
                #expect(gate.trim.contains{$0.w < -512})
                if garage.through {
                    #expect(gate.envelope.contains{$0.w==Float(Finish.stripe)})
                }
            }
        }}
    }
}
