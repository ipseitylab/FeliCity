import simd

extension Lot {
    /// The shared gate of an interior campus has priority over the centroid
    /// of a building that may be many blocks away from its access street.
    var curbPoint:V2 {
        if let head=wing?.approach?.first {return head.plane}
        let plan=drivePlan
        return plan.through ? center:center+tangent*plan.mouthX
    }
}
extension PropertyDrive {
    var curbPoint:V2 {approach?.first?.plane ?? base.plane+axis*layout.mouthX}
}

extension StreetGraph {
    /// Map a delivery or passenger exchange to its actual one-way forecourt,
    /// including the far side of a one-way street. A home/depot movement uses
    /// its own ramp, which can be distinct from the public loop.
    func curb(_ lot:Lot,at address:Int,leaving:Bool,parking:Bool=false)->V2 {
        if let gate=lot.wing?.approach?.first {return gate.plane}
        let layout=lot.drivePlan
        guard nodes.indices.contains(address),let s=styles[nodes[address].road] else{return lot.curbPoint}
        let normal=nodes[address].normal
        let side=dot(lot.center-nodes[address].xyz.plane,normal)>0 ? 1:-1
        let signs=(0..<s.count).filter{s.role($0) == .drive}.map(s.sign)
        let flow=signs.contains(side) ? side:signs.first ?? side
        let heading = -perp(normal)*Float(flow)
        let reverse=dot(heading,lot.tangent)>0
        let x=parking ? layout.mouthX:layout.gateOffset(leaving:leaving,reverse:reverse)
        return lot.center+lot.tangent*x+perp(lot.tangent)*layout.d
    }
    /// Find a legal lane on the frontage side. A blocked or reversed kerb
    /// lane can fall back to the next compatible lane of the same roadway.
    /// Never let an A* cost heuristic choose the opposite carriageway.
    func frontage(_ index:Int,near point:V2,for profile:TravelProfile,rules:[Int:Control],closed:Set<Int>)->Int? {
        guard nodes.indices.contains(index) else{return nil}
        let at=nodes[index]
        guard let style=styles[at.road],style.count>0 else{return nil}
        let side=dot(point-at.xyz.plane,at.normal)
        let right=side>=0
        let sign=right ? 1:-1
        let roles=style.custom ? style.traveling:[]
        let hasBoth=style.way == .both && !style.custom ? style.lanes>1 :
            (0..<style.count).contains(where:{style.sign($0)<0 && style.role($0) == .drive}) &&
            (0..<style.count).contains(where:{style.sign($0)>0 && style.role($0) == .drive})
        var result:Int?,best = -Float.infinity
        let layout=style.custom ? style.layout:[]
        var limit:Float?
        // An isolated service road cannot jump an intervening raised divider.
        var motor=false
        for k in 0..<layout.count {
            let strip=layout[right ? layout.count-1-k:k]
            if strip.strip.kind == .drive {motor=true}
            if motor && (strip.strip.kind == .green || strip.strip.kind == .pierReserve || strip.strip.kind == .railTrack) {
                limit=strip.center;break
            }
        }
        let curbBound = abs(side)>0.25
        if curbBound && style.custom && style.curbLine(sign)==nil && !profile.user.isBus &&
           profile.user != .cyclist && profile.user != .electricCycle {return nil}
        for run in lanes.corridors(index,road:at.road) {
            for k in lanes.runs[run].lanes {
                let lane=lanes.lanes[k]
                guard lanes.hasPassage(k,profile,rules,closed) else{continue}
                if hasBoth && curbBound && lane.sign != sign {continue}
                if hasBoth && style.divide>0 && curbBound && lane.offset*Float(sign)<0 {continue}
                if let limit,curbBound,(lane.offset-limit)*Float(sign)<0 {continue}
                let role=roles.indices.contains(lane.number) ? roles[lane.number].strip.kind:lane.role
                let dedicated=role == .nonMotor && (profile.user == .electricCycle || profile.user == .cyclist)
                let priority:Float=dedicated || (role == .bus && profile.user == .publicBus) ? 128:0
                let score=priority+lane.offset*Float(sign)
                if score>best {best=score;result=lane.number}
            }
        }
        return result
    }
    /// Locate the real gate along the address corridor. A drop-off
    /// turns in *before* the doorway and a departure merges beyond it,
    /// so neither cubic has to double back towards the building centre.
    func gateStation(_ index:Int,number:Int,near point:V2,leaving:Bool,profile:TravelProfile?=nil,
                     rules:[Int:Control]=[:],closed:Set<Int>=[])->LanePosition? {
        let at=nodes[index],keys=lanes.corridors(index,road:at.road)
        guard keys.count==1,let key=keys.first else{return nil}
        let line=lanes.runs[key]
        guard let k=line.lanes.first(where:{j in
            guard lanes.lanes[j].number==number else{return false}
            guard let profile else{return true}
            return lanes.hasPassage(j,profile,rules,closed)
        }) else{return nil}
        let axis=unit(at.normal),d=point-at.xyz.plane
        let lane=lanes.lanes[k],along=dot(d,-perp(axis)),across=abs(dot(d,axis)-lane.offset)
        guard abs(along)<45,across>1.35,line.hi-line.lo>2.6 else{return nil}
        let body=profile?.stock?.long ?? 4.6
        let lead=clamp(across*0.73+body*0.245,2.65,body>7 ? 12:8.5)
        let arm=lead*Float(leaving ? lane.sign:-lane.sign)
        let place=line.unwrap(lanes.station[index])+along+arm
        return LanePosition(lane:k,station:clamp(place,line.lo+0.32,line.hi-0.32))
    }
    func curbTrip(_ origin:Int,_ destination:Int,from:V2?,to:V2?,profile original:TravelProfile,
                  town:Town,usage:[Int:Int],closed:Set<Int>)->Journey? {
        var p=original
        p.frontageTrip=true
        if let from,p.startOn==nil {
            guard let lane=frontage(origin,near:from,for:p,rules:town.rules,closed:closed),
                  p.originLane==nil || p.originLane==lane else{return nil}
            p.originLane=lane
            p.startOn=gateStation(origin,number:lane,near:from,leaving:true,profile:p,rules:town.rules,closed:closed)
        }
        if let to,p.finishOn==nil {
            guard let lane=frontage(destination,near:to,for:p,rules:town.rules,closed:closed),
                  p.destinationLane==nil || p.destinationLane==lane else{return nil}
            p.destinationLane=lane
            p.finishOn=gateStation(destination,number:lane,near:to,leaving:false,profile:p,rules:town.rules,closed:closed)
        }
        return drive(origin,destination,profile:p,control:town.rules,usage:usage,wear:town.wear,closures:closed)
    }
}

