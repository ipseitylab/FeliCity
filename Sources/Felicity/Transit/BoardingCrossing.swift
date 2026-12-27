import simd

/// A crosswalk can run through a cycle path behind an island, through two
/// cycle tracks between the bus and the sidewalk, or across local traffic
/// on the way to a median BRT platform. Coordinates follow the road axis.
struct BoardingCrossing {
    let lane:Int
    let strip:StripRange
    let delta,half:Float
    var direction:Float {Float(strip.strip.direction)}
    var line:Float {delta-direction*(half+1.5)}

    /// Only a road user approaching on the crossed strip must stop.
    /// Once inside the crossing it is safer to clear it than to stop there.
    func clearance(_ vehicle:StreetOccupancy.Body,call:StreetOccupancy.Body,sign:Int)->Float? {
        let along=call.heading*Float(sign)
        let path=dot((vehicle.position-call.position).plane,along)
        let gap=(line-path)*direction-vehicle.half.x
        guard abs(vehicle.position.y-call.position.y)<2.65,
              dot(along*direction,vehicle.heading)>0.6,gap >= -1.1,gap<=43 else{return nil}
        return max(0,gap-0.31)
    }

    func paint(from a:Float,to b:Float,at station:Float,
               _ stripe:(Float,Float,Float,Float)->Void) {
        let width=strip.strip.width
        let slots=max(1,Int(width/0.68))
        let spacing=width/Float(slots)
        func span(_ middle:Float,_ radius:Float)->V2? {
            let lo=max(a,station+middle-radius)
            let hi=min(b,station+middle+radius)
            if hi-lo<0.002 {return nil}
            return (V2(lo,hi)-a)/max(b-a,0.001)
        }
        if let t=span(delta,half) {
            for i in 0..<slots {
                let x=strip.left+spacing*(Float(i)+0.5)
                let r=min(0.219,spacing*0.31)
                stripe(x-r,x+r,t.x,t.y)
            }
        }
        if let t=span(line,0.154) {stripe(strip.left+0.13,strip.right-0.13,t.x,t.y)}
    }
}

extension Section {
    func crossings(_ dir:Int,rapid:Bool)->[BoardingCrossing] {
        guard custom,let slot=busLane(dir,mode:rapid ? .brt:.bus) else{return []}
        let platform=rapid ? brtBerth(dir):nil
        let sign=Float(dir)*(platform?.left==true ? -1:1)
        let rim=platform.map{$0.platform.center*sign+$0.platform.strip.width*0.5} ?? (offset(slot)*sign+widthOfLane(slot)/2)
        var result=[BoardingCrossing]()
        let slices=layout
        let order=sign>0 ? Array(slices.indices):Array(slices.indices.reversed())
        let delta:Float=rapid ? -16.5*sign:-4.36*sign
        for j in order where slices[j].center*sign>rim {
            let band=slices[j],role=band.strip.kind
            if role == .sidewalk || role == .pierReserve || role == .railTrack {break}
            if !role.active {continue}
            if !rapid && role != .nonMotor {break}
            let index=slices.prefix(j).filter{$0.strip.kind.active}.count
            result.append(BoardingCrossing(lane:index,strip:band,delta:delta,half:rapid ? 1.62:1.25))
        }
        return result
    }
}


extension StreetGraph {
    func raisedPlatform(_ road:Int,at point:V3)->Bool {
        guard !structures.isEmpty,let start=first[road],let n=size[road] else{return false}
        var best=Float.infinity,key=start
        for i in start..<start+n {
            let d=distance_squared(point,nodes[i].xyz)
            if d<best {best=d;key=i}
        }
        return structures.contains(key)
    }
}

extension StreetGraph {
    func watchPlatform(_ bus:StreetOccupancy.Body,near cars:borrowing StreetOccupancy,hold:(Int,Float)->Void) {
        guard lanes.lanes.indices.contains(bus.lane) else{return}
        let lane=lanes.lanes[bus.lane],rapid=lane.role == .brtLane
        guard let section=styles[lane.road],section.custom else{return}
        let crossings=section.crossings(lane.sign,rapid:rapid)
        guard !crossings.isEmpty,!rapid || !raisedPlatform(lane.road,at:bus.position) else{return}
        cars.nearby(bus.position,tiles:3) {other in
            guard other.id>0,other.id != bus.id,lanes.lanes.indices.contains(other.lane) else{return}
            let target=lanes.lanes[other.lane]
            guard target.road==lane.road else{return}
            for path in crossings where path.lane==target.number {
                if let gap=path.clearance(other,call:bus,sign:lane.sign) {hold(other.id,gap)}
            }
        }
    }
}
