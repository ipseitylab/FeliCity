import SwiftUI
import simd
import FelicityContracts

/// Hillshade uses edited elevations. One 1024² snapshot is shared by the map and
/// its export preview. The GPU terrain buffers stay on the render queue.
enum ReliefMap {
    enum Style:Int,CaseIterable,Sendable {
        case relief,shade,mono
    }
    static func make(_ land:Land,side:Int=1024,style:Style = .relief)->CGImage? {
        guard side>=64,side<=4096 else{return nil}
        let step=WorldScale.half*2/Float(side)
        var pixels=Array(repeating:UInt32(0),count:side*side)
        let grid=land.region.sheet.heights, width=RegionalGrid.width
        grid.withValues{contents in
            nonisolated(unsafe) let samples=contents
            pixels.withUnsafeMutableBufferPointer{b in
                nonisolated(unsafe) let dest=b.baseAddress!
                DispatchQueue.concurrentPerform(iterations:32){job in
                    for j in (job*side/32)..<((job+1)*side/32){
                        let y=(Float(j)+0.5)*step
                        let z=clamp(Int(y/8),1,width-2)
                        for i in 0..<side {
                            let x=(Float(i)+0.5)*step
                            let index=z*width+clamp(Int(x/8),1,width-2)
                            let p=V2(x,y)-WorldScale.half
                            let base=samples[index]
                            let h=RegionalGrid.inCore(p) || land.region.detail[RegionalGrid.page(p)] != nil ? land.h(p):base
                            let gradient=samples[index+width]-samples[index-width]+samples[index+1]-samples[index-1]
                            var c=V3.zero
                            if h<0 {
                                c=lerp(V3(75,150,165),V3(22,61,87),min(1,-h/28))
                            }else{
                                let t=clamp(h/165,0,1)
                                let sky=lerp(V3(88,130,99),V3(224,206,165),sqrt(t))
                                let light=clamp(0.95-gradient/27,0.52,1.38)
                                let iso=abs(h/25-round(h/25))<0.042 && h>16
                                c=sky*(light*(iso ? 0.72:1))
                                if h<1.6 {c=lerp(V3(197,191,146),c,h/1.6)}
                            }
                            if style == .mono {
                                let y=dot(c,V3(0.27,0.59,0.14))
                                c=V3(repeating:y)*V3(0.93,1,1.015)
                            }
                            if style == .shade {c=V3(repeating:0.45*dot(c,V3(0.27,0.59,0.14)))+V3(4,17,24)}
                            c=simd_clamp(c,V3.zero,V3(repeating:255))
                            dest[j*side+i]=UInt32(c.x) | (UInt32(c.y)<<8) | (UInt32(c.z)<<16) | 0xff000000
                        }
                    }
                }
            }
        }
        let bytes=pixels.withUnsafeBytes{Data($0)}
        guard let data=CGDataProvider(data:bytes as CFData) else{return nil}
        return CGImage(width:side,height:side,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:side*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),provider:data,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
    }
}
extension Studio {
    func toggleMap(){
        if busy{return}
        if !showAtlas {
            cancel()
            atlasPoint=city.rig.camera.focus.plane
            stopMoving()
        }
        showAtlas.toggle()
    }
    func jumpTo(_ p:V2,range:Float=760) {
        stopMoving()
        cancel()
        let focus=xyz(p,max(0,built.geometry.floor.height(p)))
        viewRig.camera=Camera(focus:focus,yaw:0.07,pitch:0.96,range:range,mode:.orbit,fov:fov)
        cameraMode = .orbit;showAtlas=false;version+=1
    }
}
struct Atlas:View {
    @ObservedObject var s:Studio
    @State private var relief:CGImage?
    @State private var roadInk=Path()
    @State private var focus:CGPoint?
    func t(_ key:String)->String{s.text(key)}
    var key:Int{Territory.index(s.atlasPoint)}
    func point(_ p:V2,_ side:CGFloat)->CGPoint {
        let q=(p+WorldScale.half)/(2*WorldScale.half)
        return CGPoint(x:CGFloat(q.x)*side,y:CGFloat(q.y)*side)
    }
    func map(_ side:CGFloat)->some View {
        let step=side/32
        func rect(_ i:Int)->CGRect{CGRect(x:CGFloat(i%32)*step,y:CGFloat(i/32)*step,width:step,height:step)}
        return Canvas {context,size in
            if let relief {context.draw(Image(decorative:relief,scale:1),in:CGRect(origin:.zero,size:size))}
            var lines=Path()
            for i in 1..<32 {
                let a=CGFloat(i)*step
                lines.move(to:CGPoint(x:a,y:0));lines.addLine(to:CGPoint(x:a,y:side))
                lines.move(to:CGPoint(x:0,y:a));lines.addLine(to:CGPoint(x:side,y:a))
            }
            context.stroke(lines,with:.color(.white.opacity(0.16)),lineWidth:0.8)
            context.stroke(roadInk.applying(CGAffineTransform(scaleX:side,y:side)),with:.color(.white.opacity(0.85)),lineWidth:0.8)
            let selected=rect(key)
            context.fill(Path(selected),with:.color(.orange.opacity(0.28)))
            context.stroke(Path(selected),with:.color(.yellow),lineWidth:2)
            if let focus {
                let i=clamp(Int(focus.x/step),0,31)+32*clamp(Int(focus.y/step),0,31)
                context.stroke(Path(rect(i)),with:.color(.white.opacity(0.84)),lineWidth:1)
            }
            let here=point(s.city.rig.camera.focus.plane,side)
            let circle=Path(ellipseIn:CGRect(x:here.x-4,y:here.y-4,width:8,height:8))
            context.fill(circle,with:.color(accent));context.stroke(circle,with:.color(ink),lineWidth:1.25)
        }.frame(width:side,height:side).contentShape(Rectangle()).clipShape(RoundedRectangle(cornerRadius:10))
        .onContinuousHover{phase in if case .active(let p)=phase {focus=p}else{focus=nil}}
        .gesture(DragGesture(minimumDistance:0).onChanged{value in
            let uv=V2(Float(value.location.x/side),Float(value.location.y/side))
            s.atlasPoint=simd_clamp(uv,V2(repeating:0.0001),V2(repeating:0.9999))*2*WorldScale.half-WorldScale.half
            s.message=""
        })
    }
    var body:some View {
        let h=HUD(s:s)
        let sheet=s.city.land.region.sheet
        let target=s.atlasPoint
        let p=target
        let elev=s.city.land.h(target)
        let id=String(format:"%02d · %02d",key%32+1,key/32+1)
        return GeometryReader{g in
            let side=min(g.size.width-365,g.size.height-92,875)
            ZStack{
                Color.black.opacity(0.48).onTapGesture{s.toggleMap()}
                HStack(alignment:.top,spacing:22){
                    map(side)
                    VStack(alignment:.leading,spacing:15){
                        HStack{
                            h.title("landRegistry","square.grid.3x3")
                            h.icon("closeMap","xmark"){s.toggleMap()}
                        }
                        h.row("activeMap",sheet.manifest.name(s.activeLocale.identifier),accent)
                        h.row("mapSpan","32.768 × 32.768 km")
                        h.row("tileArea","1.0486 km²")
                        Divider()
                        Text(id).font(.system(size:25,weight:.semibold,design:.rounded)).monospacedDigit()
                        h.row("coordinates","\(Int(p.x))  /  \(Int(p.y)) m")
                        h.row("altitude",h.value(elev)+" m")
                        h.row("tapDepth",h.value(s.city.land.depth(target),2)+" m")
                        h.chip("visitMap",true){s.jumpTo(target)}
                        if !s.message.isEmpty {Text(t(s.message)).foregroundStyle(.orange)}
                        Spacer(minLength:4)
                        Text(t("allOpen")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                    }.frame(width:230,height:side)
                }.padding(20).hud(20)
            }
        }.task {
            let input=s.city.land
            var path=Path()
            for r in s.city.plan.roads {
                if let v=r.path.first {path.move(to:point(v.plane,1))}
                for v in r.path.dropFirst(){path.addLine(to:point(v.plane,1))}
            }
            roadInk=path
            relief=await Task.detached(priority:.userInitiated){ReliefMap.make(input)}.value
        }
    }
}
extension Edit {
    func earthworksCost(_ core:[Float],sheet:SurveySheet = .legacy)->Int64 {
        var bill=grades.reduce(0.0){$0+Double(abs($1.after-$1.before))*160}
        for page in exterior {
            let prior=page.before ?? RegionalGrid.makeBlock(page.key,core:core,sheet:sheet)
            guard let after=page.after else{continue}
            for i in after.indices {
                // Shared edge samples are counted by the positive adjacent block.
                if i%129==128 || i/129==128 {continue}
                bill+=Double(abs(after[i]-prior[i]))*40
            }
        }
        return Int64(bill.rounded())
    }
}
