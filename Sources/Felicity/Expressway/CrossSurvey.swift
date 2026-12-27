import Foundation
import simd
import FelicityContracts

struct CrossSurvey {
    let lower,upper:Road
    let axes:StackSurvey.Pair
    let bottom,top:Float
    let clearance:Float
    init?(_ l:Road,_ h:Road,near point:V2) {
        guard l.deckCandidate,h.deckCandidate,l.id != h.id else{return nil}
        let a=Chainage(l.path),b=Chainage(h.path)
        guard min(a.length,b.length)>154 else{return nil}
        let u=a.closest(point),v=b.closest(point)
        let p=a.point(u),q=b.point(v)
        guard distance_squared(p.plane,q.plane)<3.2,abs(cross2(a.tangent(u),b.tangent(v)))>0.46,
              q.y>=p.y+6.2,q.y-p.y<36,
              l.span(at:a.index(u)) != .tunnel,h.span(at:b.index(v)) != .tunnel else{return nil}
        axes=StackSurvey.Pair(ground:a,deck:b)
        lower=l;upper=h;bottom=u;top=v;clearance=q.y-p.y
    }

    struct Movement {
        var sign,other:Int
        var up:Bool
        var right:Bool
        func matches(_ r:StackRamp)->Bool {sign==r.sign && other==r.upperSign && up==r.climbing}
        var lowerAway:Int {up ? sign:-sign}
        var upperAway:Int {up ? -other:other}
    }
    var movements:[Movement] {
        var rows=[Movement]()
        for up in [true,false] {
            for sign in [-1,1] where !lower.section.driveSide(sign).isEmpty {
                for other in [-1,1] where !upper.section.driveSide(other).isEmpty {
                    let a=axes.ground.tangent(bottom)*Float(sign)
                    let b=axes.deck.tangent(top)*Float(other)
                    let right=up ? cross2(a,b)>0:cross2(b,a)>0
                    rows.append(Movement(sign:sign,other:other,up:up,right:right))
                }
            }
        }
        return rows
    }

    /// Opposite sides can share a physical chainage. Ties on the same
    /// carriageway require room to finish the previous merge, and cannot
    /// fall inside another junction, U-turn pocket or shipping span.
    func fits(_ r:StackRamp,_ net:Network,_ others:[StackRamp])->Bool {
        for (road,axis,s,side,along) in [(lower,axes.ground,r.lowAt,r.sign,r.away),
                                          (upper,axes.deck,r.highAt,r.upperSign,-r.away*r.alignment)] {
            if r.singlePoint && road.id==r.lower {
                guard min(s,axis.length-s)<0.005,!road.medianClear(s,margin:32),
                      road.navigation?.contains(where:{$0.contains(axis.index(s))}) != true else{return false}
                for other in others where other.touches(road.id) && !other.singlePoint {
                    let at=other.lower==road.id ? other.lowAt:other.highAt
                    if abs(at-s)<other.taper+40 {return false}
                }
                continue
            }
            let buffer:Float=r.bend?.form == .loopRamp ? r.taper+51:28
            guard s>buffer,s<axis.length-buffer,!road.medianClear(s,margin:25) else{return false}
            if (road.navigation ?? []).contains(where:{s+63>axis.stations[$0.from] && s-63<axis.stations[$0.to]}) {return false}
            let p=axis.point(s).plane
            for i in net.byRoad[road.id] ?? [] {
                let n=net.junctions[i]
                if n.rampTies != nil || n.continuous {continue}
                let delta=n.center.plane-p
                let terminal=r.diamond && road.id==r.lower
                let required=n.span+(terminal ? 44:dot(delta,axis.tangent(s))*Float(along)>0 ? r.taper+21:25)
                if length_squared(delta)<required*required {return false}
            }
            for q in others where q.touches(road.id) {
                let same=road.id==q.lower
                let d=abs(s-(same ? q.lowAt:q.highAt))
                let sign=same ? q.sign:q.upperSign
                if (r.diamond && road.id==r.lower) || (q.diamond && same) {
                    if d<0.001,r.diamond,q.diamond,side != sign,r.climbing != q.climbing {continue}
                    if d<max(65,r.taper+28,q.taper+28) {return false}
                }
                if side==sign && d<RampTie.separation(q,r) {return false}
                if side != sign && d>0.001 && d<10 {return false}
            }
        }
        return true
    }

