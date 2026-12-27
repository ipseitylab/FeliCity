import Foundation
import simd
import Testing
import CivicCore
@testable import Felicity

struct PassengerInteriorTests {
    @Test func stockDoorSidesAndQuantization()throws {
        for type in VehicleGroup.busFleet.items {
            let mesh=CoachMesh(type,lod:1)
            let leaves=mesh.vertices.filter{(18...21).contains($0.normal.w)}
            #expect(leaves.contains{$0.point.x<0})
            #expect(leaves.contains{$0.point.x>0} == (type == .rapidBus))
            for leaf in leaves.prefix(50) {
                #expect(PackedCarVertex(leaf).unpacked.normal.w==leaf.normal.w)
            }
        }
        for type in VehicleGroup.railFleet.items {
            let leaves=CoachMesh(type,lod:1).vertices.filter{(1016...1023).contains($0.normal.w)}
            let keys=Set(leaves.map{Int(PackedCarVertex($0).unpacked.normal.w)})
            #expect(keys==Set(1016..<(1016+type.railDoors.count*2)))
            let full=PassengerInterior(9999,240,door:-1)
            let head=AutoInstance(type,interior:full),tail=AutoInstance(type,interior:full,flipped:true)
            #expect(head.motion.z == -524287 && tail.motion.z == 524287)
        }
    }

    @Test(arguments:[false,true])
    func approachAndDwell(_ island:Bool)throws {
        let land=flatLab(4)
        var plan=Plan(),s=Section.busRapidTransit(elevated:false)
        if island {s.parts=[Strip(.brtLane,direction:-1),Strip(.brtPlatform,width:5.7),Strip(.brtLane)]}
        try plan.make(.straight,[[-400,0],[450,0]],s,land)
        let net=try Network(plan,land:land),graph=StreetGraph(plan,net)
        var line=Line(id:1,mode:.brt,stops:[[-310,0],[5,0],[275,0]])
        try line.attachPosts(on:plan,network:net)
        for reverse in [false,true] {
            let trip=line.journey(graph,Town(),land,reverse:reverse,model:.rapidBus)
            let path=try #require(trip)
            let dir=reverse ? -1:1
            let platform=try #require(s.brtBerth(dir))
            let edge=platform.left != reverse ? platform.platform.right:platform.platform.left
            let i=try #require(path.stops.min()),z=path.points[i].z
            #expect(abs(abs(z-edge)-1.46)<0.01)
            #expect(abs(path.points[i+1].z-z)<0.01 && abs(path.points[i-1].z-z)<0.01)
            let d=zip(path.points,path.points.dropFirst()).reduce(Float.zero){$0+distance($1.0,$1.1)}
            #expect(abs((path.guide?.distance ?? 0)-d)<0.01)
            var driver=DriverState(id:34,dwell:1.25,stopIndex:1,riders:71)
            driver.departure=DepartureLoad(start:0,back:reverse,limit:142,cars:1,load:[3,71,0])
            let cabin=PassengerInterior.bus(driver,line,plan,.rapidBus,blend:1)
            #expect(cabin.fraction==0.5 && cabin.door==(island ? 1:-1))
            driver.dwell=0
            let closed=PassengerInterior.bus(driver,line,plan,.rapidBus,blend:1)
            #expect(closed.door==0 && closed.fraction==cabin.fraction)
            #expect(Int(abs(cabin.packed())) & 1023 == 512)
        }
    }
    @Test func longConsistReleasesOnlyDoorsAlongPlatform() {
        for model in [VehicleModel.rapid350,.urbanEMU] {
            let width:Float=model == .rapid350 ? 220:132
            var open=0,closed=0,partial=0
            model.consist(12) { car,offset,_,flipped in
                let mask=car.doorMask(offset,flipped:flipped,platform:width)
                if mask>0,mask != (1<<car.railDoors.count)-1 {partial+=1}
                for (i,door) in car.railDoors.enumerated() {
                    let p=offset+(flipped ? -door:door)
                    if mask & (1<<i) != 0 {
                        #expect(abs(p)+car.railDoorWidth/2<width/2)
                        open+=1
                    }else{closed+=1}
                }
            }
            #expect(open>0 && closed>0)
            if model == .rapid350 {#expect(partial>0)}
        }
    }
    @Test func railAnimationMapsToRunAndDirection()throws {
        let c=try StationInspection.junction()
        let line=try #require(c.town.lines.last)
        let t=try #require(line.dispatches)
        let clock=Double(line.phase(t,back:false))+Double(t.arrivals[1])+4
        let rail=c.town.rapid
        let trains=line.positions(rail,clock:clock)
        let train=try #require(trains.first(where:{$0.index==0}))
        #expect(train.station && train.speed==0 && train.door == -1 && train.ordinal==1)
        var view=RailManifest()
        let first=StationCall(FelCall(start:train.runPhase,line:Int32(line.id),back:0,stop:1,boarded:43,alighted:0,aboard:43,changing:0,waited:0,earned:0,spare:0))
        var returnTrip=first;returnTrip.aboard=27;returnTrip.back=1
        view.refresh([first,returnTrip],hour:t.hour,lines:[line.id:line])
        #expect(view.interior(train,line).fraction==43/Float(line.ratedCapacity))
        var other=train;other.reverse=true
        #expect(view.interior(other,line).fraction==27/Float(line.ratedCapacity))
        view.refresh([],hour:t.hour,lines:[line.id:line])
        #expect(view.interior(train,line).fraction==0)
    }
}

