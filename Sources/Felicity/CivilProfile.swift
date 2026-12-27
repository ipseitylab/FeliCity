import simd
import Foundation
import FelicityContracts

/// The indices bound a half-open run of *edges* (start..<end). They refer to
/// the editable polyline, never the camera-dependent tessellation. This keeps a
/// flooded street a street and a dry river crossing a bridge after a drought.
struct CivilSpan: Codable, Sendable, Equatable {
    enum Form:String,Codable,Sendable {case bridge, tunnel}
    var form:Form
    var start:Int
    var end:Int
    func meters(_ path:[V3])->Float {
        guard start>=0,end<path.count,end>start else{return 0}
        return (start..<end).reduce(0){$0+distance(path[$1],path[$1+1])}
    }
}
extension Section {
    var designSlope:Float {kind == .rail ? 0.04 : (kind == .freeway ? 0.065:0.11)}
    var tunnelRoof:Float {kind == .rail ? 8.4:6.9}
    var waterLift:Float {(kind == .rail ? 5.5:4.2)+1.66}
}
extension Road {
    var surveyed:Bool {
        guard let works else{return true}
        var limit=0
        for span in works {
            if span.start<limit || span.end<=span.start || span.end>=path.count{return false}
            limit=span.end
        }
        return true
    }
    var hasTunnel:Bool {works?.contains{$0.form == .tunnel} == true}
    func span(at edge:Int)->CivilSpan.Form? {
        if section.profile == .bridge{return .bridge}
        guard let works,!works.isEmpty else{return nil}
        var lo=0,hi=works.count
        while lo<hi {
            let m=lo+(hi-lo)/2
            if edge<works[m].start{hi=m}
            else if edge>=works[m].end{lo=m+1}
            else{return works[m].form}
        }
        return nil
    }
    func onBridge(_ i:Int,_ p:V3,_ land:Land)->Bool {
        if works == nil {return Network.bridge(section,p,land)}
        return span(at:i-1) == .bridge
    }
    /// Freeze structural extents at the time of the work. Short cuts receive
    /// retaining walls. Do not tunnel through a bluff exposed on its downslope side.
    mutating func surveyWorks(_ land:Land) {
        let s=section
        switch s.profile {
        case .grade,.quay: works=nil;return
        case .bridge: works=[.init(form:.bridge,start:0,end:path.count-1)];return
        case .automatic,.tunnel:break
        }
        let n=path.count-1
        var form=[CivilSpan.Form?](repeating:nil,count:n)
        var wet=[Bool](repeating:false,count:n)
        var core=[Bool](repeating:false,count:n)
        var stations=[Float](repeating:0,count:n+1)
        for i in 0..<n {
            let a=path[i],b=path[i+1],p=(a+b)*0.5
            let cover=land.h(p.plane)-p.y
            stations[i+1]=stations[i]+distance(a.plane,b.plane)
            let flooded=land.wetStage(p.plane) != nil || land.wetStage(a.plane) != nil || land.wetStage(b.plane) != nil
            // Require a clear reason to build a structure, then carry it
            // through the gentler approach on *both* sides. A low embankment
            // or shallow cut alone never triggers a bridge or a tunnel.
            if s.profile == .automatic && (flooded || cover < -3.4) {
                wet[i]=flooded;form[i] = .bridge
                core[i]=flooded || cover < -5.5
            }else if cover>s.tunnelRoof+0.35 {
                let shoulder=perp(unit(b.plane-a.plane))*(s.half+0.65)
                let low=min(land.h(p.plane+shoulder),land.h(p.plane-shoulder))
                if low>p.y+s.tunnelRoof-0.75 {
                    form[i] = .tunnel
                    core[i]=cover>s.tunnelRoof+1
                }
            }
        }
        // Join adjacent wet cells over short islands, with abutments above
        // normal pool. Leave genuine islands and tunnel mouths available.
        var last:Int?
        for i in form.indices {
            if form[i] == .tunnel {last=nil;continue}
            guard wet[i] else{continue}
            if let k=last,i>k+1,stations[i]-stations[k+1]<12 {
                for j in (k+1)..<i {form[j] = .bridge}
            }
            last=i
        }
        var spans=[CivilSpan](),i=0
        while i<n {
            guard let member=form[i] else{i+=1;continue}
            let start=i
            while i<n && form[i]==member{i+=1}
            let meters=stations[i]-stations[start]
            let terminal=start==0 || i==n
            let minRun:Float=member == .bridge ? 9 : (s.profile == .tunnel || terminal ? 11:max(23,s.half*1.9))
            if (meters>=minRun && core[start..<i].contains(true)) || wet[start..<i].contains(true) {
                spans.append(.init(form:member,start:start,end:i))
            }
        }
        works=spans
    }
}
extension Land {
    /// Never add a cell's depth to a different (interpolated) bed elevation.
    func wetStage(_ p:V2)->Float? {
        if RegionalGrid.inCore(p) {
            let k=Self.index(p),d=water[k].x
            if d<0.16{return nil}
            let level=bed[k]+d
            return level>h(p)+0.04 ? level:nil
        }
        let d=depth(p)
        return d>=0.16 ? h(p)+d:nil
    }
}