extension StreetGraph {
    /// Reconnect using the front edge of the purchased footprint. A deep
    /// plot can have its centroid closer to a rear road than to the gate.
    /// The saved road is preferred only while it still faces this entrance.
    func streetAccess(_ lot:Lot)->Int? {
        if let gate=lot.wing?.approach?.first {return closest(gate.plane,limit:48)}
        if lot.wing != nil {return closest(lot.center,limit:84)}
        let axis=lot.tangent,towards=perp(axis)
        let depth=lot.footprint.y*0.5
        let face=lot.center+towards*depth
        func cost(_ i:Int)->Float? {
            let n=nodes[i]
            guard !structures.contains(i),let s=styles[n.road],
                  s.kind != .rail,s.kind != .freeway,s.kind != .slip,s.profile != .bridge,
                  abs(dot(n.normal,towards))>0.68 else{return nil}
            let d=n.xyz.plane-face
            let along=dot(d,axis),normal=dot(d,towards)
            guard abs(along)<17,normal>0.64,normal<s.half+24 else{return nil}
            let gap=normal-s.half-2.6
            return along*along+gap*gap*0.58+(n.road==lot.road ? 0:17)
        }
        if let known=address(lot),let d=cost(known),d<3.2 {return known}
        var best=Float.infinity,selected:Int?
        let key=LaneTopology.key(face)
        let reach=depth>18 || (styles[lot.road]?.half ?? 0)>23 ? 2:1
        for y in -reach...reach {for x in -reach...reach {
            guard let choices=lanes.coordinateIndex[key+4096*y+x] else{continue}
            for i in choices {
                if let c=cost(i),c<best || (c==best && i<(selected ?? Int.max)) {
                    best=c;selected=i
                }
            }
        }}
        if let selected {return selected}
        // Some legacy generated sites have no surveyed facade orientation.
        if lot.edition==nil {return closest(lot.center,limit:49)}
        return nil
    }
}
