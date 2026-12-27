import simd
import FelicityContracts

/// Eight by eight connected basins spanning the unrestricted region. Store
/// millilitres just like the utility ledger. Never add inventory for a paint edit.
struct Aquifers:Codable,Sendable,Equatable {
    static let width=8, count=width*width
    static let capacity:Int64=600_000_000_000
    static let limit=capacity/Int64(count)
    private(set) var volume:[Int64]

    init(total:Int64) {
        let share=total/Int64(Self.count),extra=Int(total%Int64(Self.count))
        volume=(0..<Self.count).map{share+($0<extra ? 1:0)}
    }
    func valid(total:Int64)->Bool {
        volume.count==Self.count && volume.allSatisfy{(0...Self.limit).contains($0)} && volume.reduce(0,+)==total
    }
    static func key(_ point:V2)->Int {
        func axis(_ x:Float)->Int {
            let unit=clamp(x/WorldScale.half,-1,1)*0.5+0.5
            return min(width-1,Int(unit*Float(width)))
        }
        return axis(point.x)+width*axis(point.y)
    }
    /// Each interior edge exchanges one eighth of its head difference.
    /// The stencil is a convex combination. Quantisation rounds flux toward
    /// zero, and the two endpoints always see precisely opposite changes.
    mutating func equilibrate() {
        var updated=volume
        for i in volume.indices {
            func move(_ j:Int){
                let flow=(volume[i]-volume[j])/8
                updated[i]-=flow;updated[j]+=flow
            }
            if (i+1)%Self.width != 0 {move(i+1)}
            if i+Self.width<Self.count {move(i+Self.width)}
        }
        volume=updated
    }
    /// Distribute recharge by unfilled storage. The running remainder and
    /// wide multiplication avoid accumulating rounding error over many years.
    mutating func recharge(_ amount:Int64) {
        guard amount>0 else{return}
        var room=Self.capacity-volume.reduce(0,+)
        var left=min(room,amount)
        for i in volume.indices where left>0 {
            let free=Self.limit-volume[i]
            let add=Int64(Int128(left)*Int128(free)/Int128(room))
            volume[i]+=add;left-=add;room-=free
        }
    }
    mutating func take(_ requested:Int64,at point:V2)->Int64 {
        let i=Self.key(point)
        let amount=min(volume[i],max(0,requested))
        volume[i]-=amount
        return amount
    }
}
extension Environment {
    var waterValid:Bool {
        (0...600000).contains(aquifer) && (0...50_000_000).contains(sewage)
        && (0...10).contains(recharge ?? 1) && (0...100000).contains(catchment ?? 498)
        && (basins?.valid(total:Int64((aquifer*1_000_000).rounded())) ?? true)
    }
    func availableWater(at p:V2)->Float {
        guard p.x.isFinite,p.y.isFinite else{return 0}
        if let basins {return Float(basins.volume[Aquifers.key(p)])/1_000_000}
        return Float(aquifer)/Float(Aquifers.count)
    }
}
