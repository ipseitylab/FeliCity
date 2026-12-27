import Foundation
import simd

/// A single lane-boundary correspondence, in the transverse coordinate system
/// of the first road. Unmatched strips lose width on their own side of the
/// join. They cannot swap order, drag a sidewalk over a lane or cross a median.
struct BoundaryMap:Sendable {
    var source:[Float]
    var target:[Float]
    var length:Float
    var journeys:[(Float,Float)]
    func offset(_ value:Float)->Float {
        guard value>source[0] else{return target[0]+value-source[0]}
        for i in 1..<source.count where value<=source[i] {
            let f=(value-source[i-1])/max(0.00001,source[i]-source[i-1])
            return mixF(target[i-1],target[i],f)
        }
        return target.last!+value-source.last!
    }
    func lane(_ x:Float)->Float {
        if journeys.isEmpty {return offset(x)}
        if x<=journeys[0].0 {return journeys[0].1}
        for j in 1..<journeys.count where x<=journeys[j].0 {
            let a=journeys[j-1],b=journeys[j]
            return mixF(a.1,b.1,(x-a.0)/max(0.001,b.0-a.0))
        }
        return journeys.last!.1
    }
    static func layout(_ s:Section)->[Strip] {
        if let parts=s.parts {return parts}
        var result=[Strip]()
        if s.walk {result.append(.init(.sidewalk,width:2))}
        result.append(.init(.shoulder,width:s.verge))
        for i in 0..<s.lanes {
            if i==s.lanes/2 && s.divide>0 {result.append(.init(.green,width:s.divide))}
            result.append(.init(s.kind == .rail ? .railTrack:.drive,direction:s.sign(i),width:s.lane))
        }
        result.append(.init(.shoulder,width:s.verge))
        if s.walk {result.append(.init(.sidewalk,width:2))}
        return result
    }
    private static func match(_ a:Strip,_ b:Strip)->Bool {
        if a.kind.active && a.direction != b.direction {return false}
        return a.kind==b.kind
    }
    static func pair(_ node:Junction)->(BoundaryMap,BoundaryMap)? {
        guard node.continuous else{return nil}
        let first=node.arms[0],second=node.arms[1]
        if first.style==second.style && first.along != second.along {return nil}
        let flipped=first.along==second.along
        let a=layout(first.style)
        var b=layout(second.style)
        if flipped {
            b.reverse()
            for j in b.indices where b[j].kind.active {b[j].direction *= -1}
        }
        if a==b {return nil}
        let n=a.count,m=b.count
        // Ordered maximum score matching. Prefer like-for-like strips nearest
        // the median so extra lanes are shed on the shoulder side.
        var cost=[Float](repeating:0,count:(n+1)*(m+1))
        var match=[Int8](repeating:0,count:cost.count)
        let stride=m+1
        for i in 1...n {
            for j in 1...m {
                let k=i*stride+j
                if cost[k-1]>cost[k-stride] {match[k]=1;cost[k]=cost[k-1]}
                else{match[k]=2;cost[k]=cost[k-stride]}
                let u=a[i-1],v=b[j-1]
                if !Self.match(u,v){continue}
                let center=abs(Float(n+1-i*2)/Float(n))+abs(Float(m+1-j*2)/Float(m))
                let score:Float=(u.kind.active ? 8:u.kind == .sidewalk ? 6:4)-0.29*center
                let together=cost[k-stride-1]+score
                if together>cost[k] {match[k]=3;cost[k]=together}
            }
        }
        var i=n,j=m,wa=[Float](repeating:0,count:n),wb=[Float](repeating:0,count:m)
        while i>0 && j>0 {
            switch match[i*stride+j] {
            case 1:j-=1
            case 2:i-=1
            default:
                i-=1;j-=1
                let w=(a[i].width+b[j].width)/2
                wa[i]=w;wb[j]=w
            }
        }
        let travel=a.indices.filter{a[$0].kind.active}.reduce(Float(0)){$0+wa[$1]}
        if travel<0.5 {
            // No compatible motor or cycle lane. Preserve an unbroken deck
            // and end each dedicated marking before the common cross-section.
            let h=(first.style.half+second.style.half)*0.5
            let lo:Float=first.style.half,hi=second.style.half
            return (BoundaryMap(source:[-lo,lo],target:[-h,h],length:30,journeys:[]),
                    BoundaryMap(source:[-hi,hi],target:[-h,h],length:30,journeys:[]))
        }
        if flipped {wb.reverse()}
        let half=wa.reduce(0,+)/2
        func map(_ arm:Arm,_ spans:[Float])->BoundaryMap {
            let parts=layout(arm.style)
            var from = -arm.style.half,to = -half
            var source=[from],target=[to],lanes=[(Float,Float)]()
            var lateral:Float=abs(from-to)
            var ids=[Int]()
            for i in parts.indices {
                if parts[i].kind.active {
                    ids.append(i)
                    lanes.append((from+parts[i].width*0.5,to+spans[i]*0.5))
                }
                from+=parts[i].width;to+=spans[i]
                source.append(from);target.append(to)
                lateral=max(lateral,abs(from-to))
            }
            source[source.count-1]=arm.style.half;target[target.count-1]=half
            for k in lanes.indices where spans[ids[k]]<0.01 {
                let p=parts[ids[k]]
                let candidates=lanes.indices.filter{ q in
                    let other=parts[ids[q]]
                    return spans[ids[q]]>0.1 && p.direction==other.direction && JunctionBuilder.compatible(p.kind,other.kind)
                }
                if let neighbor=candidates.min(by:{abs($0-k)<abs($1-k)}) {lanes[k].1=lanes[neighbor].1}
            }
            return BoundaryMap(source:source,target:target,length:clamp(lateral*9+10,16,130),journeys:lanes)
        }
        return (map(first,wa),map(second,wb))
    }
}

