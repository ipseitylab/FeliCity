import Foundation
import simd
import FelicityContracts

extension TransferCurve {
    /// Depart the mainline in its outside lane, ease away past the protected
    /// service strips, then meet the surface road normal to its centreline.
    /// Only the upper terminal is a taper. The last metres at the lower
    /// terminal are straight and level for the stop line and pedestrian phase.
    func diamond(_ link:StackRamp,_ lower:Road,_ upper:Road,land:Land,id:Int,
                 groundAxis:Chainage,deckAxis:Chainage,network:Network?)throws->Road {
        guard valid,lower.section.kind != .freeway,groundAxis.length>=ground,deckAxis.length>=deck,
              lower.span(at:groundAxis.index(link.lowAt)) != .tunnel,
              let high=RampSocket(upper,axis:deckAxis,sign:link.upperSign,station:link.highAt,
                                  out:!link.climbing,taper:link.taper,upper:true,rise:nil,fitted:true),
              high.inside else{throw Violation("rampEnds")}
        let foot=groundAxis.point(link.lowAt)
        let a=high.body.plane,u=high.bearing
        let n=groundAxis.normal(link.lowAt)
        let v:V2
        if link.singlePoint {
            // A terminal street can end under the deck. Open the four
            // quadrants into a single signalized intersection. The upper
            // road stays continuous; do not add a fictitious fourth leg.
            let angle:Float=0.62
            let side:Float=link.climbing ? -1:1
            v=u*cos(angle)-perp(u)*(side*sin(angle))
        }else{v=n*(dot(n,foot.plane-a)<0 ? -1:1)}
        let apron=max(link.singlePoint ? 28:24,lower.section.half+12)
        let b=foot.plane-v*apron
        let chord=b-a
        let span=length(chord)
        guard span>68,span<1700,dot(u,chord)>span*0.32,dot(v,chord)>span*0.12 else{throw Violation("rampLength")}
        let lead=clamp(span*0.34,22,216)
        let c=a+u*lead,d=b-v*min(lead,dot(v,chord)*0.52)
        let count=Int(ceil(span/2.15))
        var path=high.samples()
        for i in 1...count {
            path.append(xyz(Alignment.cubic(a,c,d,b,Float(i)/Float(count)),0))
        }
        let steps=Int(ceil(apron/2.5))
        for i in 1...steps {path.append(xyz(foot.plane-v*(apron*Float(steps-i)/Float(steps)),foot.y))}
        path.reverse()
        let run=Chainage(path)
        // A motorway without service strips can descend directly after
        // leaving the through lanes. A footway or cycle lane needs a short
        // overflight before we can start the descent to the stop bar.
        let start=high.at(high.taper*0.57*0.77).y+0.018
        var peak=start
        if high.service {
            for i in 0...5 {peak=max(peak,high.at(high.apron+Float(i)*12).y+7.32)}
        }
        let end=RampCrest.End(high,level:peak)
        let hold=high.service ? max(high.apron+47,end.lead+end.run):end.lead
        let distance=run.length-hold-apron
        guard distance>31,abs(peak-foot.y)<=distance*0.0818 else{throw Violation("rampGradient")}
        for i in path.indices {
            let s=run.stations[i],t=run.length-s
            path[i].y=t<=hold ? end.height(t,peak):mixF(foot.y,peak,StackRamp.gradeFraction((s-apron)/distance))
        }
        return try finish(path,run:run,link:link,lower:lower,upper:upper,high:high,
                          land:land,id:id,network:network)
    }
}

