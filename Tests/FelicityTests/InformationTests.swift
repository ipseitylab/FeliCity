import Foundation
import CivicCore
import Testing
import simd
@testable import Felicity

struct InformationTests {
    @Test func longerAssignedCommutesReduceHomeSatisfaction() throws {
        let lab=try MotorLab([.apartment,.office,.retail])
        let workers=lab.city.people.filter{$0.home==1 && $0.employer>0}
        try #require(!workers.isEmpty)
        func satisfaction(_ seconds:Int32) throws -> Float {
            var city=lab.city
            let bookings=workers.map {
                FelRadioTrip(actor:Int32($0.number),origin:Int32($0.home),destination:Int32($0.employer),
                             depart:30,finish:seconds+30,mode:0,viaX:0,viaZ:0,first:FelRadioRide(),second:FelRadioRide())
            }
            for _ in 0..<24 {
                city.town.hour+=1
                city.town.recordWorkTravel(bookings,people:city.people)
                let reconciled=city.reconcilePeople(lab.graph,advance:true)
                try #require(reconciled)
            }
            return try #require(city.town.lots[0].pulse?.mean.y)
        }
        let short=try satisfaction(60),medium=try satisfaction(1800),long=try satisfaction(3600)
        #expect(short>medium && medium>long)
    }

    @Test func workTravelCountsOnlyDirectCommutesAndExpires() throws {
        let lab=try MotorLab([.apartment,.office,.retail])
        var city=lab.city
        let worker=try #require(city.people.first{$0.employer>0 && $0.home==1})
        let job=worker.employer,other=job==2 ? 3:2
        func journey(_ a:Int,_ b:Int,_ seconds:Int32,_ depart:Int32=10)->FelRadioTrip {
            FelRadioTrip(actor:Int32(worker.number),origin:Int32(a),destination:Int32(b),
                         depart:depart,finish:depart+seconds,mode:2,viaX:0,viaZ:0,
                         first:FelRadioRide(),second:FelRadioRide())
        }
        let trips=[journey(1,job,1200),journey(job,1,2400),journey(1,other,120),
                   journey(1,job,3000,-20),journey(1,job,0)]
        city.town.recordWorkTravel(trips,people:city.people)
        let sample=try #require(city.town.lots[0].workTravel)
        #expect(sample.seconds==1800 && sample.cost==0.5)
        #expect(city.town.lots[job-1].workTravel==sample)
        #expect(city.town.lots[other-1].workTravel==nil)
        #expect(WorkTravel(hour:0,seconds:7200).cost==1)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer {try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        let loaded=try WorldFile.read(url)
        #expect(loaded.town.lots[0].workTravel==sample)
        city.town.hour+=23
        city.town.recordWorkTravel([],people:city.people)
        #expect(city.town.lots[0].workTravel==sample)
        city.town.hour+=1
        city.town.recordWorkTravel([],people:city.people)
        #expect(city.town.lots.allSatisfy{$0.workTravel==nil})
    }

    @Test func transitCoverageRequiresScheduledBoarding() throws {
        let lab=try MotorLab([.apartment,.station])
        var town=lab.city.town
        let g=lab.graph
        let empty=town.coverage(g)[0]
        #expect(empty.station==0)
        var line=Line(id:1,mode:.bus,stops:[[-347,0],[347,0]])
        line.fleet=LineFleet()
        line.fleet?.first=7
        line.fleet?.last=20
        town.lines=[line]
        town.hour=8
        town.prepareTransit(graph:g)
        let active=town.coverage(g)[0]
        #expect(active.station>0.7)
        var city=lab.city
        city.town=town
        let layer=ServiceLayer.transit
        let openWindow=DistrictWindow(layer,city,revision:1)
        var field=FieldSamples(openWindow)
        field.survey(city,graph:layer.needsGraph ? g:nil)
        #expect(field.shapes.contains{$0.style.y==1})
        city.town.lines[0].enabled=false
        #expect(DistrictWindow(layer,city,revision:1) != openWindow)
        #expect(PassengerAccess.displayed(city.town,g).isEmpty)
        town.lines[0].enabled=false
        let stopped=town.coverage(g)[0]
        #expect(stopped.station==0)
        town.lines[0].enabled=true
        town.lines[0].direction = .inboundOnly
        let endOfLine=town.coverage(g)[0]
        #expect(endOfLine.station==0)
        town.lines[0].direction=nil
        town.hour=20
        let closed=town.coverage(g)[0]
        #expect(closed.station==0)
        town.hour=31
        let nextDay=town.coverage(g)[0]
        #expect(nextDay.station==active.station)
        #expect(town.lines[0].dispatches?.hour==8)
    }

    @Test func medicalAndRefuseCoverageFollowDispatchReadiness() throws {
        let lab=try MotorLab([.apartment,.clinic,.garbage])
        var town=lab.city.town
        for reliability:Float in [1,0,0.22,1] {
            town.lots[1].reliability=reliability
            town.lots[2].reliability=reliability
            let cover=town.coverage(lab.graph)[0]
            let fleet=ResponsePool(town,lab.graph,active:[])
            let ready=reliability>0.22
            #expect((cover.care>0)==ready)
            #expect((cover.collection>0)==ready)
            #expect((!fleet.bases.isEmpty)==ready)
        }
    }

