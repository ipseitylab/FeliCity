import Foundation
import simd
import FelicityContracts

extension Plan {
    /// Restrict each survey to nearby roads. In the live editor the existing
    /// segment index keeps this independent of the size of the whole city.
    mutating func designStacks(starting first:Int,_ land:Land,_ net:Network?,protecting:Town?=nil)throws {
        guard let start=roads.firstIndex(where:{$0.id>=first}),start>0 else{return}
        let elevated=roads.prefix(start).contains{($0.section.elevation>=5.65 || $0.works?.contains{$0.form == .bridge}==true) && $0.deckCandidate}
        if !elevated && roads[start...].allSatisfy({$0.section.elevation<5.65 && $0.works?.contains{$0.form == .bridge} != true}) {return}
        let indices=Dictionary(uniqueKeysWithValues:roads.indices.map{(roads[$0].id,$0)})
        let end=roads.count
        // The live index predates the stroke. Build a survey only for a
        // real overlap and include *all* new cross streets before routing.
        var surveyed:Network?
        for i in start..<end where roads[i].deckCandidate {
            var near=Set<Int>()
            let added=roads[i]
            if let net {
                for k in stride(from:0,to:added.path.count,by:5) {
                    let p=added.path[k]
                    net.around(p.plane){s in
                        if abs(p.y-s.a.y)>4.5,distance_squared(p.plane,s.a.plane)<30*30,
                           let j=indices[s.road],j<start {near.insert(j)}
                    }
                }
            }else{near.formUnion(0..<start)}
            for j in near.sorted() where roads[j].deckCandidate {
                guard let pair=StackSurvey.find(added,roads[j]),let low=indices[pair.lower],let high=indices[pair.upper] else{continue}
                if surveyed==nil {surveyed=try Network(self,land:land)}
                try install(pair,low,high,land,surveyed)
            }
        }
        let active=Set(roads[start..<end].map(\.id))
        try crossWork(on:active,land:land,cache:roads.count==end ? surveyed:nil,protecting:protecting)
    }
    private mutating func install(_ survey:StackSurvey,_ low:Int,_ high:Int,_ land:Land,_ net:Network?,preserve:[Road]=[])throws {
        let deck=roads[high]
        try roads[low].reserve(for:deck.id)
        let street=roads[low]
        let links=survey.proposed(street,deck,roads,net)
        var installed=Set<Int>()
        // Keep the player's handles and IDs while changing the cross section.
        for old in preserve {
            guard let link=old.connector,link.adjusted,
              street.section.stacking != .viaduct,deck.section.stacking != .viaduct,
              survey.free(link,street,deck,net),
              !survey.overlaps(link,roads.compactMap(\.connector)),
              var replacement=try? link.build(street,deck,land:land,id:old.id,axes:survey.axes,network:nil)
            else{continue}
            replacement.orders=old.orders
            replacement.section.laneControl=old.section.laneControl
            roads.append(replacement);installed.insert(old.id)
        }
        for link in links {
            let previous=preserve.first{$0.connector?.similar(link)==true}
            if let previous,installed.contains(previous.id){continue}
            if survey.overlaps(link,roads.compactMap(\.connector)){continue}
            guard var ramp=try? link.build(street,deck,land:land,id:previous?.id ?? nextID,axes:survey.axes,network:preserve.isEmpty ? net:nil) else{continue}
            if let previous {
                ramp.orders=previous.orders;ramp.section.laneControl=previous.section.laneControl
            }else{nextID+=1}
            roads.append(ramp)
        }
    }
    mutating func rebuildStack(_ id:Int,_ land:Land,_ net:Network?)throws {
        let manual=roads.filter{$0.manual != nil && $0.connector?.touches(id)==true}
        let prior=roads.filter{$0.manual==nil && $0.connector?.touches(id)==true}
        guard let subject=roads.first(where:{$0.id==id}) else{throw Violation("pickRoad")}
        if manual.isEmpty && prior.isEmpty && subject.reservation==nil && !roads.contains(where:{$0.reservation?.decks.contains(id)==true}) &&
            !roads.contains(where:{$0.deckCandidate && $0.section.elevation>=5.65}){return}
        let centers=hubCenters(touching:id)
        let shared=hubBranches(at:centers)
        let grouped=Set(shared.map(\.id))
        roads.removeAll{$0.connector?.touches(id)==true || grouped.contains($0.id)}
        for i in roads.indices where roads[i].reservation != nil {
            if roads[i].id==id {
                let decks=roads[i].reservation?.decks ?? []
                for d in decks {roads[i].release(deck:d)}
            }else{roads[i].release(deck:id)}
        }
        guard let k=roads.firstIndex(where:{$0.id==id}),roads[k].deckCandidate else{
            if !manual.isEmpty || !shared.isEmpty {throw Violation("rampEnds")}
            return
        }
        let count=roads.count
        for j in 0..<count where j != k && roads[j].deckCandidate {
            guard let pair=StackSurvey.find(roads[k],roads[j]) else{continue}
            let low=roads[k].id==pair.lower ? k:j,high=low==k ? j:k
            let saved=prior.filter{$0.connector?.touches(roads[j].id)==true}
            try install(pair,low,high,land,net,preserve:saved.filter{$0.connector?.bend==nil})
        }
        try refitBranches(shared,land:land)
        let former=prior.filter{$0.connector?.bend != nil && !grouped.contains($0.id)}
        try crossWork(on:[id],land:land,preserve:former,preserving:centers)
        for saved in manual {
            guard let profile=saved.manual else{continue}
            var replacement=try profile.build(self,land:land,style:saved.section,id:saved.id)
            guard replacement.connector != nil else{throw Violation("rampEnds")}
            replacement.orders=saved.orders
            roads.append(replacement)
        }
        removeTransferRules(Set(prior.map(\.id)))
    }
    mutating func moveRamp(_ id:Int,low:Float,high:Float,land:Land,net:Network?)throws {
        guard low.isFinite,high.isFinite,let i=roads.firstIndex(where:{$0.id==id}),var r=roads[i].connector,
            let l=roads.first(where:{$0.id==r.lower}),let h=roads.first(where:{$0.id==r.upper}) else{throw Violation("rampEnds")}
        if roads[i].manual != nil {throw Violation("manualTies")}
        if r.diamond {try moveDiamond(id,r,low:low,high:high,land:land);return}
        r.lowAt=low;r.highAt=high;r.adjusted=true
        if let bend=r.bend {
            let axis=Chainage(l.path)
            let network=try net ?? Network(self,land:land)
            guard let pair=CrossSurvey(l,h,near:axis.point(bend.ground).plane),
                  pair.fits(r,network,roads.filter{$0.id != id}.compactMap(\.connector)) else{throw Violation("rampConflict")}
            var branch=try r.build(l,h,land:land,id:id,axes:pair.axes,network:network)
            branch.orders=roads[i].orders;branch.section.laneControl=roads[i].section.laneControl
            var trial=self;trial.roads[i]=branch
            try trial.validate()
            self=trial;return
        }
        guard let survey=StackSurvey.find(l,h),survey.free(r,l,h,net),
              !survey.overlaps(r,roads.filter{$0.id != id}.compactMap(\.connector)) else{throw Violation("rampConflict")}
        var rebuilt=try r.build(l,h,land:land,id:id,axes:survey.axes,network:net)
        rebuilt.orders=roads[i].orders
        rebuilt.section.laneControl=roads[i].section.laneControl
        roads[i]=rebuilt
        try validate()
    }
    mutating func elevate(_ id:Int,style:Section,land:Land,net:Network?)throws {
        guard let r=roads.first(where:{$0.id==id}),r.deckCandidate,!r.hasTunnel,
            style.elevation>=6,style.kind != .slip,style.kind != .rail,
            r.reservation==nil else{throw Violation("stackHost")}
        let line=net?.fitted(r) ?? r.path
        let path=line.map{$0+V3(0,style.elevation-r.section.elevation,0)}
        let base=nextID
        add(path,style)
        roads[roads.count-1].surveyWorks(land)
        try designStacks(starting:base,land,net)
        try validate()
    }
}
