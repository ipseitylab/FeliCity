import simd
import Foundation

/// Parallel parking follows the rear axle. The vehicle centre, which is used
/// for occupancy, moves sideways during steering. Its velocity alone is not
/// an accurate indication of the direction in which the bonnet is pointing.
struct KerbSteering:Codable,Equatable,Sendable {
    // (forward x, forward z, local distance along this access)
    var bearings:[V3]
    func valid(_ distance:Float)->Bool {
        guard (3...64).contains(bearings.count),bearings.first?.z==0,
              abs((bearings.last?.z ?? 0)-distance)<0.04 else{return false}
        var last:Float = -1
        for v in bearings {
            guard v.z>last,abs(v.x*v.x+v.y*v.y-1)<0.01 else{return false}
            last=v.z
        }
        return true
    }
    func forward(_ m:Float)->V2 {
        var l=0,h=bearings.count-1
        while h>l+1 {
            let k=(l+h)/2
            if bearings[k].z<m {l=k}else{h=k}
        }
        let a=bearings[l],b=bearings[h]
        let f=clamp((m-a.z)/max(0.001,b.z-a.z),0,1)
        return unit(lerp(V2(a.x,a.y),V2(b.x,b.y),f))
    }
}

extension ParkingIndex {
    func marked(_ key:Int,near point:V2)->ParkingBank? {
        guard key<0,allKeys.contains(key),let list=grid[Self.bin(point)] else{return nil}
        for i in list where sites[i].base==key && sites[i].kerb != nil {return sites[i]}
        return nil
    }
}

extension StreetGraph {
    /// Stop parallel to the space ahead, in the lane actually adjoining the
    /// stall. Reject any approach crossing a junction, closure or direction
    /// change. A denied trip leaves the old parking reservation intact.
    func parallelAnchor(_ site:ParkingBank,car:VehicleModel,profile:TravelProfile,
                        rules:[Int:Control],blocked:Set<Int>)->LanePosition? {
        guard let ref=site.kerb,let ids=lanes.byRoad[site.road],let point=roadDatum(site.road,ref.station),
              car.width+0.08<ref.width,car.long+0.69<KerbLot.length else{return nil}
        for k in ids {
            let run=lanes.runs[k],m=run.unwrap(ref.station)
            guard m>=run.lo,m<=run.hi else{continue}
            for id in run.lanes {
                let lane=lanes.lanes[id],direction=Float(lane.sign)
                guard lane.number==ref.lane,dot(point.axis,site.axis)*direction>0.95,
                      lanes.hasPassage(id,profile,rules,blocked) else{continue}
                let gap=abs(dot(site.center-point.position.plane,point.normal)-lane.offset)
                guard gap>1.26,gap<5.25 else{continue}
                let radius=clamp(car.long*0.92,3.2,5.1)
                let lead=max(car.long+0.5,sqrt(max(0,4*radius*gap-gap*gap)))-Self.settle(car)
                let advance=m+direction*lead
                let half=car.long/2+0.48
                guard min(m,advance)>run.lo+half,max(m,advance)<run.hi-half else{continue}
                return LanePosition(lane:id,station:advance)
            }
        }
        return nil
    }
    static func settle(_ car:VehicleModel)->Float {
        clamp((KerbLot.length-car.long)*0.38,0.19,0.72)
    }
}

extension Journey {
    @discardableResult mutating func parallelPark(_ bay:ParkingBank,car:VehicleModel,leaving:Bool)->Bool {
        guard let ref=bay.kerb,points.count>1 else{return false}
        let j=leaving ? 0:points.count-1,sign:Float=leaving ? 1:-1
        let road=points[j],axis=unit((points[j+(leaving ? 1:-1)]-road).plane)*sign
        let facing=bay.axis,p=bay.p
        guard dot(facing,axis)>0.953,dot(road.plane-p.plane,facing)>car.long*0.7 else{return false}
        let shift=StreetGraph.settle(car)
        let pivot=p-xyz(facing,ref.grade)*shift
        let rear=car.roadMode != nil ? 0.63:-CoachProfile(car).axles[0]
        let a=pivot.plane-facing*rear,d=road.plane-axis*rear
        let reach=distance(a,d)*0.397
        let b=a+facing*reach,c=d-axis*reach
        var path=[V3](),directions=[V2]()
        path.append(p);directions.append(facing)
        let n=28
        for i in 0...n {
            let t=Float(i)/Float(n),v=1-t
            let axle=Alignment.cubic(a,b,c,d,t)
            let tangent=unit((b-a)*v*v+(c-b)*(2*t*v)+(d-c)*t*t)
            let center=axle+tangent*rear
            let f=clamp(dot(center-pivot.plane,facing)/dot(road.plane-pivot.plane,facing),0,1)
            let pos=xyz(center,mixF(pivot.y,road.y,f))
            path.append(i==0 ? pivot:i==n ? road:pos)
            directions.append(tangent)
        }
        if !leaving {path.reverse();directions.reverse()}
        var meters:Float=0,steering=KerbSteering(bearings:[])
        for i in path.indices {
            if i>0 {meters+=distance(path[i-1],path[i])}
            let d=directions[i]
            steering.bearings.append([d.x,d.y,meters])
        }
        let cusp=steering.bearings[leaving ? 1:n].z
        let motion=AccessRun(lot:bay.base,start:0,end:meters,limit:1.82,
                             reverseStart:0,reverseEnd:cusp,singleGate:false,kerb:steering)
        guard motion.valid else{return false}
        var leg=Journey(points:path,roads:[bay.road],seconds:meters/1.34+0.8,
                        segments:Array(repeating:bay.road,count:path.count),
                        guide:Itinerary(user:guide?.user ?? .privateCar,distance:meters,access:[motion]))
        if leaving {leg.join(self);self=leg}else{join(leg)}
        return true
    }
}

extension Move {
    /// This is travel direction. Reversing flips it once more for the body.
    var kerbCourse:V2? {
        borrowing get {
            guard let run=activeAccess(),let samples=run.kerb else{return nil}
            let forward=samples.forward(distance-run.start)
            return run.backwards(distance) ? -forward:forward
        }
    }
    var kerbShift:Float? {
        borrowing get {
            guard let access=guide?.access else{return nil}
            for run in access where run.end>distance {
                guard run.kerb != nil,let cusp=run.reverseEnd else{continue}
                if distance<run.start {return run.start}
                if distance<cusp {return cusp}
            }
            return nil
        }
    }
}


extension ParkingIndex {
    func resite(_ ticket:SpaceBooking)->SpaceBooking? {
        guard ticket.key>0,let slot=byLot[ticket.key>>12] else{return nil}
        let bank=sites[slot],ordinal=ticket.key&4095
        guard bank.lot==ticket.garage,bank.drive != nil,ordinal<bank.count else{return nil}
        var update=bank.book(ordinal,to:ticket.lot,privateAccess:false)
        // The rate agreed on departure applies until the car arrives.
        update.price=ticket.price
        return update
    }
}

