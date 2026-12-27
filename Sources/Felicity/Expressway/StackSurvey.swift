import Foundation
import simd
import FelicityContracts

/// An overlap is a run of matched tangents, not a point crossing. The datum
/// and chainages are independent of the world origin, map and draw order.
struct StackSurvey {
    var lower:Int,upper:Int
    var axes:Pair
    var begin:Float,finish:Float
    var alignment:Int
    var height:Float
    struct Pair {
        let ground,deck:Chainage
    }
    static func find(_ first:Road,_ second:Road)->Self? {
        guard first.deckCandidate,second.deckCandidate,first.id != second.id else{return nil}
        let a=Chainage(first.path),b=Chainage(second.path)
        if min(a.length,b.length)<41 {return nil}
        let range=min(9,min(first.section.half,second.section.half)*0.72)
        let count=max(4,Int(ceil(a.length/15)))
        var longest:StackSurvey?,run:StackSurvey?,last:Float?
        for i in 0...count {
            let m=a.length*Float(i)/Float(count),p=a.point(m)
            let between=last.map{max(0,$0-32)...min(b.length,$0+32)}
            var n=b.closest(p.plane,in:between),q=b.point(n)
            if between != nil && distance(p.plane,q.plane)>range {
                n=b.closest(p.plane);q=b.point(n)
            }
            let gap=abs(q.y-p.y),dotProduct=dot(a.tangent(m),b.tangent(n))
            guard distance_squared(p.plane,q.plane)<range*range,abs(dotProduct)>0.946,gap>=5.98,
                  (q.y>p.y ? second:first).span(at:q.y>p.y ? b.index(n):a.index(m)) == .bridge ||
                  ((q.y>p.y ? second:first).section.elevation>5.65 && !first.hasTunnel && !second.hasTunnel)
            else{last=nil;run=nil;continue}
            last=n
            let sign=dotProduct>0 ? 1:-1
            let low=p.y<q.y
            let s=low ? m:n
            if var current=run,current.alignment==sign,current.lower==(low ? first:second).id {
                current.begin=min(current.begin,s);current.finish=max(current.finish,s)
                current.height=max(current.height,gap);run=current
                let span=current.finish-current.begin
                if span>=40,span>(longest.map{$0.finish-$0.begin} ?? 0) {longest=current}
            }else{
                let pair=low ? Pair(ground:a,deck:b):Pair(ground:b,deck:a)
                run=Self(lower:low ? first.id:second.id,upper:low ? second.id:first.id,
                         axes:pair,begin:s,finish:s,alignment:sign,height:gap)
            }
        }
        return longest
    }
    func proposed(_ l:Road,_ h:Road,_ neighbors:[Road],_ net:Network?)->[StackRamp] {
        guard l.section.stacking != .viaduct && h.section.stacking != .viaduct,height<45 else{return []}
        let room=finish-begin,run=max(215,height*16.8+79)
        let minimum=max(181,height*13.9+65)
        guard room>=minimum+60 else{return []}
        let pad=min(57,(room-minimum)/2)
        let both=room>=2*minimum+2*pad+55
        let maximum=both ? (room-2*pad-55)/2:room-2*pad
        let wanted=min(maximum,run)
        var result=[StackRamp]()
        for end in [1,-1] {
            for up in [true,false] {
                let side=up ? end:-end
                guard !l.section.driveSide(side).isEmpty,!h.section.driveSide(side*alignment).isEmpty else{continue}
                if !both && result.contains(where:{$0.sign==side}) {continue}
                let start=end>0 ? begin+pad:finish-pad
                var chosen:StackRamp?
                for slide:Float in [0,18,-15,36,-25,57,84,110,145,190,235,280,355,426,526] {
                    let base=start+Float(end)*slide
                    let goal=base+Float(end)*wanted
                    guard min(base,goal)>begin+18,max(base,goal)<finish-18 else{continue}
                    let deck=axes.deck.closest(axes.ground.point(goal).plane)
                    let link=StackRamp(lower:l.id,upper:h.id,lowAt:base,highAt:deck,sign:side,alignment:alignment,climbing:up)
                    if overlaps(link,neighbors.compactMap(\.connector)+result) {continue}
                    if !free(link,l,h,net){continue}
                    chosen=link;break
                }
                if let chosen {result.append(chosen)}
            }
        }
        return result
    }
    func overlaps(_ trial:StackRamp,_ others:[StackRamp])->Bool {
        let a=trial.lowAt,b=axes.ground.closest(axes.deck.point(trial.highAt).plane)
        for sibling in others {
            if sibling.lower==lower {
                if sibling.sign==trial.sign {
                    if sibling.upper==upper {
                        let c=sibling.lowAt,d=axes.ground.closest(axes.deck.point(sibling.highAt).plane)
                        if min(max(a,b),max(c,d))+39>max(min(a,b),min(c,d)) {return true}
                    }else if abs(sibling.lowAt-a)<125 {return true}
                }else if abs(sibling.lowAt-a)<10 && abs(sibling.lowAt-a)>0.025 {return true}
            }
            if sibling.upper==upper && abs(sibling.highAt-trial.highAt)<10 &&
                (sibling.upperSign==trial.upperSign || abs(sibling.highAt-trial.highAt)>0.025) {return true}
        }
        return false
    }
    func free(_ link:StackRamp,_ l:Road,_ h:Road,_ net:Network?)->Bool {
        for (r,axis,s) in [(l,axes.ground,link.lowAt),(h,axes.deck,link.highAt)] {
            guard s>12 && s<axis.length-12,!r.medianClear(s,margin:26) else{return false}
            if (r.navigation ?? []).contains(where:{s+60>axis.stations[$0.from] && s-60<axis.stations[$0.to]}) {return false}
            if let net {
                for j in net.byRoad[r.id] ?? [] {
                    let node=net.junctions[j]
                    if node.rampTies != nil || node.continuous {continue}
                    let d=node.center.plane-axis.point(s).plane
                    let along=dot(d,axis.tangent(s))*Float(r.id==lower ? link.away:-link.away*alignment)
                    if length(d)<node.span+26 || (r.id==lower && along>0 && length(d)<node.span+115) {return false}
                }
            }
        }
        return true
    }
}
