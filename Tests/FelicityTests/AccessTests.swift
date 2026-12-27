import Testing
import Foundation
import simd
@testable import Felicity

@Test func publicLaneToEveryParkingSpace()throws {
    var lot=BuildingAsset(.garage,.district).makeLot(id:8,at:[176.3,29],axis:unit([0.14,0.68]),road:3,index:1,born:-24)
    for style in ParkingFacility.allCases {
        lot.parking=ParkingModule(type:style)
        let drive=PropertyDrive(lot,ground:3.2)
        let p=drive.project([0,0,16]),axis=drive.axis
        for i in 0..<lot.spaces {
            let point=drive.berth(i),local=drive.layout.parking(i)
            var arrival=Journey(points:[p-xyz(axis*11,0),p],roads:[3],seconds:2,
                                segments:[3,3],guide:Itinerary(user:.privateCar,distance:11))
            arrival.enter(drive,slot:i)
            let last=try #require(arrival.points.last)
            #expect(distance(last,point.position)<0.001)
            #expect(arrival.points.count==arrival.segments.count)
            let path=try #require(arrival.guide)
            try path.validate()
            let measured=zip(arrival.points,arrival.points.dropFirst()).reduce(Float(0)){$0+distance($1.0,$1.1)}
            #expect(abs(path.distance-measured)<0.006)
            #expect(Plot(lot).contains(last.plane))
            if drive.layout.visibleParking {
                #expect(dot(unit((last-arrival.points[arrival.points.count-2]).plane),point.heading)>0.934)
            }
            var departure=Journey(points:[p,p+xyz(axis*11,0)],roads:[3],seconds:2,segments:[3,3],
                                  guide:Itinerary(user:.privateCar,distance:11))
            departure.leave(drive,slot:i)
            #expect(departure.points.first==point.position)
            let access=try #require(departure.guide?.access?.first)
            #expect(access.valid && access.lot==8)
            if drive.layout.visibleParking {
                #expect(access.backwards(0) && !access.backwards(access.end))
                #expect(dot(point.heading,unit((departure.points[0]-departure.points[1]).plane))>0.94)
                #expect(dot(point.heading,drive.basis(local.heading))>0.999)
            }else{
                #expect(point.position.y<drive.base.y-2.6)
            }
            var joined=arrival
            joined.join(departure)
            let plan=try #require(joined.guide)
            try plan.validate()
            #expect(plan.access?.count==2)
            #expect(abs((plan.access?.last?.start ?? -1)-path.distance)<0.0001)
        }
    }
}


@Test func curbAccessControlledByFootprintAndRoad()throws {
    let lot=BuildingAsset(.cottage,.district).makeLot(id:42,at:[7.5,9.5],axis:unit([-0.84,0.34]),road:5,index:2,born:-8)
    var idx=EstateIndex()
    let drive=PropertyDrive(lot,ground:12)
    idx.connect(lot,drive.layout)
    let entry=drive.project(drive.layout.driveFront).plane+drive.outward*2.61
    #expect(idx.entrance(entry,road:5))
    #expect(!idx.entrance(entry,road:6))
    #expect(!idx.entrance(entry+lot.tangent*6,road:5))
    #expect(!idx.entrance(lot.center,road:5))
    #expect(lot.buildingGrade(12,street:8)<=8.32)
    #expect(lot.buildingGrade(4,street:8)>=7.56)
}

@Test func accessSurvivesDetourAndSiteTransfer()throws {
    let lab=try MotorLab([.garage,.cottage,.office])
    var town=lab.city.town
    town.lots[0].parking=ParkingModule(type:.surfaceLot)
    var index=ParkingIndex(graph:lab.graph,town:town,land:lab.city.land)
    let garage=try #require(index.byLot[1])
    let permit=index.sites[garage].book(8,to:2,privateAccess:true)
    let color=Float(0x771324)
    var traffic=Traffic()
    traffic.parked[permit.key]=Parking(pose:V4(permit.position,permit.facing.x),attitude:V4(permit.facing.y,color,0,0),
        road:permit.road,release:19,owner:16,address:permit.point,model:.swiftback,hidden:false)
    traffic.parkingLedger=GarageLedger(owners:[16:permit.key],tickets:1)
    town.lots[0].center.x+=19
    index=ParkingIndex(graph:lab.graph,town:town,land:lab.city.land)
    traffic.dropInvalidBays(index,town:town)
    let moved=try #require(traffic.parked[permit.key])
    #expect(moved.pose.x==permit.position.x+19 && moved.owner==16)
    #expect(traffic.garages.tickets==1 && traffic.garages.earned==0)
    var path=Itinerary(user:.privateCar)
    let end=LaneEnd(road:1,lane:0,along:1)
    path.gates=[SignalGate(junction:0,link:0,source:end,target:end,turn:.through,line:22,exit:40,fee:0)]
    path.distance=152
    path.access=[AccessRun(lot:1,start:0,end:13,limit:2.1),
                 AccessRun(lot:2,start:127,end:152,limit:2.1,reverseStart:133,reverseEnd:140)]
    let next=path.suffix(after:0)
    try next.validate()
    #expect(next.access?.count==1 && next.access?.first?.lot==2)
    #expect(next.access?.first?.backwards(96)==true)
}
