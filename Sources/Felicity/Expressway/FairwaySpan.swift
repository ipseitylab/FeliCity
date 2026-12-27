import Foundation
import simd
import FelicityContracts

/// Selection of a fixed structural system is independent of placing a
/// movable leaf. Survey selects the first suitable fixed superstructure.
enum WaterStructure:String,Codable,CaseIterable,Sendable {
    case surveySpan,localBeam,tiedArch,fanStayed,wireSuspension
    var permanent:Bool {self != .surveySpan && self != .localBeam}
    var limits:ClosedRange<Int> {
        switch self {
        case .tiedArch:56...380
        case .fanStayed:155...1060
        case .wireSuspension:400...1900
        default:56...1900
        }
    }
    var recommended:Int {
        switch self {case .tiedArch:145;case .fanStayed:490;case .wireSuspension:1060;default:200}
    }
    var suggestedHeight:Int {
        switch self {case .tiedArch:18;case .fanStayed:41;case .wireSuspension:66;default:24}
    }
    var soffit:Float {
        switch self {case .tiedArch:2.75;case .fanStayed:3.41;case .wireSuspension:4.38;default:1.18}
    }
    var premium:Float {
        switch self {case .tiedArch:43;case .fanStayed:61;case .wireSuspension:98;default:0}
    }
    static func appropriate(_ width:Float)->Self {
        width<178 ? .tiedArch:width<780 ? .fanStayed:.wireSuspension
    }
}
struct WaterDesign:Codable,Equatable,Sendable {
    var form:WaterStructure
    var clearHeight,mainLength,position:Int
    init(_ form:WaterStructure,clearHeight:Int?=nil,mainLength:Int?=nil,position:Int=50){
        self.form=form
        self.clearHeight=clearHeight ?? form.suggestedHeight
        self.mainLength=mainLength ?? form.recommended
        self.position=position
    }
    var valid:Bool {
        (6...95).contains(clearHeight) && form.limits.contains(mainLength) && (10...90).contains(position)
    }
}
struct FairwaySpan:Codable,Equatable,Sendable {
    let form:WaterStructure
    let from,to:Int
    let stage:Float
    let width:Float
    let designGap:Float
    let served:Int
    var support:Float {clamp(width*0.0095+1.1,2.22,10.8)}
    var clearWidth:Float {width-2*(support+1.52)}
    var soffit:Float {form.soffit}
    func valid(_ path:[V3])->Bool {
        guard form.permanent,from>=0,to>from+2,path.indices.contains(to),abs(stage)<290,
              (0...192).contains(served),(0...299).contains(designGap),
              (40...1940).contains(width),Float(form.limits.lowerBound)-12<=width,
              Float(form.limits.upperBound)+12>=width else{return false}
        let measured=(from..<to).reduce(Float(0)){$0+distance(path[$1].plane,path[$1+1].plane)}
        return abs(measured-width)<0.2
    }
    func contains(_ edge:Int)->Bool {edge>=from && edge<to}
}
struct NavigationTrack:Sendable {
    let points:[V2]
    let hull:SeaHull
}
extension Town {
    var waterTraffic:[NavigationTrack] {
        var result=harbor?.services.map{NavigationTrack(points:$0.course.points,hull:$0.hull)} ?? []
        for l in lines where l.mode == .ferry && l.stops.count>1 {
            result.append(NavigationTrack(points:l.servedStops,hull:.passengerCat))
        }
        return result
    }
}
struct NavigationSurvey {
    struct Need {
        var center,margin,mast:Float
    }
    struct Reach {
        var lo,hi:Int
        var stage:Float
        var depth:Float
        var calls=[Need]()
    }
    let ruler:Chainage
    var wet=[Reach]()
    init(path:[V3],land:Land,traffic:[NavigationTrack],half:Float) {
        let rule=Chainage(path)
        self.ruler=rule
        var current:Reach?
        for i in path.indices {
            let p=path[i].plane
            guard let level=land.wetStage(p) else{
                if let previous=current {wet.append(previous);current=nil}
                continue
            }
            let h=level-land.h(p)
            var reach=current ?? Reach(lo:i,hi:i,stage:level,depth:h)
            reach.hi=i;reach.depth=max(reach.depth,h);reach.stage=max(reach.stage,level)
            current=reach
        }
        if let current {wet.append(current)}
        guard !wet.isEmpty,!traffic.isEmpty else{return}
        // Cull entire sailing legs against the water run before inspecting
        // individual road edges. The effective opening grows on skew crossings.
        for k in wet.indices {
            var span=wet[k]
            let lo=max(0,span.lo-1),hi=min(path.count-1,span.hi+1)
            var low=path[lo].plane,high=low
            for i in lo...hi {low=simd_min(low,path[i].plane);high=simd_max(high,path[i].plane)}
            for lane in traffic where lane.points.count>1 {
                let hull=lane.hull
                for j in 1..<lane.points.count {
                    let a=lane.points[j-1],b=lane.points[j]
                    if simd_reduce_max(simd_min(a,b)-high)>1 || simd_reduce_max(low-simd_max(a,b))>1{continue}
                    let run=b-a
                    for i in lo..<hi {
                        let start=path[i].plane,edge=path[i+1].plane-start
                        let den=cross2(edge,run)
                        if abs(den)<0.0001 {continue}
                        let u=cross2(a-start,run)/den,v=cross2(a-start,edge)/den
                        if u < -0.0001 || u>1.0001 || v < -0.0001 || v>1.0001 {continue}
                        let crossAngle=max(0.09,abs(cross2(unit(edge),unit(run))))
                        let range=(hull.beam*0.5+7+half*abs(dot(unit(edge),unit(run))))/crossAngle
                        let s=rule.station(i,clamp(u,0,1))
                        if let last=span.calls.last,abs(last.center-s)<0.5 && last.mast==hull.mast {continue}
                        span.calls.append(Need(center:s,margin:range,mast:hull.mast))
                    }
                }
            }
            wet[k]=span
        }
    }
}

