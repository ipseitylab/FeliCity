import Foundation
import Testing
import simd
@testable import Felicity

@Test func motorcycleLeanAndTruckJointsAreBounded()throws {
    func body(_ sign:Float,_ speed:Float)->Move {
        let points=(0...80).map{j -> V3 in
            let a=Float(j-40)/40
            return V3(sign*23*(1-cos(a)),0,23*sin(a))
        }
        var move=Move(route:points,road:1,rate:speed,kind:0,length:46,destination:1,origin:2)
        move.cursor=41;move.distance=23
        return move
    }
    let right=body(1,9),left=body(-1,9),idle=body(1,0.09)
    #expect(right.bend(.courierMoto)<0 && left.bend(.courierScooter)>0)
    #expect(abs(right.bend(.courierMoto)+left.bend(.courierMoto))<0.0001)
    #expect(abs(left.bend(.courierScooter)-atan(Float(81)/(23*9.81)))<0.004)
    #expect(idle.bend(.courierScooter)==0)
    #expect(abs(body(1,17).bend(.courierMoto))<0.46)
    #expect(abs(left.bend(.link16))>0.023)
    #expect(abs(left.bend(.tractorTrailer))>0)
    #expect(left.bend(.cirrus)==0)
}
@Test func bodySectionsJoinAndTypographyClearsDoors()throws {
    for car in VehicleModel.cars+[.patrolSUV,.cabrioletPod] {
        let f=CoachProfile(car)
        for end:Float in [-1,1] {
            let face=Fascia(profile:f,end:end)
            for i in 0...30 {
                let x=Float(i)/15-1
                #expect(distance(face.point(x,1),f.top(end*f.halfLength,x))<0.00002)
            }
        }
        for i in 0...200 {
            let z=(Float(i)/100-1)*f.halfLength
            #expect(f.shoulder(z)>f.arch(z),"Inverted body on \(car.rawValue)")
            #expect(distance(f.canopy(z,0,1),f.side(z,1,1))<0.00001)
        }
    }
    for bus in VehicleGroup.busFleet.items {
        let body=CoachMesh(bus,lod:3)
        let doors:[Float]=bus.articulatedBus ? [6.664,0.53,-3.14,-6.614]:bus == .shuttle8 ? [2.84,-0.47]:[4.82,0.1,-4.814]
        let segments:[(Float,Float)]=bus.articulatedBus ? [(-8,-1.66),(-0.61,8)]:[(-bus.long/2,bus.long/2)]
        for (a,b) in segments {
            for right in [true,false] {
                if let p=body.signPanel(a,b,right:right,doors:doors){
                    #expect(body.busAxles.allSatisfy{abs($0-p.x)>p.y/2+0.601})
                    if right{#expect(doors.allSatisfy{abs($0-p.x)>p.y/2+0.73})}
                }
            }
        }
    }
}
@Test @MainActor func catalogueThumbnailsAndStringsCoverAllRoles()throws {
    let words=try Words()
    func verify(_ key:String) {
        for locale in [false,true]{#expect(!words.text(key,locale).hasPrefix("["),"missing \(key)")}
    }
    func photo(_ id:String)throws{
        let url=try #require(ArtCache.url(id))
        #expect(try Data(contentsOf:url).prefix(8)==Data([137,80,78,71,13,10,26,10]))
    }
    #expect(Set(FleetDuty.groups.flatMap{$0})==Set(FleetDuty.allCases))
    for task in FleetDuty.allCases {
        verify(task.rawValue);verify(task.tip)
        for v in task.choices {#expect(v.paints.contains(task.paint))}
    }
    for group in BuildingGroup.allCases{verify(group.label)}
    for group in VehicleGroup.allCases{verify(group.rawValue)}
    for item in BuildingAsset.all{verify(item.label);try photo(item.id)}
    for (alias,original) in [("district-financialCentre","finance"),("district-transitHeights","tower"),
                             ("servicePoint","snowDepot"),("evacuationHub","shelter"),
                             ("court-rowhouse","court-cottage"),("court-affordable","court-mixed")] {
        for size in BuildingEdition.allCases {
            let suffix="-"+size.rawValue
            try photo(alias+suffix)
            #expect(ArtCache.url(alias+suffix)==ArtCache.url(original+suffix))
        }
    }
    #expect(ArtCache.url("warehouse-district")==ArtCache.url("works-district"))
    for v in VehicleModel.allCases{
        verify(v.label);verify(v.power.rawValue)
        for coat in v.paints{
            verify(coat.title);try photo(StudioLight.portraitKey(v,coat))
        }
    }
    for kind in TransitKind.allCases{verify("lineType"+kind.rawValue)}
    for option in TransitBody.allCases{verify("vehicle_"+option.rawValue)}
    for service in CallKind.allCases{verify(service.rawValue)}
    for item in FleetClass.allCases {verify(item.label)}
    for item in EmissionRule.allCases{verify(item.label)}
    for item in TalentPlan.allCases{verify(item.label)}
}
