import Foundation
import simd
import FelicityContracts

/// A survey can have one road per arm, a single through road for both
/// arms, or several roads below a viaduct. Allocate each direction of
/// the upper carriageway one left and one right movement per side.
struct HubRamps {
    struct Slot:Hashable {
        let main:ArmID
        let up,right:Bool
    }
    struct Option {
        let pair:CrossSurvey
        let move:CrossSurvey.Movement
        let reach:V2
        let score:Float
        var key:Slot {
            Slot(main:ArmID(road:pair.upper.id,along:-move.upperAway),up:move.up,right:move.right)
        }
        var secondary:ArmID {ArmID(road:pair.lower.id,along:-move.lowerAway)}
        func matches(_ r:StackRamp)->Bool {
            guard r.lower==pair.lower.id,r.upper==pair.upper.id,let bend=r.bend else{return false}
            return move.matches(r) && abs(bend.ground-pair.bottom)<35 && abs(bend.deck-pair.top)<35
        }
    }
    let radius:Float
    let groups:[[Option]]
    init(_ pairs:[CrossSurvey],radius:Float,limits:[ArmID:Float]=[:]) {
        self.radius=radius
        var choices=[Slot:[Option]](),order=[Slot]()
        for pair in pairs {
            let l=pair.axes.ground,h=pair.axes.deck
            for move in pair.movements {
                let low=ArmID(road:pair.lower.id,along:-move.lowerAway)
                let high=ArmID(road:pair.upper.id,along:-move.upperAway)
                let a=min(radius,limits[low] ?? radius,(low.along<0 ? pair.bottom:l.length-pair.bottom)-31)
                let b=min(radius,limits[high] ?? radius,(high.along<0 ? pair.top:h.length-pair.top)-31)
                guard min(a,b)>50 else{continue}
                let cosine=dot(l.tangent(pair.bottom),h.tangent(pair.top))*Float(move.sign*move.other)
                let score=min(a,b)/max(1,radius)-abs(cosine)*0.55+cosine*0.14
                let item=Option(pair:pair,move:move,reach:V2(a,b),score:score)
                if choices[item.key]==nil {order.append(item.key)}
                choices[item.key,default:[]].append(item)
            }
        }
        groups=order.map{choices[$0]!.sorted{$0.score>$1.score}}.sorted{
            let a=$0[0],b=$1[0]
            if a.move.right != b.move.right {return !a.move.right}
            if a.move.up != b.move.up {return !a.move.up}
            return a.key.main<b.key.main
        }
    }
    var singlePoint:Bool {
        guard groups.count==4,let first=groups.first?.first else{return false}
        let pair=first.pair
        return min(pair.bottom,pair.axes.ground.length-pair.bottom)<0.005 &&
            groups.allSatisfy{$0.count==1 && $0.first?.secondary==first.secondary} &&
            Set(groups.map{$0[0].key.main}).count==2
    }
    func desired(_ policy:CrossDesign)->Int {
        if policy == .crossDiamond && singlePoint {return 4}
        return groups.filter{policy != .crossStraight && ((policy != .crossOuter && policy != .crossDiamond) || $0[0].move.right)}.count
    }

