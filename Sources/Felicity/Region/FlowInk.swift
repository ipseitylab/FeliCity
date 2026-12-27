import SwiftUI
import simd

extension Overlay {
    /// Work in display points so the arrows remain legible at any zoom or
    /// render scale. The shadows separate them from sun glints and snow.
    func waterAnnotations(_ flow:FlowGuide,_ ctx:inout GraphicsContext,size:CGSize,
                          project:(V3)->CGPoint?) {
        let fresh=Color(red:0.38,green:0.96,blue:0.92)
        let outlet=Color(red:1,green:0.73,blue:0.35)
        let error=StudioPalette.coral
        let canvas=CGRect(origin:.zero,size:size)
        let left:CGFloat=s.panel && !s.showBuilding ? min(385,size.width*0.36):14
        let x=max(left+130,min(size.width-190,size.width*0.51))
        let reserved:CGFloat=s.showBuilding && s.panel ? (size.height<812 ? 357:394):126
        let safeBottom=max(158,size.height-reserved)
        var occupied=[CGRect]()
        func chip(_ label:String,at q:CGPoint,_ hue:Color,weight:Font.Weight = .medium,small:Bool=false) {
            let text=ctx.resolve(Text(label).font(.system(size:small ? 11.5:12.5,weight:weight))
                .foregroundColor(hue))
            let font=text.measure(in:size),w=ceil(font.width)+21,h:CGFloat=small ? 22:28
            let center=CGPoint(x:clamp(q.x,left+w/2,size.width-w/2-13),y:clamp(q.y,86,safeBottom))
            let box=CGRect(x:center.x-w/2,y:center.y-h/2,width:w,height:h)
            if occupied.contains(where:{$0.intersects(box.insetBy(dx:-3,dy:-3))}){return}
            occupied.append(box)
            let path=Path(roundedRect:box,cornerRadius:9)
            ctx.fill(path,with:.color(ink.opacity(0.94)))
            ctx.stroke(path,with:.color(hue.opacity(0.60)),lineWidth:1)
            ctx.draw(text,at:center)
        }
        func circle(_ p:CGPoint,_ radius:CGFloat,_ hue:Color) {
            let bounds=CGRect(x:p.x-radius,y:p.y-radius,width:2*radius,height:2*radius)
            ctx.fill(Path(ellipseIn:bounds),with:.color(ink.opacity(0.84)))
            ctx.stroke(Path(ellipseIn:bounds),with:.color(hue),lineWidth:2)
        }
        func stroke(_ path:Path,_ hue:Color,_ width:CGFloat,_ dash:[CGFloat]=[]) {
            ctx.stroke(path,with:.color(hue),style:StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round,dash:dash))
        }
        func stream(_ line:[V3],_ dir:CGFloat,_ hue:Color) {
            var trail=Path(),arrows=Path(),last:CGPoint?,step:CGFloat=19
            for point in line {
                guard let q=project(point) else{last=nil;continue}
                defer{last=q}
                guard let v=last else{trail.move(to:q);continue}
                let dx=q.x-v.x,dy=q.y-v.y,d=hypot(dx,dy)
                trail.addLine(to:q)
                step+=d
                if step>46 && d>0.04 && canvas.contains(q) {
                    let u=dir*dx/d,w=dir*dy/d
                    arrows.move(to:CGPoint(x:q.x-4*u+5*w,y:q.y-4*w-5*u))
                    arrows.addLine(to:CGPoint(x:q.x+5*u,y:q.y+5*w))
                    arrows.addLine(to:CGPoint(x:q.x-4*u-5*w,y:q.y-4*w+5*u))
                    step=0
                }
            }
            stroke(trail,hue.opacity(0.22),21)
            stroke(trail,ink.opacity(0.76),5)
            stroke(trail,hue,2,flow.current.source == .localDischarge ? []:[6,4])
            stroke(arrows,ink.opacity(0.76),5);stroke(arrows,hue,2.65)
        }
        guard let target=flow.tap,let q=project(target) else{
            chip(s.text(flow.role == .flowStudy ? "noFlowSite":"noWetTap"),at:CGPoint(x:x,y:92),outlet)
            return
        }
        let station=flow.role == .riverOutfall ? outlet:fresh
        if let start=project(flow.site),hypot(start.x-q.x,start.y-q.y)>14 {
            var path=Path()
            path.move(to:start);path.addLine(to:q)
            stroke(path,ink.opacity(0.59),3.8);stroke(path,station,1.55,[3,4])
        }
        stream(flow.upper,-1,fresh);stream(flow.lower,1,outlet)
        for port in flow.ports {
            guard let p=project(port.point),canvas.contains(p) else{continue}
            let color=port.risk ? error:port.role.withdrawal ? fresh:outlet
            if port.risk {circle(p,11,color)}
            circle(p,5.2,color)
        }
        circle(q,8,flow.danger ? error:station)
        ctx.fill(Path(ellipseIn:CGRect(x:q.x-2.7,y:q.y-2.7,width:5.4,height:5.4)),with:.color(.white))
        let velocity=flow.current.source == .localDischarge ? String(format:"  %.2f m/s",flow.current.speed):""
        let conditions=s.text(flow.current.source.rawValue)+velocity
        let level=s.text("tapDepth")+String(format:" %.1f m",flow.depth)
        chip(conditions+"   ·   "+level,at:CGPoint(x:x,y:91),.white,weight:.semibold)
        if flow.danger {
            chip(s.text(flow.role.withdrawal ? "inletHazard":"downstreamHazard"),at:CGPoint(x:x,y:124),error,weight:.semibold)
        }
        func endLabel(_ points:[V3],_ title:String,_ color:Color){
            for p in points.reversed() {
                guard let v=project(p),v.x>left+48,v.x<size.width-56,v.y>143,v.y<safeBottom,hypot(q.x-v.x,q.y-v.y)>63 else{continue}
                let n=occupied.count
                chip(s.text(title),at:v,color,weight:.bold)
                if occupied.count>n {break}
            }
        }
        endLabel(flow.upper,"streamAbove",fresh)
        endLabel(flow.lower,"streamBelow",outlet)
        if canvas.contains(q),flow.role != .flowStudy {
            let name=s.text(flow.role.rawValue)
            let suffix=flow.automatic ? " · "+s.text("tapAuto"):""
            chip(name+suffix,at:CGPoint(x:q.x,y:q.y-29),station,small:true)
        }
        for port in flow.ports where port.risk {
            if let p=project(port.point),canvas.contains(p) {
                chip(s.text(port.role.rawValue),at:CGPoint(x:p.x,y:p.y+26),error,small:true)
            }
        }
    }
}
