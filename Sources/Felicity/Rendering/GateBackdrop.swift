import Foundation
import simd
import FelicityContracts

private struct GateFrame {
    var center:V3
    let normal:V2
    let run:Float
    func point(_ x:Float)->V3 {center+xyz(normal*x,0)}

    // Invert regionalVertex's extension d = 256 t + 3840 t² on each
    // crossed axis. Sample the same edited page, including at corners.
    static func source(_ point:V2)->V2 {
        var p=point
        for i in 0...1 {
            let d=abs(p[i])-WorldScale.half
            if d>0 {
                let inset=2*d/(1+sqrt(1+60*d/RegionalGrid.pageLength))
                p[i]=(p[i]<0 ? -1:1)*(WorldScale.half-inset)
            }
        }
        return p
    }
}

/// Flatten the real road profile into adjacent swatches. Inlaid lines avoid
/// depth fighting with the deck; the distant road needs no vertical kerbs.
private struct GateBand {
    let lo,hi:Float
    let left,right:Int
    let dash:V4?
    static let markLength:Float=320
    static func profile(_ s:Section,urban:Bool)->[GateBand] {
        var road=Neighborhood()
        _=road.strips(s)
        var strips=road.profile.filter{$0.ends.x != $0.ends.y && $0.ends.w<=0.2}
        if !urban && !s.custom {
            // The detailed pavement uses wider kerbs and different offsets
            // from the compact GPU profile. Match its dimensions at the join.
            for i in strips.indices {
                let band=strips[i],center=(band.ends.x+band.ends.y)*0.5
                if band.surface.x==0xc0b7a4 {
                    strips[i].ends=V4(center-0.17,center+0.17,0,0)
                }else if band.surface.x==0xd9dbd4 {
                    if band.surface.y==0 {
                        let x=(s.asphalt/2-0.33)*(center<0 ? -1:1)
                        strips[i].ends=V4(x-0.104,x+0.104,0,0)
                        strips[i].surface.x=0xecebdc
                    }else {
                        strips[i].ends=V4(center-0.085,center+0.085,0,0)
                        strips[i].surface.x=0xeae9e2
                    }
                }
            }
        }
        if s.custom {
            let active=s.layout.filter{$0.strip.kind.active}
            if let first=active.first,let last=active.last {
                for x in [first.left+0.16,last.right-0.16] {
                    strips.append(AlignmentStrip(ends:V4(x-0.075,x+0.075,0,0),surface:V4(0xd9dbd4,0,0,0)))
                }
            }
        }
        let edges=Set(strips.flatMap{[$0.ends.x,$0.ends.y]}).sorted()
        var bands=[GateBand]()
        for (lo,hi) in zip(edges,edges.dropFirst()) {
            let x=(lo+hi)*0.5
            let layers=strips.filter{
                x>=min($0.ends.x,$0.ends.y) && x<=max($0.ends.x,$0.ends.y)
            }
            guard let band=layers.last(where:{$0.surface.y==0}) else{continue}
            func finish(_ offset:Float)->Int {
                let value=band.surface.x
                guard value.bitPattern & 0xff00_0000 == PavementFinish.surface else{return Int(value)}
                if s.custom {
                    let center=(band.ends.x+band.ends.y)*0.5
                    return PavementFinish.asphalt(offset-center,width:band.ends.y-band.ends.x)
                }
                return PavementFinish.asphalt(offset,width:s.lane,median:s.divide>0,centered:s.lanes%2 != 0)
            }
            let dash=layers.last(where:{$0.surface.y>0})?.surface
            bands.append(GateBand(lo:lo,hi:hi,left:finish(lo),right:finish(hi),dash:dash))
        }
        return bands
    }
    // Share stations across the entire width so a dash never needs an
    // overlay polygon, and no T junctions can open on bends.
    static func breaks(_ bands:[GateBand],phase:Float,sign:Float)->[Float] {
        let patterns=Set(bands.compactMap(\.dash))
        var breaks=Set<Float>()
        for pattern in patterns {
            let period=pattern.y
            for edge:Float in [0,pattern.z] {
                var d=((edge-phase)*sign).truncatingRemainder(dividingBy:period)
                if d<0.05 {d+=period}
                while d<markLength {breaks.insert(d);d+=period}
            }
        }
        return breaks.sorted(by:>)
    }
}

