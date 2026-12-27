import Foundation
import simd

struct KerbObstruction:Sendable,Codable,Equatable {
    var position:V3,axis:V2,half:V2
    var road:Int
    init(_ car:Parking) {
        position=car.pose.xyz3;axis=V2(car.pose.w,car.attitude.x)
        road=car.road
        half=V2(car.model?.long ?? 4.65,car.model?.width ?? 1.91)*0.5
    }
}
extension Section {
    /// Positive distance from centre, measured on the driver's right.
    /// Reject side roads behind rail tracks, greenery and cycle lanes.
    func plainKerb(_ side:Int)->Float? {
        guard kind == .street || kind == .avenue,profile != .tunnel,profile != .bridge,
              !barrier else{return nil}
        let outer=side>0 ? count-1:0
        let inner=outer-side
        guard (0..<count).contains(inner),role(outer) == .drive,role(inner) == .drive,
              sign(outer)==side,sign(inner)==side,laneControl?[outer]?.tidal==nil,laneControl?[inner]?.tidal==nil else{return nil}
        if custom {
            let x=traveling[outer]
            let w=Float(side)
            let end=x.center*w+x.strip.width*0.5
            let y=traveling[inner]
            guard x.strip.width>=3.1,
                  abs(end-x.strip.width-y.center*w-y.strip.width*0.5)<0.005,
                  !layout.contains(where:{$0.center*w>end && $0.strip.kind != .sidewalk}) else{return nil}
            return end
        }
        return asphalt*0.5
    }
}
extension StreetGraph {
    /// Measure from the lane join, including the runout of the driveway
    /// curve. Measuring from the building gate can overstate the space
    /// available to a departing vehicle by almost five metres.
    func constrictsDeparture(_ address:Int,gate:V2,number:Int,obstacle:V3,axis:V2,
                             halfLength:Float,departingHalf:Float=2.93)->Bool {
        guard let anchor=gateStation(address,number:number,near:gate,leaving:true) else{return false}
        let lane=lanes.lanes[anchor.lane]
        let join=lanePoint(lane,at:anchor.station,offset:lane.offset)
        guard abs(join.y-obstacle.y)<2.65 else{return false}
        let gap=dot((obstacle-join).plane,axis)
        return gap > -halfLength-departingHalf && gap < halfLength+departingHalf+8.15
    }
    /// An unmarked stop belongs to no parking bank. Encode road, side and
    /// longitudinal cell in a separate namespace within the street ledger.
    func unmarkedStop(_ target:Lot,town:Town,occupied:Set<Int>,inventory:ParkingIndex,
                      width:Float,length:Float)->SpaceBooking? {
        let road=target.road
        guard let i=address(target),let style=styles[road],width<=2.19,length<=5.82,
              !structures.contains(i),town.incidents[road]==nil else{return nil}
        let sign=dot(target.center-nodes[i].xyz.plane,nodes[i].normal)>=0 ? 1:-1
        guard let edge=style.plainKerb(sign) else{return nil}
        let side=Float(sign)
        let left=sign>0 ? 1:0
        let book=(road<<32)+(122<<24)+left
        for r in lanes.corridors(i,road:road) {
            let run=lanes.runs[r]
            if town.frontageIncidents != nil {
                let limits=policies(town).incidents
                if run.lanes.contains(where:{lanes.lanes[$0].sign==sign && limits.slow.contains($0)}) {continue}
            }
            let station=run.unwrap(lanes.station[i])
            guard run.parking(sign),run.hi-run.lo>60,run.length>0 else{continue}
            for j in [0,-1,1,-2,2,-3,3] {
                let cell=Int((station/14).rounded())+j
                let d=Float(cell)*14
                guard cell>0,d>=run.lo+28,d<=run.hi-28 else{continue}
                let key=book+(cell<<1)
                if (-2...2).contains(where:{occupied.contains(-(key+$0*2))}) {continue}
                let x=d.truncatingRemainder(dividingBy:run.length)
                guard let a=roadDatum(road,x),!a.structure,abs(a.grade)<0.094,
                      let begin=roadDatum(road,x-4.5),let end=roadDatum(road,x+4.5),
                      dot(begin.normal,end.normal)>0.987 else{continue}
                let lane=side*(edge-width*0.5-0.167)
                let across=blends[road]?.sample(x)?.offset(lane) ?? lane
                if abs(across-lane)>0.1 {continue}
                let point=a.position+xyz(a.normal*across,0.112)
                guard distance_squared(point.plane,target.center)<58*58,
                      abs(dot(target.curbPoint-point.plane,a.axis))>14.2,
                      !town.lines.contains(where:{!$0.mode.passengerRail && $0.stops.contains{distance_squared($0,point.plane)<13*13}})
                else{continue}
                // Use the index of actual aprons so a car cannot block
                // a driveway just because the building centroid is set back.
                let bin=ParkingIndex.bin(point.plane)
                var blocked=false
                for y in -1...1 {for k in -1...1 {
                    for b in inventory.grid[bin+y*4096+k] ?? [] {
                        let site=inventory.sites[b]
                        if site.road != road || dot(site.center-a.position.plane,a.normal)*side<0 {continue}
                        let gate=site.drive?.curbPoint ?? site.center
                        let space=dot(gate-point.plane,a.axis)*side
                        if space > -13.6 && space<16.8 {blocked=true;break}
                        if space <= -13.6 && space > -23,
                           constrictsDeparture(site.at,gate:gate,number:sign>0 ? style.count-1:0,
                                               obstacle:point,axis:a.axis*side,halfLength:length*0.5) {
                            blocked=true;break
                        }
                        if let drive=site.drive,drive.layout.through {
                            for x in [drive.layout.entryX,drive.layout.exitX] {
                                let opening=drive.base.plane+drive.axis*x
                                if abs(dot(opening-point.plane,a.axis))<14.2 {blocked=true;break}
                            }
                        }
                    }
                }}
                if blocked {continue}
                let location=SpaceBooking(key:-key,lot:target.id,road:road,position:point,
                  facing:a.axis*side,price:0,garage:0,point:a.node,hide:false,grade:a.grade*side,unmarked:true)
                if layBy(location.key) != nil {return location}
            }
        }
        return nil
    }
    func fitsKerb(_ key:Int,_ p:V3,_ width:Float)->Bool {
        guard let stop=layBy(key),lanes.lanes.indices.contains(stop.lane) else{return false}
        let lane=lanes.lanes[stop.lane],side=Float(lane.sign)
        let line=lanes.runs[lane.corridor]
        guard line.length>0,let edge=styles[lane.road]?.plainKerb(lane.sign) else{return false}
        let x=(stop.station+side*8.25).truncatingRemainder(dividingBy:line.length)
        guard let station=roadDatum(lane.road,x),!station.structure else{return false}
        let offset=side*(edge-width*0.5-0.167)
        let position=station.position+xyz(station.normal*(blends[lane.road]?.sample(x)?.offset(offset) ?? offset),0.112)
        return distance_squared(p,position)<0.28*0.28
    }
    func layBy(_ key:Int,leaving:Bool=false)->LanePosition? {
        guard key<0,key != Int.min,(-key>>24)&255==122 else{return nil}
        let number = -key,road=number>>32
        let sign=(number&1)==1 ? 1:-1
        let position=Float((number&0xffffff)>>1)*14
        guard let range=lanes.byRoad[road],let style=styles[road],style.plainKerb(sign) != nil else{return nil}
        let lane=sign>0 ? style.count-1:0
        for r in range {
            let line=lanes.runs[r]
            guard line.parking(sign),position>line.lo+12,position<line.hi-12,
                  let k=line.lanes.first(where:{lanes.lanes[$0].number==lane}),
                  !lanes.lanes[k].sealed else{continue}
            return LanePosition(lane:k,station:position+Float(leaving ? sign:-sign)*8.25)
        }
        return nil
    }
}
extension Traffic {
    mutating func releaseObstruction(_ key:Int) {
        obstructed?.removeValue(forKey:key)
        if obstructed?.isEmpty==true {obstructed=nil}
    }
    func detourParking(_ person:Resident,_ origin:Lot,_ goal:Lot,_ habits:RoadHabits,
                       _ g:StreetGraph,_ town:Town,_ index:ParkingIndex,_ inventory:BayInventory,
                       _ model:VehicleModel,first:SpaceBooking?)->SpaceBooking? {
        guard person.years>=18,model.roadMode==nil,person.home != goal.id,goal.housing==0,
              goal.kind.category != 3,!goal.damaged else{return nil}
        var pressure:Float=1
        if let first {
            let meters=distance(goal.center,first.position.plane)
            pressure=first.garage==goal.id && first.price==0 ? 0:clamp(meters/112+Float(first.price)/520,0,1)
        }
        let seed=RoadHabits.seed(person.number,goal.road,town.hour)
        let draw=hashF(seed)
        guard draw<habits.probability(.illegalParking,pressure:pressure,camera:false,patrol:false),
              let ticket=g.unmarkedStop(goal,town:town,occupied:inventory.busy,inventory:index,
                                        width:model.width,length:model.long) else{return nil}
        let zone=town.jurisdiction(ticket.position.plane,fallback:goal.district)
        let law=town.cyclePolicy(zone)
        let camera=law.cameras && town.watch?.hasView(goal.road,at:ticket.position)==true
        let patrol=law.airWatch && running.contains{$0.driver?.patrolBase != nil &&
                                                    distance_squared($0.position,ticket.position)<275*275}
        if draw>=habits.probability(.illegalParking,pressure:pressure,camera:camera,patrol:patrol) {return nil}
        return ticket
    }
}

