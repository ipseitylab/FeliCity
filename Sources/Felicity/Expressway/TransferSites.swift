import simd
import Foundation

/// Evaluated once, only for a viable grade separation. Avoid constructing
/// and discarding whole-city previews for rejected branches. Intentionally
/// conservative for facilities with tall buildings and airfield clear zones.
struct TransferSites:Sendable {
    private var cells=[Int:[Plot]]()
    private var major=[Plot]()
    static func key(_ p:V2)->Int {Int(floor(p.x/64))+4096*Int(floor(p.y/64))}
    init(_ sites:[Plot]) {
        for plot in sites {insert(plot)}
    }
    init(_ town:Town) {
        for lot in town.lots {
            let plot=lot.edition == nil ? Plot(center:lot.center,axis:V2(1,0),half:V2(repeating:10)):Plot(lot)
            insert(plot)
        }
        for item in town.harbor?.parts ?? [] {insert(item.plot)}
        for site in town.estates {
            for plot in site.flights?.clearZones ?? [] {insert(plot)}
        }
    }
    private mutating func insert(_ plot:Plot) {
        let extent=abs(plot.x)*plot.half.x+abs(plot.z)*plot.half.y+V2(repeating:10)
        let a=plot.center-extent,b=plot.center+extent
        if max(extent.x,extent.y)>560 {major.append(plot);return}
        for y in Int(floor(a.y/64))...Int(floor(b.y/64)) {
            for x in Int(floor(a.x/64))...Int(floor(b.x/64)) {
                cells[x+4096*y,default:[]].append(plot)
            }
        }
    }
    func clears(_ road:Road)->Bool {
        if cells.isEmpty && major.isEmpty {return true}
        let width=road.section.half+0.96
        for j in 1..<road.path.count {
            let a=road.path[j-1].plane,b=road.path[j].plane
            if let local=cells[Self.key((a+b)*0.5)],local.contains(where:{$0.touches(a,b,margin:width)}) {return false}
            if major.contains(where:{$0.touches(a,b,margin:width)}) {return false}
        }
        return true
    }
}