extension Geometry {
    /// Render-only apron. Never extend the survey, traffic graph, earthwork
    /// counters or editable reserve to the far end of this ribbon.
    mutating func gateBackdrop(_ road:Road,_ path:[V3],tail:Bool) {
        let origin=tail ? path.last!:path[0],before=tail ? path[path.count-2]:path[1]
        let tangent=unit((origin-before).plane),sign:Float=tail ? 1:-1
        let axis=abs(origin.x)>abs(origin.z) ? 0:1
        var outward=V2.zero
        outward[axis]=origin.plane[axis]<0 ? -1:1
        // Lead oblique gateways gently away from the playable edge.
        let start=dot(outward,tangent)<0 ? outward:tangent
        let exit=unit(start+outward*max(0,1-dot(outward,start)))
        let w=road.section.half,bands=GateBand.profile(road.section,urban:cityMesh.active)
        let phase=tail ? Chainage(path).length:0
        var breaks=GateBand.breaks(bands,phase:phase,sign:sign)
        var frames=[GateFrame(center:origin,normal:perp(start)*sign,run:0)]
        var d:Float=0,heading=start
        while let last=frames.last,simd_reduce_max(abs(last.center.plane))<WorldScale.half+1900 {
            while let next=breaks.last,next-d<0.05 {breaks.removeLast()}
            let step=min(64,6+d*0.07,(breaks.last ?? .infinity)-d)
            d+=step
            let direction=unit(lerp(start,exit,smooth(d/max(140,w*5))))
            let p=last.center.plane+unit(direction+heading)*step
            let n=perp(direction)*sign
            var h:Float=0
            for t:Float in [-1,-0.5,0,0.5,1] {
                h=max(h,floor.height(GateFrame.source(p+n*(t*w))))
            }
            h=max(h+0.7+d*0.001,last.center.y-step*0.065)
            frames.append(GateFrame(center:xyz(p,h),normal:n,run:d))
            heading=direction
        }
        // This decoration must never make an otherwise valid city too large.
        guard verts.count+6*(frames.count-1)*(bands.count+2)<Self.limit else{return}
        for i in (1..<frames.count).reversed() where i>1 {
            let a=frames[i-1].center,b=frames[i].center
            frames[i-1].center.y=max(a.y,b.y-0.065*distance(a.plane,b.plane))
        }
        // Ease out of the surveyed grade. The reverse pass can otherwise
        // pull the very first section up to a nearby ridge in one step.
        let grade=clamp((origin.y-before.y)/max(0.01,length((origin-before).plane)),-0.065,0.065)
        for i in frames.indices.dropFirst() {
            let a=frames[i-1],b=frames[i],step=b.run-a.run
            let target=clamp((b.center.y-a.center.y)/step,-0.065,0.065)
            frames[i].center.y=a.center.y+mixF(grade,target,smooth(b.run/32))*step
        }
        for (near,far) in zip(frames,frames.dropFirst()) {
            let (a,b)=tail ? (near,far):(far,near)
            RegionalTreeMask.clearPath(a.center.plane,b.center.plane,width:w+4,mask:&treeMask)
            let mid=(near.run+far.run)*0.5
            for band in bands {
                var left=band.left,right=band.right
                if mid<GateBand.markLength,let dash=band.dash {
                    let t=(phase+mid*sign)/dash.y
                    if (t-t.rounded(.down))*dash.y<dash.z {left=Int(dash.x);right=left}
                }
                asphalt(a.point(band.lo),a.point(band.hi),b.point(band.hi),b.point(band.lo),left:left,right:right)
            }
            for side:Float in [-1,1] {
                func toe(_ frame:GateFrame)->V3 {
                    let edge=frame.point(w*side)
                    let rise=edge.y-floor.height(GateFrame.source(edge.plane))
                    let p=edge.plane+frame.normal*(side*clamp(rise*1.5,2,18))
                    return xyz(p,min(edge.y-0.6,floor.height(GateFrame.source(p))-1.5))
                }
                quad(a.point(w*side),b.point(w*side),toe(b),toe(a),0x84926b)
            }
        }
    }
}