extension Alignment {
    /// A level stroke still uses the terrain survey. Between different levels,
    /// round both ends of the grade in horizontal metres. An arc's handle only
    /// sets its bearing, while every point on a spline is a surveyed elevation.
    static func drawnGrade(_ path:[V2],_ s:Section,_ land:Land,anchors:[V2],levels:[RoadLevel])throws->[V3] {
        guard path.count>1,levels.count>=2,levels.count==2 || levels.count==anchors.count else{throw Violation("short")}
        let first=levels[0],last=levels.last!
        if levels.allSatisfy({$0.offset==first.offset}) && !levels.dropFirst().dropLast().contains(where:{$0.tie != nil}) {
            return grade(path,s,land,from:first.tie,to:last.tie,pinLevels:true)
        }
        var result=[V3](),start=0
        for j in 1..<levels.count {
            let end:Int
            if j==levels.count-1 {end=path.count-1}
            else {
                guard start<path.count-1,
                      let k=path[(start+1)...].firstIndex(where:{distance_squared($0,anchors[j])<0.0004}) else{throw Violation("tightCurve")}
                end=k
            }
            guard end>start else{throw Violation("short")}
            let line=Array(path[start...end])
            let a=levels[j-1].height(path[start],s,land),b=levels[j].height(path[end],s,land)
            let axis=Chainage(line.map{xyz($0,0)})
            let earth=s.profile == .grade || s.profile == .quay
            let datum=RoadLevel(offset:0)
            let startOffset=earth ? a-datum.height(path[start],s,land):a
            let endOffset=earth ? b-datum.height(path[end],s,land):b
            let rise=endOffset-startOffset
            let use=abs(rise)/(axis.length*s.designSlope)
            guard use<=1.0001 else{throw Violation("roadGradeLimit")}
            // Two parabolic vertical curves share a constant middle grade.
            // Shorten the curves only when the design slope requires it.
            let ease=min(0.32,max(0,1-use)*0.95)
            let target=line.indices.map{i -> Float in
                let t=axis.stations[i]/axis.length
                let run=min(t,1-t)
                let d=run<ease ? run*run/(2*ease):run-0.5*ease
                let f=t<=0.5 ? d/(1-ease):1-d/(1-ease)
                if i==0 {return a}
                if i==line.count-1 {return b}
                if earth {return datum.height(line[i],s,land)+startOffset+rise*f}
                return mixF(a,b,f)
            }
            let part=grade(line,s,land,from:a,to:b,pinLevels:true,design:target)
            if j>1 {result.removeLast()}
            result+=part
            start=end
        }
        return result
    }

