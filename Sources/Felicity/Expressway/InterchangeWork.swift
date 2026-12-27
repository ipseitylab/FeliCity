import Foundation
import simd
import FelicityContracts

extension Road {
    /// Raise just the envelope of the new overpass. Keep every horizontal
    /// sample, address index, outside span and connection at its old level.
    mutating func flyover(_ legs:[InterchangeSite.Leg],crest:Float,flat:Float,radius:Float,land:Land)throws {
        guard let anchor=legs.first,deckCandidate,reservation==nil else{throw Violation("hubProtected")}
        let ruler=Chainage(path)
        let grade=min(section.designSlope,0.085)
        var runs=[Int:DeckApproach]()
        for arm in legs {
            runs[arm.id.along]=try DeckApproach.fit(arm,axis:ruler,crest:crest,flat:flat,
                                                    reach:radius,maxGrade:grade)
        }
        var raised=IndexSet()
        for i in path.indices {
            let d=ruler.stations[i]-anchor.station
            let sign=d<0 ? -1:1
            guard let run=runs[sign] ?? (abs(d)<0.005 ? runs[-sign]:nil),abs(d)<flat+run.length else{continue}
            if span(at:i) == .tunnel || span(at:i-1) == .tunnel || navigation?.contains(where:{$0.contains(i)})==true {
                throw Violation("hubProtected")
            }
            path[i].y=run.level(abs(d)-flat)
            raised.insert(i)
        }
        var spans=[CivilSpan]()
        for i in 0..<(path.count-1) {
            var form=span(at:i)
            if raised.contains(i) || raised.contains(i+1) {
                let a=path[i],b=path[i+1],p=(a+b)*0.5
                guard abs(b.y-a.y)<=distance(a.plane,b.plane)*(grade+0.001) else{throw Violation("hubShort")}
                if p.y-land.h(p.plane)>1.38 || land.depth(p.plane)>0.4 {form = .bridge}
            }
            if let form {
                if spans.last?.form==form && spans.last?.end==i {spans[spans.count-1].end+=1}
                else{spans.append(CivilSpan(form:form,start:i,end:i+1))}
            }
        }
        works=spans
    }
}

extension InterchangeDraft {
    func shows(_ road:Road)->Bool {
        guard let main,let link=road.connector,main.hosts(link.upper) else{return false}
        return site.belongs(link)
    }
    func surveys(_ plan:Plan)->[CrossSurvey] {
        guard let main else{return []}
        let ids=Set(site.legs.map{$0.id.road})
        let hosts=plan.roads.filter{ids.contains($0.id)}
        var pairs=[CrossSurvey]()
        for upper in hosts where main.hosts(upper.id) {
            for lower in hosts where !main.hosts(lower.id) {
                if let pair=CrossSurvey(lower,upper,near:site.center.plane) {pairs.append(pair)}
            }
        }
        return pairs
    }
    func apply(to plan:inout Plan,land:Land,net:Network,protecting:Town?=nil)throws {
        guard (3...8).contains(site.legs.count),let main,site.mains.contains(main),
              (120...900).contains(radius),(7...24).contains(height) else{throw Violation("hubPickPair")}
        var next=plan
        for road in additions {
            guard next.nextID==road.id else{throw Violation("staleWork")}
            next.roads.append(road);next.nextID+=1
        }
        let old=next.roads.filter(shows)
        let former=next.roads.filter{collector($0) && $0.collector?.editable($0,plan,net,protecting)==true}
        let removed=Set((old+former).map(\.id))
        next.roads.removeAll{removed.contains($0.id)}
        let mainLegs=site.legs.filter{main.contains($0.id)}
        let others=site.legs.filter{!main.contains($0.id)}
        guard site.legs.allSatisfy({arm in next.roads.contains{$0.id==arm.id.road}}) else{throw Violation("staleWork")}
        if !site.fixed {
            let crest=site.center.y+height
            let width=next.roads.filter{road in others.contains{$0.id.road==road.id}}.map{$0.section.half}.max() ?? 8
            let sine=mainLegs.flatMap{a in others.map{abs(cross2(a.axis,$0.axis))}}.min() ?? 1
            guard sine>0.24 else{throw Violation("hubArmAngle")}
            let flat=max(28,(width+7)/sine)
            for i in next.roads.indices where main.hosts(next.roads[i].id) {
                let legs=mainLegs.filter{$0.id.road==next.roads[i].id}
                try next.roads[i].flyover(legs,crest:crest,flat:flat,radius:radius,land:land)
            }
            // A signal program for the removed at-grade junction must not
            // accidentally operate the remaining surface legs.
            next.junctionSettings?.removeAll{rule in
                distance_squared(site.center,rule.anchor)<144 && rule.roads.contains(where:main.hosts)
            }
            if next.junctionSettings?.isEmpty==true {next.junctionSettings=nil}
        }
        try Task.checkCancellation()
        let pairs=surveys(next)
        guard !pairs.isEmpty else{throw Violation("crossNoSpace")}
        let plots=protecting.map(TransferSites.init)
        var street=try next==plan ? net:Network(next)
        let count=next.roads.count
        let limits=try placeCollectors(in:&next,land:land,net:street,prior:former,sites:plots)
        if next.roads.count>count {street=try Network(next)}
        let survey=HubRamps(pairs,radius:radius,limits:limits)
        let routes=survey.design(design,street,land:land,others:next.roads,starting:next.nextID,
                                 preserve:old,sites:plots)
        try Task.checkCancellation()
        if routes.isEmpty && design != .crossStraight {throw Violation("crossNoSpace")}
        next.roads.append(contentsOf:routes)
        next.nextID=max(next.nextID,(routes.map(\.id).max() ?? 0)+1)
        for pair in pairs {
            guard let k=next.roads.firstIndex(where:{$0.id==pair.upper.id}) else{throw Violation("staleWork")}
            var orders=next.roads[k].crossOrders ?? []
            orders.removeAll{$0.matches(pair.lower.id,site.center.plane)}
            orders.append(TransferOrder(under:pair.lower.id,anchor:site.center.plane,policy:design,footprint:radius))
            next.roads[k].crossOrders=orders
        }
        next.removeTransferRules(removed)
        try next.validate()
        plan=next
    }
}