extension HubRamps {
    /// Two opposing slips can share one set of lights. Skew or fan-shaped
    /// crossings can use separate T junctions on neighbouring surface arms.
    /// A partial diamond must not displace a more complete directional layout.
    func diamond(_ net:Network,land:Land,existing:[StackRamp],starting:Int,
                 preserve:[Road],sites:TransferSites?,trace:Bool)->[Road] {
        let sockets=singlePoint ? groups:groups.filter{$0[0].move.right}
        guard sockets.count==4 else{return []}
        for scale:Float in singlePoint ? [1]:[1,0.8,1.19,0.63,1.39] {
            var roads=[Road](),planned=existing,mask=BranchClearance(),next=starting
            var terminals=[ArmID:Float]()
            for candidates in sockets {
                let options=candidates.sorted{a,b in
                    func grade(_ o:Option)->Float {
                        let p=o.pair
                        let angle=dot(p.axes.ground.tangent(p.bottom),p.axes.deck.tangent(p.top))
                        return o.score-angle*Float(o.move.sign*o.move.other)*1.24
                    }
                    return grade(a)>grade(b)
                }
                branch: for o in options {
                    let p=o.pair,m=o.move
                    guard p.lower.section.kind != .freeway,p.lower.section.way == .both,
                          o.reach.x>78,o.reach.y>175 else{continue}
                    let previous=preserve.first{$0.connector.map(o.matches)==true}
                    let distance=clamp(min(o.reach.y*0.29,142)*scale,68,o.reach.x)
                    let low=singlePoint ? p.bottom:terminals[o.secondary] ?? p.bottom-Float(m.lowerAway)*distance
                    let taper=clamp(o.reach.y*0.1,35,50)
                    let turn=TransferCurve(form:.diamondRamp,ground:p.bottom,deck:p.top,radius:distance)
                    var choices=[StackRamp]()
                    if let old=previous?.connector,old.diamond,old.singlePoint==singlePoint,old.adjusted,abs(old.lowAt-p.bottom)<=o.reach.x,
                       abs(old.highAt-p.top)<=o.reach.y,abs(old.lowAt-(terminals[o.secondary] ?? old.lowAt))<0.001 {
                        choices.append(old)
                    }
                    for factor:Float in [1,0.88,0.76,0.67] {
                        let high=p.top-Float(m.upperAway)*min(o.reach.y,560)*factor
                        choices.append(StackRamp(lower:p.lower.id,upper:p.upper.id,lowAt:low,highAt:high,
                                                 sign:m.sign,alignment:m.sign*m.other,climbing:m.up,taper:taper,bend:turn))
                    }
                    for (i,link) in choices.enumerated() {
                        if Task.isCancelled {return []}
                        guard p.fits(link,net,planned) else{continue}
                        do {
                            var r=try link.build(p.lower,p.upper,land:land,id:previous?.id ?? next,
                                                 axes:p.axes,network:net)
                            guard mask.clear(r),sites?.clears(r) != false else{continue}
                            if let old=previous {
                                r.orders=old.orders
                                if old.connector?.diamond==true {r.section.laneControl=old.section.laneControl}
                            }else{next+=1}
                            terminals[o.secondary]=link.lowAt
                            roads.append(r);planned.append(link);mask.add(r)
                            break branch
                        }catch{
                            if trace && i==0 {print("Diamond",o.key,link.lowAt,link.highAt,error)}
                        }
                    }
                }
            }
            if roads.count==sockets.count {return roads}
        }
        return []
    }
}

extension Plan {
    /// A surface terminal is one junction, even if it has branches to two
    /// different upper road IDs. Refit both arms or leave the plan unchanged.
    mutating func moveDiamond(_ id:Int,_ old:StackRamp,low:Float,high:Float,land:Land)throws {
        let members=roads.indices.filter { i in
            guard let link=roads[i].connector else{return false}
            return link.diamond && link.lower==old.lower && abs(link.lowAt-old.lowAt)<0.001
        }
        guard (1...(old.singlePoint ? 4:2)).contains(members.count),let l=roads.first(where:{$0.id==old.lower}),
              let origin=old.bend,old.singlePoint ? low==origin.ground:
                (low-origin.ground)*(old.lowAt-origin.ground)>0 && abs(low-origin.ground)>=53,
              (high-origin.deck)*(old.highAt-origin.deck)>0 else{throw Violation("rampEnds")}
        let ids=Set(members.map{roads[$0].id})
        var interim=self
        interim.roads.removeAll{ids.contains($0.id)}
        interim.removeTransferRules(ids)
        let net=try Network(interim,land:land)
        let axis=Chainage(l.path)
        var trial=self,planned=interim.roads.compactMap(\.connector),mask=BranchClearance()
        for i in members {
            let road=roads[i]
            guard var r=road.connector,let bend=r.bend,
                  let h=roads.first(where:{$0.id==r.upper}),
                  let pair=CrossSurvey(l,h,near:axis.point(bend.ground).plane) else{throw Violation("rampEnds")}
            r.lowAt=low;r.adjusted=true
            if road.id==id {r.highAt=high}
            guard pair.fits(r,net,planned) else{throw Violation("rampConflict")}
            var branch=try r.build(l,h,land:land,id:road.id,axes:pair.axes,network:net)
            guard mask.clear(branch) else{throw Violation("rampConflict")}
            branch.orders=road.orders
            branch.section.laneControl=road.section.laneControl
            mask.add(branch);planned.append(r);trial.roads[i]=branch
        }
        // Preserve local signal settings as the junction moves along the street.
        for k in (trial.junctionSettings ?? []).indices {
            guard let item=trial.junctionSettings?[k],item.roads.contains(old.lower),
                  item.roads.contains(where:ids.contains),distance_squared(item.anchor,axis.point(old.lowAt))<25 else{continue}
            trial.junctionSettings?[k].anchor=axis.point(low)
        }
        try trial.validate()
        self=trial
    }
}