extension Road {
    func soffit(at i:Int)->Float {
        navigation?.first(where:{$0.contains(i)})?.soffit ?? 1.18
    }
    var spansValid:Bool {
        guard section.water?.valid != false,let spans=navigation else{return section.water?.valid != false}
        guard spans.count<=32,!spans.isEmpty,!ring,section.profile == .bridge || section.profile == .automatic else{return false}
        var last = -1
        for s in spans {
            guard s.from>last,s.valid(path) else{return false}
            last=s.to
        }
        return true
    }
    /// Cover each navigable crossing with a pier-free opening. Surveyed
    /// approaches ease in and out at bounded grade, without moving any tie-in.
    mutating func fitWaterfront(_ land:Land,traffic:[NavigationTrack],pinned:(Bool,Bool))throws {
        navigation=nil
        defer{surveyWorks(land)}
        guard !ring,section.kind != .slip,section.profile == .automatic || section.profile == .bridge else{return}
        let request=section.water ?? WaterDesign(.surveySpan)
        guard request.valid else{throw Violation("invalidRoute")}
        if request.form == .localBeam || (request.form == .surveySpan && traffic.isEmpty && (section.elevation != 0 || path.count<45)) {return}
        let scan=NavigationSurvey(path:path,land:land,traffic:traffic,half:section.half)
        guard !scan.wet.isEmpty else{
            if request.form.permanent {throw Violation("needWaterway")}
            return
        }
        let rule=scan.ruler,station=rule.stations
        let maxGrade=min(section.designSlope,section.kind == .rail ? 0.037:0.058)
        let alignments=path
        let longest=scan.wet.indices.max{a,b in
            station[scan.wet[a].hi]-station[scan.wet[a].lo]<station[scan.wet[b].hi]-station[scan.wet[b].lo]
        }
        var spans=[FairwaySpan]()
        for (region,w) in scan.wet.enumerated(){
            let left=station[w.lo],right=station[w.hi],wetLength=right-left
            let requested=request.form.permanent && region==longest
            let navigable = !w.calls.isEmpty
            if !requested && !navigable {
                guard section.elevation==0,wetLength>=172,w.depth>2.45 else{continue}
            }
            var center=mixF(left,right,requested ? Float(request.position)*0.01:0.5)
            var mandatory:Float=0
            if navigable {
                let lo=w.calls.map{$0.center-$0.margin}.min()!,hi=w.calls.map{$0.center+$0.margin}.max()!
                if !requested || request.position==50 {center=(lo+hi)*0.5}
                mandatory=2*max(abs(center-lo),abs(center-hi))+23
            }
            let estimate=clamp(wetLength*0.49,83,1470)
            let span=requested ? Float(request.mainLength):max(mandatory,estimate)
            if requested && span<mandatory {throw Violation("waterwayWidth")}
            if span>1900 {throw Violation("waterwayWidth")}
            let form=requested ? request.form:WaterStructure.appropriate(span)
            let margin=min(center,rule.length-center)
            let minimum=Float(form.limits.lowerBound)
            if margin*2<span+13 || span<minimum {
                if requested || navigable {throw Violation("spanApproach")}
                continue
            }
            let from=rule.index(center-span*0.5)
            let to=min(path.count-1,rule.index(center+span*0.5)+1)
            let a=station[from],b=station[to],actual=b-a
            let chord=distance(path[from].plane,path[to].plane)
            if chord<actual*0.979 || (spans.last?.to ?? -1)>=from {
                if requested || navigable {throw Violation("spanCurve")}
                continue
            }
            let mast=w.calls.map(\.mast).max() ?? 0
            let minimumGap=mast+max(1.62,mast*0.046)
            if requested && Float(request.clearHeight)<minimumGap {throw Violation("waterwayHeight")}
            let common:Float=w.depth>=14.5 && wetLength>=1250 ? 58:w.depth>=6.5 && wetLength>456 ? 25:13.5
            var target=requested ? Float(request.clearHeight):max(common,minimumGap)
            let ease=min(72,max(19,span*0.097))
            func fall(_ x:Float)->Float {
                let s=max(0,x)
                let y=min(ease,s)
                return maxGrade*(y*y/(2*ease)+max(0,s-ease))
            }
            let depth=form.soffit
            var allowed:Float=240
            if pinned.0 {allowed=min(allowed,alignments[0].y+fall(a)-depth-w.stage)}
            if pinned.1 {allowed=min(allowed,alignments.last!.y+fall(rule.length-b)-depth-w.stage)}
            if target>allowed+0.04 {
                if requested || (navigable && minimumGap>allowed) {throw Violation("spanApproach")}
                target=allowed
            }
            if target<max(5,minimumGap) && !requested {
                if navigable {throw Violation("spanApproach")}
                continue
            }
            // For unconnected land ends, preserve reasonable ground access
            // in automatic mode. An explicitly elevated approach can continue.
            if !requested && !navigable {
                if w.lo>2 {target=min(target,alignments[0].y+fall(a)-depth-w.stage)}
                if w.hi<path.count-3 {target=min(target,alignments.last!.y+fall(rule.length-b)-depth-w.stage)}
                if target<7.5 {continue}
            }
            let crown=w.stage+target+depth
            for i in path.indices {
                let run=max(a-station[i],station[i]-b)
                path[i].y=max(path[i].y,crown-fall(run))
            }
            let gap=(from...to).reduce(Float.infinity){min($0,path[$1].y-depth-w.stage)}
            spans.append(FairwaySpan(form:form,from:from,to:to,stage:w.stage,width:actual,designGap:gap,served:w.calls.count))
        }
        if spans.count>32 {throw Violation("capacity")}
        navigation=spans.isEmpty ? nil:spans
    }
}
