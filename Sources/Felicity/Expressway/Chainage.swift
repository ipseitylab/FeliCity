import simd

/// Distance along the surveyed horizontal projection. Bridge supports,
/// ramp handles and the road editor all use metres even on a curved road.
struct Chainage:Sendable {
    let path:[V3]
    let stations:[Float]
    var length:Float {stations.last ?? 0}
    init(_ path:[V3]) {
        self.path=path
        var progress=[Float]()
        progress.reserveCapacity(path.count)
        var total:Float=0
        for i in path.indices {
            if i>0 {total+=distance(path[i-1].plane,path[i].plane)}
            progress.append(total)
        }
        self.stations=progress
    }
    func index(_ value:Float)->Int {
        var l=0,r=path.count-1
        while l+1<r {
            let mid=(l+r)/2
            if stations[mid]<=value {l=mid}else{r=mid}
        }
        return l
    }
    func position(_ value:Float)->Float {
        guard path.count>1 else{return 0}
        let i=index(value)
        return Float(i)+clamp((value-stations[i])/max(0.0001,stations[i+1]-stations[i]),0,1)
    }
    func point(_ at:Float)->V3 {
        guard path.count>1 else{return path.first ?? .zero}
        let k=index(at)
        return lerp(path[k],path[k+1],clamp((at-stations[k])/max(0.0001,stations[k+1]-stations[k]),0,1))
    }
    func tangent(_ at:Float,span:Float=3.5)->V2 {
        unit((point(min(length,at+span))-point(max(0,at-span))).plane)
    }
    func normal(_ at:Float)->V2 {
        let index=position(at),k=clamp(Int(index),0,path.count-2)
        func axis(_ i:Int)->V2 {unit((path[min(path.count-1,i+1)]-path[max(0,i-1)]).plane)}
        return perp(unit(lerp(axis(k),axis(k+1),index-Float(k))))
    }
    func closest(_ p:V2,in region:ClosedRange<Float>?=nil)->Float {
        var best=Float.infinity,result:Float=0
        let first=region.map{index($0.lowerBound)} ?? 0
        let end=region.map{index($0.upperBound)+1} ?? (path.count-1)
        if end<=first {return 0}
        for i in first..<end {
            let a=path[i].plane,d=path[i+1].plane-a
            let t=clamp(dot(p-a,d)/max(length_squared(d),0.00001),0,1)
            let delta=distance_squared(a+d*t,p)
            if delta<best {best=delta;result=mixF(stations[i],stations[i+1],t)}
        }
        if let region {return clamp(result,region.lowerBound,region.upperBound)}
        return result
    }
    func station(_ i:Int,_ t:Float)->Float {
        mixF(stations[i],stations[i+1],t)
    }
}

extension Float {
    var quinticEase:Float {
        let t=clamp(self,0,1)
        return t*t*t*(10+t*(6*t-15))
    }
}