extension Traffic {
    /// A property can open or move after a car has parked. Route an affected
    /// departure directly into the next legal lane, instead of applying a
    /// second lateral offset on top of a planned lane change. The normal
    /// driveway yield and moving-traffic gap checks still guard the new join.
    func planDeparture(_ drive:PropertyDrive,at address:Int,car:VehicleModel,graph g:StreetGraph,
                       profile:inout TravelProfile,rules:[Int:Control],closed:Set<Int>)->Bool {
        guard let stops=obstructed,!stops.isEmpty,g.nodes.indices.contains(address),
              profile.user == .privateCar else{return true}
        let point=drive.curbPoint,road=g.nodes[address].road
        let normal=g.nodes[address].normal
        let sign=dot(point-g.nodes[address].xyz.plane,normal)<0 ? -1:1
        guard let style=g.styles[road],style.plainKerb(sign) != nil else{return true}
        let number=sign>0 ? style.count-1:0
        for stop in stops.values where stop.road==road && distance_squared(stop.position.plane,point)<64*64 {
            guard dot(stop.axis,-perp(normal))*Float(sign)>0.86,
                  g.constrictsDeparture(address,gate:point,number:number,obstacle:stop.position,axis:stop.axis,
                                        halfLength:stop.half.x,departingHalf:car.long*0.5) else{continue}
            guard let outer=g.gateStation(address,number:number,near:point,leaving:true),
                  let inner=g.gateStation(address,number:number-sign,near:point,leaving:true) else{return false}
            let a=g.lanes.lanes[outer.lane],b=g.lanes.lanes[inner.lane]
            guard a.change,b.change,a.sign==sign,b.sign==sign,b.role == .drive,
                  abs(a.offset-b.offset)<4.6,
                  g.lanes.hasPassage(outer.lane,profile,rules,closed),
                  g.lanes.hasPassage(inner.lane,profile,rules,closed) else{return false}
            let join=g.lanePoint(b,at:inner.station,offset:b.offset)
            let source=drive.approach?.first ?? drive.project(drive.layout.driveFront)
            guard !stops.values.contains(where:{other in
                guard other.road==road,abs(other.position.y-join.y)<2.65 else{return false}
                let delta=(other.position-join).plane
                return abs(dot(delta,stop.axis))<other.half.x+car.long*0.5+1.8 &&
                       abs(cross2(delta,stop.axis))<other.half.y+car.width*0.5+0.26
            }),canExitDriveway(from:source,at:join) else{return false}
            profile.originLane=b.number
            profile.startOn=inner
            return true
        }
        return true
    }
}
