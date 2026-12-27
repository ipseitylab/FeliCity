import Foundation
import simd

extension ServiceDispatch {
    struct Gully {
        let hub:Int
        let point:V2
        let request:Int64
    }
    /// The grate connects to the same municipal sewer as the lot. A natural
    /// lake or tidal flat is never a source. Rotate catch basins in four
    /// groups so the work is independent of frame rate or camera location.
    mutating func requestRunoff(_ town:Town,_ land:Land,_ intakes:[Int:Int64])->[Gully] {
        let capacity=drain.values.reduce(Int64.zero){$0+$1.local+$1.external}
        let demand=drain.values.reduce(Int64.zero){$0+$1.ordinary}
        var room=max(0,capacity-demand)
        guard room>0 else{return []}
        var result=[Gully](),drawn=intakes
        for i in lookup.indices where lookup[i]>=0 && room>0 {
            let l=town.lots[i]
            if (l.id+town.hour)&3 != 0 {continue}
            let p=l.center
            if !RegionalGrid.inCore(p),land.outerWater.blocks[RegionalGrid.page(p)]==nil {continue}
            guard land.depth(p)>0.094,land.h(p)>0.18 else{continue}
            let k=lookup[i],power=electric.ratio(k,priority:l.criticalPower)
            if power<0.12 {continue}
            let cell=Self.source(p,land:land)
            guard land.h(cell.point)>0.14,land.depth(cell.point)>0.083 else{continue}
            let area:Int64=RegionalGrid.inCore(cell.point) ? 16:64
            let volume=cell.available-drawn[cell.id,default:0]-area*36_000
            // 2.4 m3/h per catch basin at full lift over the four-hour cycle.
            let q=min(room,volume,Int64(9_600_000*power),Self.nodeLimit-drain.values[k].ordinary)
            if q<=0 {continue}
            room-=q;drawn[cell.id,default:0]+=q
            result.append(Gully(hub:k,point:cell.point,request:q))
            drain.values[k].ordinary+=q
        }
        return result
    }
    mutating func recoverRunoff(_ gullies:[Gully]) {
        guard !gullies.isEmpty else{return}
        var credit=[Int:Int64](),total:Int64=0
        for g in gullies {
            // Sanitary demand takes precedence over stormwater. Only water
            // actually taken by the sewer is debited from the surface.
            if credit[g.hub]==nil {
                let m=drain.values[g.hub]
                credit[g.hub]=m.served-m.ordinary
            }
            credit[g.hub,default:0]+=g.request
        }
        for g in gullies {
            let used=min(g.request,max(0,credit[g.hub,default:0]))
            if used==0 {continue}
            surface.append(DrawWater(point:g.point,amount:-used,contaminant:0))
            credit[g.hub,default:0]-=used
            total+=used
        }
        bill.runoff=total
    }
    /// Calculate the receiving head in the very same control volume that
    /// receives the release. Two plants cannot claim the same freeboard.
    mutating func routeEffluent(_ land:Land,untreated:Int64) {
        var remaining=bill.discharged
        var committed=[Int:Int64]()
        for outfall in spills where remaining>0 {
            var volume=min(remaining,outfall.limit)
            if outfall.automatic {
                let cell=Self.source(outfall.point,land:land)
                let bed=land.h(cell.point)
                let depth=land.depth(cell.point)
                if depth<0.09 || !land.receivingWater(at:cell.point) {continue}
                let area:Float=RegionalGrid.inCore(cell.point) ? 16:64
                let velocity=land.fluid(cell.point)
                let speed=length(V2(velocity.y,velocity.z))/max(0.01,depth)
                let level=bed+depth
                let reference=outfall.datum ?? 0
                let headroom=clamp(reference+0.187-level,0,0.23)
                let acceptance=Int64((area*headroom*(1+min(speed,2)*0.51))*1_000_000)
                volume=min(volume,max(0,acceptance-committed[cell.id,default:0]))
                committed[cell.id,default:0]+=volume
            }
            if volume>0 {
                surface.append(DrawWater(point:outfall.point,amount:volume,contaminant:outfall.concentration))
                remaining-=volume
            }
        }
        bill.flushed=bill.discharged-remaining
        // A tertiary return loop handles disinfected effluent above the
        // permitted release. Never classify untreated overflow as potable.
        let recovered=max(0,remaining-untreated)
        bill.reclaimed=recovered
        bill.recycled+=recovered
        bill.discharged-=recovered
        bill.paid+=recovered*49/1_000_000+(bill.runoff ?? 0)*19/1_000_000
    }
}
