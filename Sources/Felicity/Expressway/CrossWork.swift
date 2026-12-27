import Foundation
import simd
import FelicityContracts

/// Store per-crossing edits on the upper road. A corridor can pass over
/// several routes, with a through bridge at one and a transfer at another.
struct TransferOrder:Codable,Equatable,Sendable {
    let under:Int
    let anchor:V2
    let policy:CrossDesign
    var footprint:Float?
    func matches(_ bottom:Int,_ point:V2)->Bool {
        under==bottom && distance_squared(anchor,point)<35*35
    }
    var valid:Bool {under>0 && abs(anchor.x)<=WorldScale.half && abs(anchor.y)<=WorldScale.half && (120...900).contains(footprint ?? 120)}
}
extension Road {
    func transferOverride(_ x:Separation)->CrossDesign? {
        crossOrders?.first{$0.matches(x.bottom,x.center.plane)}?.policy
    }
}

extension Plan {
    /// Candidate search is performed only if a new road or the road it
    /// touches can request a transfer. A dense surface grid does no extra
    /// alignment solving. Each additional transfer sees the previous ones.
    mutating func crossWork(on subjects:Set<Int>,land:Land,cache:Network?=nil,
                            preserve:[Road]=[],specific:Separation?=nil,
                            request:CrossDesign?=nil,protecting:Town?=nil,preserving centers:[V2]=[])throws {
        let new=roads.filter{subjects.contains($0.id) && $0.deckCandidate}
        if new.isEmpty {return}
        let possible=new.contains {a in
            roads.contains{b in
                guard b.id != a.id,b.deckCandidate else{return false}
                if request==nil,a.crossOrders==nil,b.crossOrders==nil,CrossDesign.selection(a,b)==nil {return false}
                return abs(a.section.elevation-b.section.elevation)>5.4 || a.works?.isEmpty==false || b.works?.isEmpty==false
            }
        }
        if !possible {return}
        let network=try cache ?? Network(self,land:land)
        let index=Dictionary(uniqueKeysWithValues:roads.map{($0.id,$0)})
        let spans=specific.map{[$0]} ?? network.crossings
        var fitted=[(Int,Int,V2)](),live=network
        var sites:TransferSites?
        var stale=false
        for x in spans {
            guard subjects.contains(x.top) || subjects.contains(x.bottom),
                  !centers.contains(where:{distance_squared($0,x.center.plane)<4}),
                  let l=index[x.bottom],let h=index[x.top],l.deckCandidate,h.deckCandidate,
                  let goal=request ?? h.transferOverride(x) ?? (subjects.contains(h.id) ? CrossDesign.selection(h,l):CrossDesign.selection(l,h)),
                  goal != .crossStraight,
                  !fitted.contains(where:{$0.0==l.id && $0.1==h.id && distance_squared($0.2,x.center.plane)<80*80}),
                  let survey=CrossSurvey(l,h,near:x.center.plane) else{continue}
            try Task.checkCancellation()
            if stale {live=try Network(self,land:land);stale=false}
            let prior=preserve.filter{$0.connector?.lower==l.id && $0.connector?.upper==h.id}
            if let protecting,sites==nil {sites=TransferSites(protecting)}
            let links:[Road]
            if let radius=h.crossOrders?.first(where:{$0.matches(l.id,x.center.plane)})?.footprint {
                links=HubRamps([survey],radius:radius).design(goal,live,land:land,others:roads,starting:nextID,preserve:prior,sites:sites)
            }else{
                links=survey.design(goal,live,land:land,others:roads,starting:nextID,preserve:prior,sites:sites)
            }
            try Task.checkCancellation()
            if specific != nil,links.isEmpty {throw Violation("crossNoSpace")}
            guard !links.isEmpty else{continue}
            if roads.count+links.count>Self.maxRoads {throw Violation("capacity")}
            nextID=max(nextID,(links.map(\.id).max() ?? 0)+1)
            roads.append(contentsOf:links)
            fitted.append((l.id,h.id,x.center.plane));stale=true
        }
    }
    mutating func changeCrossing(_ separation:Separation,design:CrossDesign,land:Land,protecting:Town?=nil)throws {
        var next=self
        let low=separation.bottom,high=separation.top
        guard let a=roads.first(where:{$0.id==low}),let b=roads.first(where:{$0.id==high}),
              let survey=CrossSurvey(a,b,near:separation.center.plane) else{throw Violation("rampEnds")}
        let saved=roads.filter{r in
            guard let link=r.connector,let bend=link.bend else{return false}
            return link.lower==low && link.upper==high && abs(bend.ground-survey.bottom)<35 && abs(bend.deck-survey.top)<35
        }
        let prior=Set(saved.map(\.id))
        next.roads.removeAll{prior.contains($0.id)}
        if design != .crossStraight {
            try next.crossWork(on:[high],land:land,preserve:saved,specific:separation,request:design,protecting:protecting)
        }
        if let i=next.roads.firstIndex(where:{$0.id==high}) {
            var savedOrders=b.crossOrders ?? []
            savedOrders.removeAll{$0.matches(low,separation.center.plane)}
            if design != .crossStraight || (CrossDesign.selection(a,b) != nil) {
                savedOrders.append(TransferOrder(under:low,anchor:separation.center.plane,policy:design))
            }
            next.roads[i].crossOrders=savedOrders.isEmpty ? nil:savedOrders
        }
        next.removeTransferRules(prior)
        try next.validate()
        self=next
    }
    mutating func removeTransferRules(_ removed:Set<Int>){
        guard !removed.isEmpty else{return}
        let retained=Set(roads.map(\.id))
        let deleted=removed.subtracting(retained)
        junctionSettings?.removeAll{$0.roads.contains(where:deleted.contains)}
        if junctionSettings?.isEmpty==true {junctionSettings=nil}
    }
}