    /// Vary both nose positions independently. Tangents and levels are
    /// re-sampled for each trial. The terrain and 3D obstacle checks are
    /// shared with the per-ramp endpoint editor.
    private func links(_ o:Option,_ strategy:CrossDesign,scale:Float,lead:Float)->[StackRamp] {
        let p=o.pair,m=o.move
        let form:TransferCurve.Form=m.right ? .rightSlip:
            strategy == .crossLeaf ? .loopRamp:strategy == .crossFly ? .skyRamp:.turbineRamp
        let limit=o.reach
        if form == .loopRamp {
            let service=p.lower.section.walk || p.upper.section.walk || p.lower.section.custom || p.upper.section.custom
            return [Float(1),1.16,0.84,1.4,0.7].compactMap {
                let r=min(limit.x,limit.y)*(service ? 0.21:0.135)*scale*$0
                guard r>=35,r<=235,let q=p.propose(m,form:form,scale:r),
                      abs(q.lowAt-p.bottom)+2.3*r<limit.x,abs(q.highAt-p.top)+2.3*r<limit.y else{return nil}
                return q
            }
        }
        let small=min(limit.x,limit.y)
        let compact=small<490 && small>=390 && p.upper.section.walk && groups.allSatisfy{$0.count==1}
        let reserve:Float=m.right ? 0:clamp((small-400)*0.45+53,compact ? 108:53,152)
        let extent=(limit-V2(repeating:reserve))*scale
        let taper:Float=lead>0 ? lead:compact ? 41:small<440 ? 44:52
        let step=max(16,min(46,min(extent.x,extent.y)*0.094))
        let offsets:[V2]=[.zero,[-1,-1],[1,1],[-1,0],[0,-1],[1,0],[0,1],[-2,-2],[-3,-3],[-2,0],[0,-2]]
        let ground=p.axes.ground,deck=p.axes.deck
        let upperLevel=deck.point(p.top).y
        var trials=[StackRamp]()
        for offset in offsets {
            let gap=extent+offset*step
            guard min(gap.x,gap.y)>111,gap.x<=limit.x+0.01,gap.y<=limit.y+0.01 else{continue}
            let u=p.bottom-Float(m.lowerAway)*gap.x
            let v=p.top-Float(m.upperAway)*gap.y
            let end=max(ground.point(u).y,deck.point(v).y)
            let service=p.lower.section.walk || p.upper.section.walk || p.lower.section.custom || p.upper.section.custom
            let summit:Float
            if m.right {
                let ahead=min(188,min(gap.x,gap.y)-15)
                let next=max(ground.point(u+Float(m.lowerAway)*ahead).y,deck.point(v+Float(m.upperAway)*ahead).y)
                summit=max(end+(service ? 7.85:0),ground.point(p.bottom).y+7.85,next+(service ? 8.18:0))
            }else{
                summit=max(upperLevel,end)+(compact ? (m.up ? 6.88:13.82):(m.up ? 7.85:15.55))
            }
            let width=max(23,min(144,(min(gap.x,gap.y)-taper)*(offset.x == offset.y && offset.x<0 ? 0.17:0.215)))
            let curve=TransferCurve(form:form,ground:p.bottom,deck:p.top,radius:width,summit:summit,fittedRise:true)
            trials.append(StackRamp(lower:p.lower.id,upper:p.upper.id,lowAt:u,highAt:v,sign:m.sign,
                                   alignment:m.sign*m.other,climbing:m.up,taper:taper,bend:curve))
        }
        return trials
    }
    func design(_ policy:CrossDesign,_ net:Network,land:Land,others:[Road],starting:Int,
                preserve:[Road]=[],sites:TransferSites?=nil,trace:Bool=false)->[Road] {
        guard policy != .crossStraight else{return []}
        let strategies:[CrossDesign]=policy == .crossSurvey ? [.crossTurbine,.crossFly,.crossLeaf,.crossOuter]:[policy]
        let existing=others.compactMap(\.connector)
        func compactLayout()->[Road] {
            diamond(net,land:land,existing:existing,starting:starting,preserve:preserve,sites:sites,trace:trace)
        }
        let small=radius<=(singlePoint ? 540:470) && !preserve.contains(where:{$0.connector?.adjusted==true})
        if policy == .crossDiamond || (policy == .crossSurvey && small) {
            let branches=compactLayout()
            if policy == .crossDiamond || !branches.isEmpty {return branches}
        }
        var best=[Road]()
        for strategy in strategies {
            // Collectors shorten only the surface approaches. A common
            // reach is a second fit for a crowded, asymmetric fan.
            let cap=groups.compactMap{$0.first.map{min($0.reach.x,$0.reach.y)}}.min() ?? radius
            var trials:[(Float,Float,Float)]=[(1,radius,0)]
            // On the single approach of a T junction a second turn needs
            // to clear the back of the first merge. Fit the length of the
            // transition independently before shrinking the footprint.
            if groups.count==4 && cap<550 && strategy != .crossLeaf {
                trials+=[48,36,52].map{(1,radius,$0)}
            }
            trials+=[0.91,0.8,0.68,0.53].map{($0,radius,0)}
            if cap>=340 && cap<radius-16 && groups.contains(where:{$0.count>1}) {
                trials+=[1,0.91,0.8].map{($0,cap,0)}
            }
            for (scale,ceiling,lead) in trials {
                var result=[Road](),planned=existing,mask=BranchClearance(),next=starting
                var used=Set<ArmID>()
                for group in groups {
                    if strategy == .crossOuter && !group[0].move.right {continue}
                    // Prefer unused surface approaches on multi-leg sites.
                    let sorted=group.sorted{a,b in
                        let scoreA=a.score-(used.contains(a.secondary) ? 0.55:0)
                        let scoreB=b.score-(used.contains(b.secondary) ? 0.55:0)
                        return scoreA>scoreB
                    }
                    candidate: for option in sorted {
                        let pair=option.pair
                        let old=preserve.first{r in r.connector.map(option.matches) ?? false}
                        let reach=V2(min(ceiling,option.reach.x),min(ceiling,option.reach.y))
                        let choice=Option(pair:pair,move:option.move,reach:reach,score:option.score)
                        var trials=links(choice,strategy,scale:scale,lead:lead)
                        if let r=old?.connector,r.adjusted,r.bend?.form==trials.first?.bend?.form,
                           abs(r.lowAt-pair.bottom)<=option.reach.x,abs(r.highAt-pair.top)<=option.reach.y {
                            trials.insert(r,at:0)
                        }
                        for (i,trial) in trials.enumerated() {
                            if Task.isCancelled {return []}
                            guard pair.fits(trial,net,planned) else{continue}
                            do {
                                var road=try trial.build(pair.lower,pair.upper,land:land,id:old?.id ?? next,axes:pair.axes,network:net)
                                guard mask.clear(road),sites?.clears(road) != false else{
                                    if trace && i==0 {print("Hub branch conflict",option.key)}
                                    continue
                                }
                                if let old {
                                    road.orders=old.orders
                                    if old.connector?.bend?.form==trial.bend?.form {road.section.laneControl=old.section.laneControl}
                                }else{next+=1}
                                result.append(road);planned.append(trial);mask.add(road)
                                used.insert(option.secondary)
                                break candidate
                            }catch{
                                if trace && i==0 {print("Hub",option.key,trial.lowAt,trial.highAt,error)}
                            }
                        }
                    }
                }
                if trace {print("Hub",strategy,scale,result.count,"of",desired(policy))}
                if result.count>best.count {best=result}
                if best.count==desired(policy) {return best}
                if result.count==desired(strategy) {break}
            }
        }
        if policy == .crossSurvey && !small && best.count<desired(policy) {
            let compact=compactLayout()
            if !compact.isEmpty {return compact}
        }
        return best
    }
}