    /// Express both ramp ends as signed distances from the crossing. The
    /// same arithmetic handles rotated axes and reverse drawing order.
    func propose(_ m:Movement,form:TransferCurve.Form,scale:Float,lead:Float=0,tail:Float=0)->StackRamp? {
        let a=axes.ground,b=axes.deck
        let reach=scale
        let crown=form == .skyRamp ? max(a.point(bottom).y,b.point(top).y)+(m.up ? 7.65:15.3):nil
        let taper:Float=form == .loopRamp ? 47:56
        guard let low=RampSocket(lower,axis:a,sign:m.sign,station:bottom,out:m.up,
                                 taper:taper,upper:false,rise:crown),
              let high=RampSocket(upper,axis:b,sign:m.other,station:top,out:!m.up,
                                  taper:taper,upper:true,rise:crown) else{return nil}
        var u=bottom-Float(m.lowerAway)*(low.apron+reach+lead)
        var v=top-Float(m.upperAway)*(high.apron+reach+tail)
        if form == .loopRamp {
            let first=m.up ? low:high,last=m.up ? high:low
            let dir=first.axis.tangent(first.station)*Float(first.sign)
            let out=last.axis.tangent(last.station)*Float(last.sign)
            let x=perp(out)*(last.shelf+reach)-perp(dir)*(first.shelf+reach)
            let d=cross2(dir,out)
            guard d < -0.46 else{return nil}
            let dx=cross2(x,out)/d-first.apron
            let dz = -cross2(x,dir)/d-last.apron
            let du=(m.up ? dx:dz)+lead,dv=(m.up ? dz:dx)+tail
            guard min(du,dv)>=max(23,0.5*(taper+7)) else{return nil}
            u=bottom+Float(m.lowerAway)*du
            v=top+Float(m.upperAway)*dv
        }
        guard u>13,v>13,u<a.length-13,v<b.length-13 else{return nil}
        let curve=TransferCurve(form:form,ground:bottom,deck:top,radius:reach,summit:crown)
        return StackRamp(lower:lower.id,upper:upper.id,lowAt:u,highAt:v,sign:m.sign,
                         alignment:m.sign*m.other,climbing:m.up,taper:taper,bend:curve)
    }

    /// Solve complete families first; vary radius and slide individual
    /// contacts if a building frontage, other ramp or external road
    /// constrains a sector. Every accepted candidate is checked in 3D.
    func design(_ policy:CrossDesign,_ net:Network,land:Land,others:[Road],starting:Int,
                preserve:[Road]=[],sites:TransferSites?=nil,trace:Bool=false)->[Road] {
        guard policy != .crossStraight else{return []}
        if policy == .crossTurbine || policy == .crossDiamond {
            return HubRamps([self],radius:630).design(policy,net,land:land,others:others,starting:starting,
                                                      preserve:preserve,sites:sites,trace:trace)
        }
        let nearby=others.compactMap(\.connector)
        let pairs=movements
        var chosen=[Road]()
        let types:[TransferCurve.Form]=switch policy {
        case .crossSurvey:[.loopRamp,.skyRamp,.rightSlip]
        case .crossOuter:[.rightSlip]
        case .crossLeaf:[.loopRamp]
        case .crossFly:[.skyRamp]
        case .crossStraight,.crossTurbine,.crossDiamond:[]
        }
        let debug=trace
        for strategy in types {
            let inside=pairs.filter{!$0.right}
            let outside=pairs.filter{$0.right}
            let order=strategy == .rightSlip ? outside:inside+outside
            let large=lower.section.walk || upper.section.walk || lower.section.custom || upper.section.custom
            let trials:[Float]=switch strategy {
            case .loopRamp:large ? [132,155,103,176,82,64]:[68,59,84,103,126,146]
            case .skyRamp,.turbineRamp:[131,104,165,87]
            case .diamondRamp,.rightSlip:[max(103,clearance*6.8),83,66,138,171,226]
            }
            for scale in trials {
                if Task.isCancelled {return []}
                var result=[Road](),planned=nearby,mask=BranchClearance()
                var next=starting
                for m in order {
                    let form:TransferCurve.Form=m.right ? .rightSlip:strategy
                    let previous=preserve.first{road in
                        guard let r=road.connector,let turn=r.bend,abs(turn.ground-bottom)<30 else{return false}
                        return m.matches(r)
                    }
                    let reach:Float
                    if !m.right {reach=scale}
                    else {
                        switch strategy {
                        case .loopRamp:reach=scale*5.6+42
                        case .skyRamp,.turbineRamp:reach=scale+max(337,clearance*13.8+254)
                        case .diamondRamp,.rightSlip:reach=scale
                        }
                    }
                    let w=max(14,min(54,scale*0.19))
                    let tweaks:[V2]=[.zero,[w,w],[-w,-w],[w,0],[0,w],[-w,0],[0,-w],[2*w,2*w],[-2*w,-2*w]]
                    for i in -1..<tweaks.count {
                        var link:StackRamp
                        if i<0 {
                            guard var old=previous?.connector,old.adjusted,old.bend?.form==form else{continue}
                            old.bend?.ground=bottom;old.bend?.deck=top
                            link=old
                        } else {
                            let move=tweaks[i]
                            guard let trial=propose(m,form:form,scale:reach,lead:move.x,tail:move.y) else{continue}
                            link=trial
                        }
                        if Task.isCancelled {return []}
                        guard fits(link,net,planned) else{continue}
                        do {
                            var ramp=try link.build(lower,upper,land:land,id:previous?.id ?? next,axes:axes,network:net)
                            guard sites?.clears(ramp) != false,mask.clear(ramp) else{
                                if debug && i==0 {print("Branch conflict",form,scale,m.sign,m.up)}
                                continue
                            }
                            if let previous {ramp.orders=previous.orders;ramp.section.laneControl=previous.section.laneControl}
                            else{next+=1}
                            result.append(ramp);mask.add(ramp);planned.append(link)
                            break
                        }catch{if debug && i==0 {print("Survey",form,scale,m.sign,m.up,error)}}
                    }
                }
                if debug {print("Family",strategy,scale,"served",result.count,"of",order.count)}
                if result.count>chosen.count {chosen=result}
                if result.count==pairs.count {return result}
                if strategy == .rightSlip && result.count==outside.count {break}
            }
        }
        return chosen
    }
}