    @Test func volumeShowsHourlyAssignmentsWithoutLiveVehicles() throws {
        let lab=try MotorLab([.apartment,.retail])
        var city=lab.city
        let g=lab.graph
        city.rig.camera=Camera(focus:[0,9,0],yaw:0.3,pitch:0.8,range:71)
        let key=DistrictWindow(.trafficLoad,city,revision:1)
        var field=FieldSamples(key)
        field.roads(city.town,g,traffic:Traffic())
        #expect(field.shapes.isEmpty)
        let assigned=LinkMeter(counts:[120,2,30,118])
        let flow=Array(repeating:assigned,count:g.lanes.runs.count)
        field.roads(city.town,g,traffic:Traffic(),flow:flow)
        #expect(!field.shapes.isEmpty)
        #expect(field.shapes.allSatisfy{$0.style.y==1})
        city.traffic.exactClock=1.3
        #expect(DistrictWindow(.trafficLoad,city,revision:1)==key)
        city.town.hour+=1
        #expect(DistrictWindow(.trafficLoad,city,revision:1) != key)
    }

    @Test func disabledOrUnstaffedRespondersDoNotPromiseService()throws {
        let lab=try MotorLab([.tower,.police,.fire,.courthouse,.prison],step:56)
        var town=lab.city.town
        let lot=town.lots[0]
        let police=ServiceLayer.police,fire=ServiceLayer.fire
        #expect(!police.source(town.lots[3]) && !police.source(town.lots[4]))
        let full=town.coverage(lab.graph)[0]
        #expect(police.quality(lot,full)>0.68 && fire.quality(lot,full)>0.68)
        town.lots[1].workers=0
        let reserve=town.coverage(lab.graph)[0]
        #expect(reserve.safety<full.safety && reserve.fire==full.fire)
        town.lots[1].reliability=0
        let dark=town.coverage(lab.graph)[0]
        #expect(police.quality(lot,dark)==0 && fire.quality(lot,dark)>0.68)
        #expect(police.reach(town.lots[1])?.health==0)
        town.lots[2].campus=CivicBuilding(serves:[2])
        let blocked=town.coverage(lab.graph)[0]
        #expect(blocked.safety==0 && blocked.fire==0)
    }
    @Test func callAndDataOverlayMatchTheServedPlot()throws {
        let town=try RadioTests().service([.voiceGSM,.municipalWiFi],people:844)
        let a=town.lots[1],b=town.lots[2]
        #expect(ServiceLayer.calls.source(a) && !ServiceLayer.internet.source(a))
        #expect(ServiceLayer.internet.source(b) && !ServiceLayer.calls.source(b))
        let voice=ServiceLayer.calls.quality(town.lots[0],Catchment())
        let data=ServiceLayer.internet.quality(town.lots[0],Catchment())
        #expect(voice>0.8 && data<0.39)
        let field=try #require(ServiceLayer.internet.reach(b))
        #expect(field.radius==ExchangeNode.municipalWiFi.profile.radius && field.health<0.4)
    }
    @Test func carriagewaysAreIndependentAndBinsRemainInRange()throws {
        let lab=try MotorLab([.apartment,.retail])
        var city=lab.city
        let g=lab.graph,lanes=g.lanes.lanes
        let k=try #require(lanes.firstIndex{$0.sign>0 && $0.role == .drive})
        var stopped=Move(route:[[-210,0,0],[210,0,0]],road:1,distance:210,rate:0,kind:0,length:420,
                         destination:2,origin:1,wait:90,model:.solace,cruise:12,progress:0.5)
        stopped.driver=DriverState(id:1)
        stopped.guide=Itinerary(user:.privateCar,segments:[.init(entry:k,exit:k,start:0,end:420,shiftStart:0,shiftEnd:0)],distance:420)
        city.traffic.running=[stopped]
        city.rig.camera=Camera(focus:[0,9,0],yaw:0.3,pitch:0.8,range:71)
        let key=DistrictWindow(.congestion,city,revision:1)
        var field=FieldSamples(key)
        field.roads(city.town,g,traffic:city.traffic)
        #expect(field.shapes.contains{$0.style.y<0.5})
        #expect(field.shapes.contains{$0.style.y>0.99})
        #expect(field.shapes.allSatisfy{$0.style.z==4})
        let slots=field.slots,last=try #require(slots.last)
        #expect(slots.count==1024 && last.x+last.y==UInt32(field.cells.reduce(0){$0+$1.count}))
        #expect(field.cells.allSatisfy{bucket in bucket.allSatisfy{Int($0)<field.shapes.count}})
        let n=field.shapes.count
        field.add([10000,7000],[9500,8000],radius:800,value:1,kind:1)
        #expect(n==field.shapes.count)
        city.rig.camera.focus.x+=5
        #expect(DistrictWindow(.congestion,city,revision:1)==key)
        city.traffic.exactClock=1.3
        #expect(DistrictWindow(.congestion,city,revision:1) != key)
        city.rig.camera.focus=V3(-15000,12,15888)
        let edge=DistrictWindow(.police,city,revision:1)
        #expect(edge.origin.x >= -16384 && edge.origin.y+edge.span<=16384)
    }
}
