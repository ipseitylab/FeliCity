import simd

/// Openings on the outside edge of a road. Measured in the same horizontal
/// metres as the swept road, even when the stop sits on a grade.
struct StopStreet {
    struct Zone {
        let side:Float
        let center:Float
        let gate:Float?
        let raised:Bool
        let shelter:Float
        let island:Float?
        let rapidOffset:Float?
    }
    var zones=[Zone]()
    var crossings=[(at:Float,band:BoardingCrossing)]()
    init(_ road:Int,_ path:[V3],_ posts:[StopPost],section:Section?=nil){
        let stops=posts.filter{$0.road==road}
        guard !stops.isEmpty else{return}
        let axis=Chainage(path)
        for post in stops {
            let d=Float(post.side)*(post.rapid?.left==true ? -1:1)
            let at=axis.closest(post.origin.plane)
            let center=post.rapid==nil ? at-2.86*d:at
            let gate=post.rapid.flatMap{platform -> Float? in
                if platform.overpass || (platform.raised && platform.landing==nil) {return nil}
                return at-d*platform.exitAt
            }
            if let section,post.rapid?.raised != true {
                for band in section.crossings(post.side,rapid:post.rapid != nil) {crossings.append((at,band))}
            }
            zones.append(Zone(side:d,center:center,gate:gate,raised:post.rapid?.raised==true,
                              shelter:post.rapid==nil ? 8.9:19.6,island:post.island,
                              rapidOffset:post.rapid==nil ? nil:section?.brtBerth(post.side)?.platform.center))
        }
    }
    func boarding(_ offset:Float,_ m:Float)->Bool {
        zones.contains{site in
            guard let x=site.island else{return false}
            return abs(x-offset)<0.18 && abs(site.center-m)<8.35
        }
    }
    func platform(_ offset:Float,from:Float,to:Float)->Bool {
        zones.contains{z in
            guard let x=z.rapidOffset,abs(offset-x)<0.14 else{return false}
            return from<=z.center+19.3 && to>=z.center-19.3
        }
    }
    func pole(_ m:Float)->Bool {
        zones.contains{abs($0.center-m)<$0.shelter+3.95}
    }
    func crowded(_ m:Float)->Bool {zones.contains{abs($0.center-m)<$0.shelter}}
    func passage(_ side:Float,_ m:Float,padding:Float)->Bool {
        for z in zones where z.side==side {if let at=z.gate,abs(at-m)<padding+1.7 {return true}}
        return false
    }
    func rails(_ side:Float,_ a:Float,_ b:Float)->[ClosedRange<Float>] {
        var pieces:[ClosedRange<Float>]=[0...1]
        for z in zones where z.side==side && z.raised {
            guard let gate=z.gate,gate+1.55>a,gate-1.55<b else{continue}
            let lo=max(0,(gate-1.55-a)/max(0.001,b-a)),hi=min(1,(gate+1.55-a)/max(0.001,b-a))
            pieces=pieces.flatMap{range in
                var parts=[ClosedRange<Float>]()
                if lo>range.lowerBound+0.002 {parts.append(range.lowerBound...min(range.upperBound,lo))}
                if hi<range.upperBound-0.002 {parts.append(max(range.lowerBound,hi)...range.upperBound)}
                return parts
            }
        }
        return pieces
    }
}
extension StopPost {
    var groundAccess:V2? {
        guard let station=rapid,station.raised,let width=station.landing else{return nil}
        let n=perp(front)*(station.left ? 1:-1)
        return origin.plane-perp(n)*station.exitAt-n*width
    }
}

