import simd

extension Move {
    /// Include the lateral excursion that is not baked into the route.
    borrowing func futureCentre(_ metres:Float)->V3 {
        let q=sampleVehicle(metres)
        guard let w=driver?.weave else{return q}
        let normal=w.approachNormal ?? perp(unit((sampleVehicle(metres+1)-q).plane))
        return q+xyz(normal*(w.lateral*w.fraction(at:distance+metres)),0)
    }

    fileprivate var changingLane:Bool {
        borrowing get {
            if driver?.weave != nil {return true}
            guard let k=driver?.leg,let segments=guide?.segments,segments.indices.contains(k) else{return false}
            let segment=segments[k]
            return segment.entry != segment.exit && segment.shiftEnd>distance && segment.shiftStart-distance<rate*4
        }
    }
}

extension StreetOccupancy {
    /// Give one driver time to open a gap before two lanes join. Compare
    /// both paths at the same longitudinal station, including the height
    /// of each deck. Evaluate each pair once on the pre-step snapshot.
    func mergeTargets(_ cars:[Move])->[Float] {
        guard cars.count>1 else{return []}
        var limits=[Float]()
        for i in cars.indices {
            let a=members[i]
            guard a.speed>0.8,a.lane>=0,cars[i].kind<=2,!cars[i].roadUser.isRail,
                  cars[i].driver?.borrowed==nil else{continue}
            // A motorway driver can close more than two cells on a slow
            // ramp in three seconds. Have the faster member of each pair
            // run the query so its reach never depends on array order.
            let highway=a.speed>18
            indexedNearby(a.position,tiles:highway ? 3:2,vertical:5) { j,b in
                guard j<cars.count,a.speed>b.speed || (a.speed==b.speed && j>i),
                      b.speed>0.8,b.lane>=0,a.lane != b.lane,
                      dot(a.heading,b.heading)>0.82,cars[j].kind<=2,!cars[j].roadUser.isRail,
                      cars[j].driver?.borrowed==nil else{return}
                let axis=unit(a.heading+b.heading)
                let delta=(b.position-a.position).plane
                let along=dot(delta,axis),side=abs(cross2(delta,axis))
                let contact=a.half.y+b.half.y+0.22
                guard abs(along)<(highway ? 56:36),side>0.5,side<14 else{return}
                let aMoves=cars[i].changingLane,bMoves=cars[j].changingLane
                if a.road==b.road && !aMoves && !bMoves &&
                   cars[i].approach()==nil && cars[j].approach()==nil {return}
                let half=a.half.x+b.half.x
                // A through driver has priority when the bodies are still
                // side by side. Otherwise follow the car already in front.
                let aYields:Bool
                if aMoves != bMoves && abs(along)<min(3.5,half) {aYields=aMoves}
                else {aYields=abs(along)<0.05 ? a.id>b.id:along>0}
                let gap=(aYields ? along:-along)-half
                let lead=aYields ? b.speed:a.speed
                let trailing=aYields ? a.speed:b.speed
                let space=2+min(lead,trailing)*0.85
                guard gap<space+4*max(0,trailing-lead)+3 else{return}
                let speed=(a.speed+b.speed)*0.5
                for step in 1...(highway ? 10:8) {
                    let t=Float(step)*0.5
                    let da=t*speed+along*0.5,db=t*speed-along*0.5
                    if da<0 || db<0 {continue}
                    if da>cars[i].length-cars[i].distance || db>cars[j].length-cars[j].distance {break}
                    let offset=cars[i].futureCentre(da)-cars[j].futureCentre(db)
                    guard abs(offset.y)<2.65,length_squared(offset.plane)<contact*contact else{continue}
                    if limits.isEmpty {limits=Array(repeating:.infinity,count:cars.count)}
                    let k=aYields ? i:j
                    limits[k]=min(limits[k],max(0,lead+(gap-space)/max(1.5,t)))
                    break
                }
            }
        }
        return limits
    }
}
