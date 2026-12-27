import Foundation
import simd

extension Lot {
    // FireEdit has already reconciled the current fireground and heat.
    // Leave later repairs and patient transfers intact when undoing damage.
    func applyingImpact(from before:Lot,to after:Lot)->Lot {
        var site=self
        if damaged==before.damaged {site.damaged=after.damaged}
        if before.serviceRecord != after.serviceRecord {
            var record=desk
            if record.patients==before.desk.patients {record.patients=after.desk.patients}
            if record.casualties==before.desk.casualties {record.casualties=after.desk.casualties}
            site.serviceRecord=after.serviceRecord==nil && record==Doorstep() ? nil:record
        }
        return site
    }
}

/// Undo only the player's ignition. Other fires, lots and later receipts
/// are independent transactions, including on the same parcel.
struct FireEdit:Sendable {
    let before,after:[FireSite]
    let prior,submitted:Emergency?
    let closures:[(road:Int,before:Int?,after:Int?)]
    let frontages:[(lot:Int,before:Int?,after:Int?)]
    init(_ t:Town,_ now:Town) {
        let a=t.environment.fires?.sites ?? [],b=now.environment.fires?.sites ?? []
        let old=Dictionary(uniqueKeysWithValues:a.map{($0.id,$0)})
        let new=Dictionary(uniqueKeysWithValues:b.map{($0.id,$0)})
        before=a.filter{new[$0.id] != $0}
        after=b.filter{old[$0.id] != $0}
        prior=t.market.alert;submitted=now.market.alert
        closures=now.incidents.keys.sorted().compactMap { id in
            t.incidents[id] == now.incidents[id] ? nil:(id,t.incidents[id],now.incidents[id])
        }
        let earlier=t.frontageIncidents ?? [:],later=now.frontageIncidents ?? [:]
        frontages=Set(earlier.keys).union(later.keys).sorted().compactMap { id in
            earlier[id]==later[id] ? nil:(id,earlier[id],later[id])
        }
    }
    func apply(to t:inout Town,reverse:Bool) {
        for change in closures {
            let expected=reverse ? change.after:change.before
            if t.incidents[change.road]==expected {
                let next=reverse ? change.before:change.after
                t.incidents[change.road]=next.flatMap{$0>t.hour ? $0:nil}
            }
        }
        if !frontages.isEmpty {
            var notices=t.frontageIncidents ?? [:]
            for change in frontages where notices[change.lot] == (reverse ? change.after:change.before) {
                let next=reverse ? change.before:change.after
                notices[change.lot]=next.flatMap{$0>t.hour ? $0:nil}
            }
            t.frontageIncidents=notices.isEmpty ? nil:notices
        }
        let incoming=reverse ? before:after
        let chosen=Set((before+after).map(\.id))
        var board=t.environment.fires ?? Fireground()
        board.sites.removeAll{chosen.contains($0.id)}
        for s in incoming where board.sites.count<Fireground.limit {
            if s.lot>0 && board.sites.contains(where:{$0.lot==s.lot && $0.burning}) {continue}
            board.sites.append(s)
            board.next=max(board.next,s.id+1)
        }
        board.sites.sort{$0.id<$1.id}
        for lot in Set((before+after).map(\.lot)) where lot>0 {
            let heat=board.sites.first(where:{$0.lot==lot && $0.burning})?.heat ?? 0
            if let j=t.lots.firstIndex(where:{$0.id==lot}) {t.lots[j].indicateHeat(heat)}
        }
        if !chosen.isEmpty {t.environment.fires=board}
        let expected=reverse ? submitted:prior
        if t.market.alert?.event==expected?.event && t.market.alert?.until==expected?.until && t.market.alert?.point==expected?.point {
            let pick=reverse ? prior:submitted
            t.market.alert=pick.flatMap{$0.until>t.hour ? $0:nil}
        }
    }
}
