import SwiftUI
import simd

@MainActor
enum HarborInk {
    static func draw(_ ctx:inout GraphicsContext,s:Studio,project:(V3)->CGPoint?) {
        let control=s.marine,h=s.city.town.waterfront
        let cyan=StudioPalette.aqua,amber=StudioPalette.amber,red=StudioPalette.coral
        let pointer=s.draft.marine,tone=pointer?.issue==nil ? cyan:red
        func surface(_ p:V2)->V3 {xyz(p,s.city.land.surface(p)+0.49)}
        func chip(_ title:String,at p:V3,tint:Color) {
            guard let xy=project(p) else{return}
            let text=ctx.resolve(Text(title).font(.system(size:11.5,weight:.bold,design:.rounded)).foregroundColor(tint))
            let size=text.measure(in:CGSize(width:248,height:80))
            let card=CGRect(x:xy.x-size.width/2-8,y:xy.y-size.height-10,width:size.width+16,height:size.height+8)
            let shape=Path(roundedRect:card,cornerRadius:8)
            ctx.fill(shape,with:.color(swatch(0x091821).opacity(0.9)))
            ctx.stroke(shape,with:.color(tint.opacity(0.48)),lineWidth:0.9)
            ctx.draw(text,at:CGPoint(x:card.midX,y:card.midY))
        }
        func stroke(_ points:[V3],_ tint:Color,_ w:CGFloat,_ dashed:Bool=false){
            var path=Path(),start=true
            for p in points {
                guard let q=project(p) else{start=true;continue}
                if start {path.move(to:q);start=false}else{path.addLine(to:q)}
            }
            ctx.stroke(path,with:.color(.black.opacity(0.39)),style:StrokeStyle(lineWidth:w+2,lineCap:.round,lineJoin:.round))
            ctx.stroke(path,with:.color(tint),style:StrokeStyle(lineWidth:w,lineCap:.round,lineJoin:.round,dash:dashed ? [7,4]:[]))
        }
        func mark(_ p:V2,_ r:CGFloat,_ hue:Color){
            guard let q=project(surface(p)) else{return}
            let circle=Path(ellipseIn:CGRect(x:q.x-r,y:q.y-r,width:2*r,height:2*r))
            ctx.fill(circle,with:.color(swatch(0x0b202b)))
            ctx.stroke(circle,with:.color(hue),lineWidth:2)
        }
        func frame(_ shape:Plot,height:Float,hue:Color,selected:Bool){
            let ring=shape.corners
            stroke((ring+[ring[0]]).map{xyz($0,height)},hue,selected ? 2.4:1.12,selected)
        }
        func bridge(_ span:OpeningBridge,_ hue:Color) {
            let y=span.center.y+0.29
            let b=Plot(center:span.center.plane,axis:span.axis,half:V2(span.radius,span.halfWidth))
            frame(b,height:y,hue:hue,selected:true)
            chip(s.text(span.design.rawValue)+"  ·  "+s.text(span.state.rawValue),at:span.center+V3(0,5,0),tint:hue)
        }
        if control.page == .portSpans || control.erasing {
            for b in h.bridges {bridge(b,b.clear ? cyan:amber)}
            if let b=pointer?.span {bridge(b,tone)}
        }
        for w in h.parts {
            let picked=w.id==control.berth
            if control.erasing || picked || (control.page == .portRoutes && w.kind.hull != nil) {
                frame(w.plot,height:w.origin.y+0.23,hue:control.erasing ? red:picked ? cyan:amber,selected:picked)
            }
            if w.kind.hull != nil && control.page == .portRoutes {for slot in 0..<w.slots {mark(w.start(slot),4.6,picked && slot==s.selectedDock ? cyan:amber)}}
        }
        for ship in h.services where control.page == .portRoutes || control.page == .portSpans || control.placing {
            let selected=ship.berth==control.berth && ship.bay==s.selectedDock
            stroke(ship.course.points.map(surface),ship.hold==nil ? cyan.opacity(selected ? 0.95:0.54):amber,
                   selected ? 2.3:1,true)
            if selected && !control.drawing && control.proposal==nil,let dock=s.pier {
                for p in ship.course.waypoints {mark(p,4.6,cyan)}
                let text=s.text(ship.statusKey)
                chip(text+"  ·  \(ship.payload) / \(ship.hull.load)",at:xyz(ship.pose(dock).point,ship.level+ship.hull.mast+3),tint:ship.hold==nil ? cyan:amber)
            }
        }
        if let part=pointer?.platform {
            frame(part.plot,height:part.origin.y+0.31,hue:tone,selected:true)
            if part.slots>1 {
                for i in 0..<part.slots {mark(part.apron(i),5.2,tone)}
            }else if let hull=part.kind.hull {
                let footprint=Plot(center:part.start,axis:part.axis,half:V2(hull.length,hull.beam)*0.5)
                frame(footprint,height:part.origin.y,hue:tone,selected:false)
                mark(part.start,5.2,tone)
            }
        }
        if let lane=control.proposal?.course {
            stroke(lane.points.map(surface),cyan,3.1)
            for p in lane.waypoints {mark(p,5.7,cyan)}
            if let end=lane.waypoints.last {
                chip(String(format:"%.0f m",lane.length),at:surface(end)+V3(0,4,0),tint:cyan)
            }
        }
        if control.drawing,let w=s.pier {
            let track=pointer?.course?.points ?? ([w.start(s.selectedDock)]+control.points+(s.draft.cursor.map{[$0]} ?? []))
            stroke(track.map(surface),tone,3.1)
            for p in control.points {mark(p,5.7,cyan)}
            if let p=s.draft.cursor {
                let depth=ShippingLane.water(p,s.city.land)
                mark(p,6.9,tone)
                chip(s.text("sounding")+"  "+String(format:"%.2f m",depth),at:surface(p)+V3(0,4,0),tint:tone)
            }
        }
        if let port=s.portDistrict,control.page == .portYard || control.page == .portAccounts {
            frame(Plot(port),height:port.roof(on:s.city.land)+0.61,hue:cyan,selected:false)
            chip(s.text("port")+"  #\(port.id)",at:xyz(port.center,port.roof(on:s.city.land)+4),tint:cyan)
        }
        if control.page == .portAccounts {
            for g in h.grounds {
                chip(s.text("fishStock")+"  \(Int(g.biomass))",at:surface(g.center),tint:g.biomass<52 ? red:cyan)
            }
        }
    }
}
