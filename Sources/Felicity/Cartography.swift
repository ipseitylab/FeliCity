import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import simd
import FelicityContracts

enum MapStyle:String,CaseIterable,Sendable {case mapTopography,mapTransit}

/// One square survey for both exporters. Transit diagrams use the actual
/// served stop sequence, so express and closed stops aren't drawn as calls.
struct MapSurveyExport:Sendable {
    let land:Land
    let lines:[Line]
    let lots:[Lot]
    let roads:[Road]
    let style:MapStyle
    let origin:V2
    let size:Float
    static let side=4096

    init(_ city:City,style:MapStyle,wholeMap:Bool) {
        self.style=style
        land=city.land
        lines=city.town.lines.filter{$0.enabled && $0.intact && $0.servedStops.count>=2}
        roads=city.plan.roads
        lots=style == .mapTransit ? []:city.town.lots
        if wholeMap {
            origin=V2(repeating:-WorldScale.half);size=WorldScale.side;return
        }
        var low=V2(repeating:WorldScale.half),high = -low
        func include(_ p:V2) {low=simd_min(low,p);high=simd_max(high,p)}
        for line in lines {for p in line.servedStops {include(p)}}
        if style == .mapTopography || lines.isEmpty {
            for road in roads {for p in road.path {include(p.plane)}}
            for lot in lots {for p in Plot(lot).corners {include(p)}}
            for site in city.decor.sites {include(site.point)}
        }
        if low.x>high.x {low=V2(repeating:-Land.half);high = -low}
        let span=clamp(simd_reduce_max(high-low)*1.09+48,240,WorldScale.side)
        origin=simd_clamp((low+high-span)*0.5,V2(repeating:-WorldScale.half),V2(repeating:WorldScale.half-span))
        size=span
    }
    var scale:Float {Float(Self.side)/size}
    func projected(_ p:V2)->V2 {(p-origin)*scale}
    private func landscape(_ sink:(Int,Int,Int,Int)->Void) {
        let palette=[0xebe9d9,0xe2e8cc,0xd8e4c1,0xcedeb6,0xc3d7b1,0xb8cda8,0xb0c5a8,0xa6bca4,0x98b49f,0x91a89b,0x849f96,0x79958c]
        let step=size/1024
        for j in 0..<1024 {
            var start=0,previous=0
            for i in 0...1024 {
                var tone=0
                if i<1024 {
                    let p=origin+(V2(Float(i),Float(j))+0.5)*step
                    let wet=land.depth(p)>0.08
                    if style == .mapTransit {tone=wet ? 0xd5eaf3:0xfaf8f2}
                    else if wet {tone=0x89bbce}
                    else{tone=palette[clamp(Int(land.h(p)/12),0,palette.count-1)]}
                }
                if i==0 {previous=tone}
                if tone != previous {
                    sink(start*4,j*4,(i-start)*4,previous)
                    start=i;previous=tone
                }
            }
        }
    }
    private enum Mark {
        case band(Int,Int,Int,Int)
        case outline([V2],Float,Int)
        case block([V2],Int)
        case station(V2,Float,Int)
    }
    private func draw(_ sink:(Mark)->Void) {
        landscape{sink(.band($0,$1,$2,$3))}
        if style == .mapTopography {
            let colors=[0xa3ba96,0xb8a1c2,0xddbd82,0x91b3c5]
            for l in lots {sink(.block(Plot(l).corners.map(projected),colors[l.kind.category]))}
        }
        for pass in 0..<(style == .mapTopography ? 2:1) {
            for road in roads {
                if style == .mapTransit && road.section.half<9 {continue}
                let fill=style == .mapTransit ? 0xe0dfda:pass==0 ? 0x767d7d:road.section.kind == .freeway ? 0xe8b371:0xfdfdfa
                let width=style == .mapTransit ? Float(2):max(1.75,road.section.half*2*scale)+(pass==0 ? 2:0)
                sink(.outline(road.path.map{projected($0.plane)},width,fill))
            }
        }
        guard style == .mapTransit else{return}
        var visits=[V2:Int]()
        for line in lines {
            let p=line.servedStops.map(projected)
            for q in Set(p){visits[q,default:0]+=1}
            sink(.outline(p,24,0xffffff))
            sink(.outline(p,15,line.paint))
        }
        for line in lines {
            for p in line.servedStops.map(projected) {
                guard let n=visits.removeValue(forKey:p) else{continue}
                sink(.station(p,n>1 ? 20:12,n>1 ? 0x172f39:line.paint))
            }
        }
    }
    func svg()->String {
        var result=##"<svg xmlns="http://www.w3.org/2000/svg" width="4096" height="4096" viewBox="0 0 4096 4096" stroke-linejoin="round" stroke-linecap="round">"##
        var swatches=[Int:String]()
        func ink(_ c:Int)->String {
            if let s=swatches[c]{return s}
            let s=String(format:"#%06x",c & 0xffffff)
            swatches[c]=s;return s
        }
        func points(_ path:[V2])->String {
            path.map{"\($0.x),\($0.y)"}.joined(separator:" ")
        }
        draw {mark in
            switch mark {
            case let .band(x,y,w,c):
                result+="<rect x=\"\(x)\" y=\"\(y)\" width=\"\(w)\" height=\"4\" fill=\"\(ink(c))\" shape-rendering=\"crispEdges\"/>"
            case let .outline(p,w,c):
                result+="<polyline points=\"\(points(p))\" stroke=\"\(ink(c))\" stroke-width=\"\(w)\" fill=\"none\"/>"
            case let .block(p,c):
                result+="<polygon points=\"\(points(p))\" fill=\"\(ink(c))\"/>"
            case let .station(p,r,c):
                result+="<circle cx=\"\(p.x)\" cy=\"\(p.y)\" r=\"\(r)\" fill=\"white\" stroke=\"\(ink(c))\" stroke-width=\"5\"/>"
            }
        }
        result+="</svg>"
        return result
    }
    func png(side:Int=4096)throws->Data {
        guard (256...Self.side).contains(side),let space=CGColorSpace(name:CGColorSpace.sRGB),
              let context=CGContext(data:nil,width:side,height:side,bitsPerComponent:8,bytesPerRow:side*4,
                                    space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else{throw Violation("capacity")}
        let ratio=CGFloat(side)/CGFloat(Self.side)
        context.translateBy(x:0,y:CGFloat(side));context.scaleBy(x:ratio,y:-ratio)
        context.setLineJoin(.round);context.setLineCap(.round)
        context.setShouldAntialias(false)
        var bands=true,swatches=[Int:CGColor]()
        func color(_ c:Int)->CGColor {
            if let value=swatches[c] {return value}
            let value=CGColor(red:CGFloat((c>>16)&255)/255,green:CGFloat((c>>8)&255)/255,blue:CGFloat(c&255)/255,alpha:1)
            swatches[c]=value;return value
        }
        func path(_ points:[V2]) {
            if bands {bands=false;context.setShouldAntialias(true)}
            context.addLines(between:points.map{CGPoint(x:CGFloat($0.x),y:CGFloat($0.y))})
        }
        draw {mark in
            switch mark {
            case let .band(x,y,w,c):
                context.setFillColor(color(c));context.fill(CGRect(x:x,y:y,width:w,height:4))
            case let .outline(p,w,c):
                path(p);context.setStrokeColor(color(c));context.setLineWidth(CGFloat(w));context.strokePath()
            case let .block(p,c):
                path(p);context.setFillColor(color(c));context.fillPath()
            case let .station(p,r,c):
                let rect=CGRect(x:CGFloat(p.x-r),y:CGFloat(p.y-r),width:CGFloat(2*r),height:CGFloat(2*r))
                context.setFillColor(color(0xffffff));context.fillEllipse(in:rect)
                context.setLineWidth(5);context.setStrokeColor(color(c));context.strokeEllipse(in:rect)
            }
        }
        let data=NSMutableData()
        guard let image=context.makeImage(),let dest=CGImageDestinationCreateWithData(data,UTType.png.identifier as CFString,1,nil) else{throw Violation("saveError")}
        CGImageDestinationAddImage(dest,image,nil)
        guard CGImageDestinationFinalize(dest) else{throw Violation("saveError")}
        return data as Data
    }
}
extension City {
    func cartography()->String {MapSurveyExport(self,style:.mapTopography,wholeMap:false).svg()}
}
