import Foundation
import simd

/// A gate measured in the local frame of the plot. A separate pedestrian
/// walk can continue along the raised part of the dropped pavement.
struct YardGate:Sendable,Hashable {
    let x,half:Float
    let traffic:Operation
    enum Operation:Sendable,Hashable {case inbound,outbound,shared}
}

extension DriveLayout {
    var mouthX:Float {aisle+skew}
    var gates:[YardGate] {
        if !through {return [.init(x:mouthX,half:gateWidth/2,traffic:.shared)]}
        var list=[YardGate(x:exitX,half:1.88,traffic:.inbound),
                  YardGate(x:entryX,half:1.88,traffic:.outbound)]
        if kind != .patio && min(abs(mouthX-entryX),abs(mouthX-exitX))>3.8 {
            list.append(.init(x:mouthX,half:gateWidth/2,traffic:.shared))
        }
        return list
    }
    func gateOffset(leaving:Bool,reverse:Bool=false)->Float {
        if through {return leaving != reverse ? entryX:exitX}
        return mouthX
    }
}

extension Section {
    /// Only clear strips outside the outermost public motor lane, never a
    /// median, rapid transit platform, rail easement or pier reservation.
    func curbLine(_ side:Int)->Float? {
        guard kind == .avenue || kind == .street else{return nil}
        let f=Float(side)
        if !custom {return f*(asphalt/2-verge)}
        let strips=layout
        for i in 0..<strips.count {
            let part=strips[side<0 ? i:strips.count-1-i]
            switch part.strip.kind {
            case .drive,.bus:return side<0 ? part.left:part.right
            case .brtLane,.brtPlatform,.pierReserve,.railTrack:return nil
            default:continue
            }
        }
        return nil
    }
}

struct CurbGaps {
    let edges:V2
    let opened:Int
    init(_ section:Section,_ mask:Int) {
        if mask==0 {edges=V2(-section.half,section.half);opened=0;return}
        let west=section.curbLine(-1),east=section.curbLine(1)
        edges=V2(west ?? -section.half,east ?? section.half)
        opened=mask & ((west==nil ? 0:1)|(east==nil ? 0:2))
    }
    func has(_ side:Float)->Bool {opened & (side<0 ? 1:2) != 0}
    func interrupts(_ x:Float)->Bool {
        (has(-1) && x<edges.x+0.09) || (has(1) && x>edges.y-0.09)
    }
    static func mask(_ estates:EstateIndex,_ road:Int,_ center:V2,_ flank:V2,_ width:Float)->Int {
        if estates.cuts.isEmpty {return 0}
        var mask=0
        for sign:Float in [-1,1] {
            let side=center+flank*(width*sign)
            if estates.mouth(side,road:road,towards:-flank*sign) {mask|=sign<0 ? 1:2}
        }
        return mask
    }
}
extension EstateIndex {
    func mouth(_ p:V2,road:Int,towards:V2)->Bool {
        guard let zone=cuts[ParcelIndex.key(p)] else{return false}
        return zone.contains{$0.road==road && dot(perp($0.axis),towards)>0.52 && $0.near(p,road,CurbApron.gutter)}
    }
}
extension RoadRibbon {
    /// Intersect the kerb polyline with both edges of every relevant apron.
    /// Splitting the render ribbon keeps topology, dwell and address indices
    /// intact, even when several small plots share one long survey sample.
    mutating func splitCurbs(_ r:Road,_ estates:EstateIndex) {
        let s=r.section
        guard !estates.cuts.isEmpty,(s.kind == .street || s.kind == .avenue),!r.ring else{return}
        var markers=[Float]()
        var start:Float=0
        for i in 1..<path.count {
            let a=path[i-1].plane,b=path[i].plane,run=distance(a,b)
            defer{start+=run}
            if hidden.contains(i) || run<0.02 {continue}
            for sign:Float in [-1,1] {
                let p=a+normals[i-1]*(sign*s.half),q=b+normals[i]*(sign*s.half)
                guard let gates=estates.cuts[ParcelIndex.key((p+q)*0.5)] else{continue}
                for gate in gates where gate.road==r.id && dot(perp(gate.axis),-normals[i]*sign)>0.52 {
                    let u=dot(p-gate.center,gate.axis),span=dot(q-p,gate.axis)
                    if abs(span)<0.01 {continue}
                    let lip=gate.half+CurbApron.gutter
                    for edge in [-lip-CurbApron.wing,-lip,lip,lip+CurbApron.wing] {
                        let f=(edge-u)/span
                        if f<=0 || f>=1 {continue}
                        if abs(cross2(lerp(p,q,f)-gate.center,gate.axis))<8 {markers.append(start+run*f)}
                    }
                }
            }
        }
        if !markers.isEmpty {split(at:markers.sorted())}
    }
}