    /// Vertical alignment in chainage space. The upper grade envelope cuts
    /// ridges, the lower envelope holds water clearance through both approaches.
    /// Two fixed connections have priority and cannot be silently disconnected.
    static func grade(_ path:[V2],_ s:Section,_ land:Land,from:Float?=nil,to:Float?=nil,
                      pinLevels:Bool=false,design:[Float]?=nil)->[V3] {
        guard path.count>1 else{return path.map{xyz($0,land.h($0)+s.elevation+0.32)}}
        let count=path.count,last=count-1
        let firstY=pinLevels || s.elevation == 0 ? from:nil,finalY=pinLevels || s.elevation == 0 ? to:nil
        var station=[Float](repeating:0,count:count)
        for i in 1..<count {station[i]=station[i-1]+distance(path[i-1],path[i])}
        let length=station[last]
        let height=design ?? path.map{land.h($0)+0.32+s.elevation}
        if s.profile == .grade || s.profile == .quay {
            if let design {return path.indices.map{xyz(path[$0],design[$0])}}
            return path.indices.map{i in
                var y=s.profile == .quay ? max(1.4,land.surface(path[i])+1)+s.elevation+0.32:height[i]
                if let firstY {y=mixF(firstY,y,smooth(station[i]/min(25,length/2)))}
                if let finalY {y=mixF(finalY,y,smooth((length-station[i])/min(25,length/2)))}
                return xyz(path[i],y)
            }
        }
        let start=firstY ?? height[0],end=finalY ?? height[last]
        var g=s.designSlope
        if firstY != nil && finalY != nil {g=max(g,abs(end-start)/max(length,0.001))}
        var upper=height,lower=[Float](repeating:-500,count:count)
        if s.profile == .tunnel {
            // Explicit bores place an open cut and then approach each portal
            // at design grade. In automatic mode the mountain itself supplies cover.
            for i in path.indices {
                let chord=mixF(start,end,station[i]/length)
                // Do not dig a second trough below an already buried stroke.
                let depth=s.tunnelRoof+3
                let need=pinLevels ? clamp(chord-land.h(path[i])+depth,0,depth):depth
                let drop=min(g*0.91*min(station[i],length-station[i]),need)
                upper[i]=min(height[i],chord-drop)
            }
        }else{
            let clearance=s.waterLift+(design==nil ? max(0,s.elevation):0)
            var wet=false
            for i in path.indices {
                let p=path[i]
                var stage=land.wetStage(p)
                if i>0,let mid=land.wetStage((path[i-1]+p)/2) {
                    stage=max(stage ?? mid,mid)
                    lower[i-1]=max(lower[i-1],mid+clearance)
                }
                if let stage {
                    wet=true
                    lower[i]=max(lower[i],stage+clearance)
                    upper[i]=max(upper[i],lower[i])
                }else if design==nil && s.profile == .bridge && !(s.hasBRT && s.elevation>2.8) {
                    // A dedicated elevated busway has a platform datum.
                    // Keep it continuous with hand-graded ramp endpoints.
                    upper[i]+=2.8
                }
            }
            if !wet,let design {return path.indices.map{xyz(path[$0],design[$0])}}
        }
        if let firstY {lower[0]=firstY;upper[0]=firstY}
        if let finalY {lower[last]=finalY;upper[last]=finalY}
        for i in 1..<count {
            let dh=g*(station[i]-station[i-1])
            upper[i]=min(upper[i],upper[i-1]+dh)
            lower[i]=max(lower[i],lower[i-1]-dh)
        }
        for i in (0..<last).reversed() {
            let dh=g*(station[i+1]-station[i])
            upper[i]=min(upper[i],upper[i+1]+dh)
            lower[i]=max(lower[i],lower[i+1]-dh)
        }
        var ys=upper
        for i in path.indices {
            if let firstY {lower[i]=min(lower[i],firstY+station[i]*g)}
            if let finalY {lower[i]=min(lower[i],finalY+(length-station[i])*g)}
            ys[i]=max(lower[i],ys[i])
        }
        // Symmetric, distance-weighted vertical curves. Interpolate twice
        // instead of relying on uniformly spaced spline samples. O(n).
        let reach:Float=s.kind == .rail ? 28:(s.kind == .freeway ? 21:12)
        for _ in 0..<2 {
            let source=ys
            var left=0,right=0
            func at(_ d:Float,_ index:inout Int)->Float {
                while index<last-1 && station[index+1]<d{index+=1}
                let f=clamp((d-station[index])/max(0.0001,station[index+1]-station[index]),0,1)
                return mixF(source[index],source[index+1],f)
            }
            for i in path.indices {
                let a=at(station[i]-reach,&left),b=at(station[i]+reach,&right)
                var h=max(lower[i],source[i]*0.5+(a+b)*0.25)
                if let firstY {h=min(h,firstY+g*station[i])}
                if let finalY {h=min(h,finalY+g*(length-station[i]))}
                ys[i]=h
            }
        }
        if let firstY {ys[0]=firstY}
        if let finalY {ys[last]=finalY}
        return path.indices.map{xyz(path[$0],ys[$0])}
    }
}
struct CrossingPreview:Sendable {
    var openings=[FairwaySpan]()
    var bridgeMeters:Float=0,tunnelMeters:Float=0
    var waterClearance:Float = .infinity
    var cover:Float = .infinity
    var lines=[(form:CivilSpan.Form,points:[V3])]()
    var noCover=false
    var present:Bool {bridgeMeters>0 || tunnelMeters>0}
    var dryDeck:Bool {waterClearance>0.35}
    mutating func include(_ road:Road,_ xy:[V3],_ land:Land) {
        if road.section.profile == .tunnel && !road.hasTunnel {noCover=true}
        if let fixed=road.navigation {openings+=fixed}
        guard let spans=road.works else{return}
        for span in spans where span.end<xy.count {
            let meters=span.meters(xy)
            lines.append((span.form,Array(xy[span.start...span.end])))
            if span.form == .bridge {
                bridgeMeters+=meters
                for i in span.start...span.end {
                    let p=xy[i]
                    if let level=land.wetStage(p.plane){waterClearance=min(waterClearance,p.y-road.soffit(at:i)-level)}
                    if i>span.start {
                        let q=0.5*(p+xy[i-1])
                        if let level=land.wetStage(q.plane){waterClearance=min(waterClearance,q.y-road.soffit(at:i-1)-level)}
                    }
                }
            }else{
                tunnelMeters+=meters
                for i in span.start..<span.end {
                    let p=(xy[i]+xy[i+1])/2
                    cover=min(cover,land.h(p.plane)-p.y-road.section.tunnelRoof)
                }
            }
        }
    }
}
