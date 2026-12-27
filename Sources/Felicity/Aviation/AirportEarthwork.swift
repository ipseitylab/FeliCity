import Foundation
import simd
import FelicityContracts

/// A fitted plane, clipped to the field boundary. The falloff belongs to the
/// airport reservation. An adjoining city street stays at its original grade.
struct AirportEarthwork:Sendable,Equatable {
    let layout:AirportPlan
    let height:Float
    let slope:V2
    let excavation,embankment:Double
    let construction,grading:Int64
    var total:Int64 {construction+grading}
    var edge:Float {layout.size == .cityField ? 143:layout.size == .twinField ? 218:276}
    var geometry:Plot {layout.box}
    var envelope:[Int] {
        let area=layout.area
        let pad=geometry
        var pages=[Int]()
        RegionalGrid.pages(from:area.low,to:area.high,margin:1){key in
            let tile=Plot(center:RegionalGrid.corner(key)+128,axis:[1,0],half:[128,128])
            if pad.overlaps(tile) {pages.append(key)}
        }
        return pages
    }
    func validate(_ city:City)throws{
        let fence=geometry,area=layout.area
        guard area.within(city.land.territory),area.ring.allSatisfy({city.land.territory.owns($0,margin:15)}) else{throw Violation("tileBoundary")}
        guard !city.town.estates.contains(where:{area.intersects($0.area)}) else{throw Violation("otherCampus")}
        guard !city.town.regions.contains(where:{area.intersects($0.outline)}),
              !city.town.lots.contains(where:{fence.overlaps(Plot($0)) || $0.wing?.approach?.intersects(fence)==true}),
              !city.decor.sites.contains(where:{fence.contains($0.point,extra:$0.size)}),
              !city.land.devices.contains(where:{fence.touches($0.start,$0.end,margin:$0.radius)}),
              city.town.harbor?.parts.contains(where:{fence.overlaps($0.plot)}) != true else{throw Violation("plotOccupied")}
        for road in city.plan.roads {
            let distance=road.section.half+10
            for (a,b) in zip(road.path,road.path.dropFirst()) where fence.touches(a.plane,b.plane,margin:distance){
                throw Violation("airportKeepClear")
            }
        }
        if let network=city.town.metro {
            guard !network.stations.values.contains(where:{fence.overlaps($0.plot)}) else{throw Violation("airportKeepClear")}
            for track in network.tracks.values {
                for (a,b) in zip(track.path,track.path.dropFirst()) where fence.touches(a.plane,b.plane,margin:15) {
                    throw Violation("airportKeepClear")
                }
            }
        }
        guard city.town.lots.count+layout.modules.count<=Town.lotLimit,
              Set(city.land.region.detail.keys).union(envelope).count<=RegionalSurface.maximumBlocks else{throw Violation("capacity")}
    }
    /// Sample the native survey without allocating fine elevation blocks.
    /// Earthwork is a fixed-price estimate shown before commissioning.
    static func survey(_ plan:AirportPlan,_ city:City)throws->Self {
        guard plan.area.within(city.land.territory) else{throw Violation("tileBoundary")}
        let box=plan.box
        let nx=Int(ceil(box.half.x/48)),nz=Int(ceil(box.half.y/48))
        var samples=[V3]()
        var mean:Double=0,xx:Double=0,zz:Double=0,xh:Double=0,zh:Double=0
        for j in -nz...nz {
            try Task.checkCancellation()
            let z=Float(j)/Float(nz)*box.half.y
            for i in -nx...nx {
                let x=Float(i)/Float(nx)*box.half.x
                let p=box.center+box.x*x+box.z*z
                let h=city.land.h(p)
                guard h>0.25,city.land.depth(p)<0.13 else{throw Violation("airportWater")}
                mean+=Double(h);xx+=Double(x*x);zz+=Double(z*z)
                xh+=Double(x*h);zh+=Double(z*h)
                samples.append([x,h,z])
            }
        }
        let elevation=Float(mean/Double(samples.count))
        var grade=V2(clamp(Float(xh/xx),-0.008,0.008),clamp(Float(zh/zz),-0.004,0.004))
        let drop=dot(abs(grade),box.half)
        if drop>0.1 {grade*=clamp((elevation-1)/drop,0,1)}
        guard elevation>1,elevation+dot(abs(grade),box.half)<219 else{throw Violation("stripGrade")}
        let sampleArea=plan.area.area/Double(samples.count)
        var cut=0.0,fill=0.0
        for point in samples {
            let offset=point.y-elevation-dot(grade,point.plane)
            guard abs(offset)<99 else{throw Violation("airportRelief")}
            cut+=Double(max(offset,0))*sampleArea;fill+=Double(max(-offset,0))*sampleArea
        }
        let works=Int64((max(cut,fill)*2.6+abs(cut-fill)*4.1).rounded(.up))
        let result=Self(layout:plan,height:elevation,slope:grade,excavation:cut,embankment:fill,
                        construction:plan.estimate,grading:works)
        try result.validate(city)
        return result
    }

    private struct Block:Sendable {
        var values=[Float]()
        var error:String?
    }
    private func prepare(_ key:Int,source:Land)->Block{
        var map=source.region.detail[key] ?? RegionalGrid.makeBlock(key,core:source.bed,sheet:source.region.sheet)
        let wet=source.outerWater.blocks[key]
        let start=RegionalGrid.corner(key)
        let frame=geometry,fade=edge
        for i in map.indices {
            let p=start+V2(Float(i%129),Float(i/129))*2
            let border=frame.distanceToBoundary(p)
            if border>=0 {continue}
            let h=map[i]
            if h<0.18 || (wet?[RegionalWater.cell(p,key:key)].x ?? 0)>0.13 {return Block(error:"airportWater")}
            let target=height+dot(slope,V2(dot(p-frame.center,frame.x),dot(p-frame.center,frame.z)))
            if abs(h-target)>=109 {return Block(error:"airportRelief")}
            map[i]=mixF(h,target,smooth(-border/fade))
        }
        return Block(values:map)
    }
    func graded(_ land:Land)throws->Land {
        let pages=envelope,frame=geometry,fade=edge
        var blocks=Array(repeating:Block(),count:pages.count)
        blocks.withUnsafeMutableBufferPointer{buffer in
            guard let first=buffer.baseAddress else{return}
            nonisolated(unsafe) let base=first
            DispatchQueue.concurrentPerform(iterations:pages.count){j in
                base[j]=prepare(pages[j],source:land)
            }
        }
        try Task.checkCancellation()
        var result=land
        for j in blocks.indices {
            if let key=blocks[j].error {throw Violation(key)}
            result.region.detail[pages[j]]=blocks[j].values
        }
        let area=layout.area
        var issue:String?
        Land.box(area.low,area.high,3){i,p in
            let border=frame.distanceToBoundary(p)
            if border>=0 || issue != nil {return}
            let h=land.bed[i]
            if h<0.18 || land.water[i].x>0.13 {issue="airportWater";return}
            let target=height+dot(slope,V2(dot(p-frame.center,frame.x),dot(p-frame.center,frame.z)))
            if abs(h-target)>=109 {issue="airportRelief";return}
            result.bed[i]=mixF(h,target,smooth(-border/fade))
        }
        if let issue {throw Violation(issue)}
        result.radioRevision &+= 1
        return result
    }
}