struct SectionBlend:Sendable {
    var head,tail:BoundaryMap?
    var span:Float
    var aisles=[RampVerge]()
    var active:Bool {head != nil || tail != nil || !aisles.isEmpty}
    struct Sample {
        let map:BoundaryMap?,amount:Float
        var shift=RampVerge.Deviation()
        func offset(_ x:Float)->Float {mixF(x,map?.offset(x) ?? x,amount)+shift.delta(x)}
        func lane(_ x:Float)->Float {mixF(x,map?.lane(x) ?? x,amount)+shift.delta(x)}
    }
    func sample(_ station:Float)->Sample? {
        var shift=RampVerge.Deviation()
        for aisle in aisles {
            let dx=aisle.shift(station)
            if aisle.side>0 && dx>shift.right {shift.right=dx;shift.maximum=aisle.limit}
            if aisle.side<0 && dx>shift.left {shift.left=dx;shift.minimum = -aisle.limit}
        }
        if let h=head,station<h.length {
            return Sample(map:h,amount:smooth(1-station/max(h.length,0.0001)),shift:shift)
        }
        if let t=tail,span-station<t.length {
            return Sample(map:t,amount:smooth(1-(span-station)/max(t.length,0.0001)),shift:shift)
        }
        return shift.active ? Sample(map:nil,amount:0,shift:shift):nil
    }
    init(_ road:Road,_ nodes:[Junction],station:[Float],physical:[V3]?=nil) {
        span=station.last ?? 0
        var start=span,end=span
        for node in nodes {
            for tie in node.rampTies ?? [] {if let aisle=RampVerge(tie,road){aisles.append(aisle)}}
            if let pair=BoundaryMap.pair(node) {
                let first=node.arms[0].road==road.id
                let map=first ? pair.0:pair.1
                let leg=node.arms[first ? 0:1]
                if leg.along>0 {head=map}else{tail=map}
            }
            if node.paved {
                for a in node.arms where a.road==road.id {
                    guard let m=a.mouth else{continue}
                    let distanceAlong:Float
                    if let physical,physical.count != station.count {
                        var d:Float=0
                        for i in 0..<m.index {d+=distance(physical[i].plane,physical[i+1].plane)}
                        distanceAlong=d
                    }else{distanceAlong=station[m.index]}
                    if a.along<0 {start=min(start,distanceAlong)}
                    if a.along>0 {end=min(end,span-distanceAlong)}
                }
            }
        }
        let x=min(start,head?.length ?? 0),y=min(end,tail?.length ?? 0)
        let scale=min(1,span/max(0.001,x+y))
        head?.length=x*scale;tail?.length=y*scale
    }
}
