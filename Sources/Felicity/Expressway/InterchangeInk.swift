import SwiftUI
import simd

@MainActor enum InterchangeInk {
    static func draw(_ ctx:inout GraphicsContext,s:Studio,project:(V3)->CGPoint?,plot:(V2)->V3) {
        let cyan=swatch(0x73fff3),gold=swatch(0xffdd86),shadow=swatch(0x092233)
        func marker(_ p:V3,_ size:CGFloat,_ color:Color,square:Bool=false) {
            guard let q=project(p) else{return}
            let rect=CGRect(x:q.x-size/2,y:q.y-size/2,width:size,height:size)
            let shape=square ? Path(roundedRect:rect,cornerRadius:2):Path(ellipseIn:rect)
            ctx.fill(shape,with:.color(shadow.opacity(0.9)))
            ctx.stroke(shape,with:.color(color),lineWidth:1.7)
        }
        func stroke(_ points:[V3],_ tint:Color,_ width:CGFloat,dash:[CGFloat]=[],arrows:Bool=false) {
            var path=Path(),heads=Path(),previous:CGPoint?,remaining:CGFloat=22
            for p in points {
                guard let q=project(p) else{previous=nil;continue}
                defer{previous=q}
                guard let a=previous else{path.move(to:q);continue}
                path.addLine(to:q)
                guard arrows else{continue}
                let delta=CGPoint(x:q.x-a.x,y:q.y-a.y),length=hypot(delta.x,delta.y)
                if length<0.001 || length>1200 {continue}
                let dx=delta.x/length,dy=delta.y/length
                while remaining<length {
                    let b=CGPoint(x:a.x+dx*remaining,y:a.y+dy*remaining)
                    let c=CGPoint(x:b.x-5*dx,y:b.y-5*dy)
                    heads.move(to:CGPoint(x:c.x+dy*3.1,y:c.y-dx*3.1))
                    heads.addLine(to:b)
                    heads.addLine(to:CGPoint(x:c.x-dy*3.1,y:c.y+dx*3.1))
                    remaining+=34
                }
                remaining-=length
            }
            for back in [true,false] {
                let color=back ? shadow.opacity(0.78):tint
                ctx.stroke(path,with:.color(color),style:StrokeStyle(lineWidth:width+(back ? 2.6:0),lineCap:.round,lineJoin:.round,dash:dash))
                if arrows {
                    ctx.stroke(heads,with:.color(color),style:StrokeStyle(lineWidth:back ? 4.1:1.9,lineCap:.round,lineJoin:.round))
                }
            }
        }
        guard let job=s.hub else{
            let net=s.built.net
            for node in net.junctions where !node.ramp && !node.isCircle && node.arms.count>=3 {
                marker(node.center,9,.white.opacity(0.9))
            }
            let hosts=Set(s.city.plan.roads.filter(\.deckCandidate).map(\.id))
            for span in net.crossings where hosts.contains(span.top) && hosts.contains(span.bottom) {
                marker(span.center,10,gold,square:true)
            }
            if let p=s.draft.cursor {marker(plot(p),s.draft.dots.isEmpty ? 10:21,cyan)}
            return
        }
        let center=job.site.center
        let ring=(0...144).map{i in
            let a=Float(i)*Float.pi/72
            return center+xyz(V2(cos(a),sin(a))*job.radius,0.5)
        }
        stroke(ring,cyan.opacity(0.89),1.45,dash:[12,9])
        for p in job.handles {marker(p,9,cyan,square:true)}
        let current=s.shownRoad?.hub==job ? s.draft.preview?.candidate:nil
        let roads=current?.roads ?? (s.city.plan.roads+job.additions)
        var labels=[(Int,CGPoint,Color)]()
        let indices=job.site.legs.indices.sorted{a,b in
            job.main?.contains(job.site.legs[a].id) != true && job.main?.contains(job.site.legs[b].id)==true
        }
        for i in indices {
            let arm=job.site.legs[i]
            guard let road=roads.first(where:{$0.id==arm.id.road}) else{continue}
            let line=job.approach(arm,in:road),main=job.main?.contains(arm.id)==true
            let shade=main ? gold:Color.white
            stroke(line,shade,main ? 3.8:2.55)
            guard let end=line.last,let q=project(end) else{continue}
            marker(end,8,shade,square:true)
            guard let origin=project(center) else{continue}
            let len=max(1,hypot(q.x-origin.x,q.y-origin.y))
            let dx=(q.x-origin.x)/len,dy=(q.y-origin.y)/len
            var label=CGPoint(x:q.x+dx*18,y:q.y+dy*18)
            while labels.contains(where:{hypot($0.1.x-label.x,$0.1.y-label.y)<24}) {
                label.x-=dy*25;label.y+=dx*25
                if abs(dx)+abs(dy)<0.1 {label.x+=25}
            }
            labels.append((i,label,shade))
        }
        for r in current?.roads.filter(job.collector) ?? [] {stroke(r.path,.white,2.55)}
        for r in current?.roads.filter(job.shows) ?? [] {
            let color=s.draft.problem==nil ? cyan:StudioPalette.coral
            stroke(r.path,color,2.25,arrows:true)
        }
        for (i,q,color) in labels {
            let circle=Path(ellipseIn:CGRect(x:q.x-11,y:q.y-11,width:22,height:22))
            ctx.fill(circle,with:.color(shadow))
            ctx.stroke(circle,with:.color(color),lineWidth:1.65)
            ctx.draw(Text(String(i+1)).font(.system(size:12.3,weight:.bold,design:.rounded)).foregroundColor(color),at:q)
        }
        if s.hubAdding,let cursor=s.draft.cursor {
            stroke([center,plot(cursor)],cyan,2,dash:[5,5])
            marker(plot(cursor),11,cyan)
        }
        if job.site.legs.isEmpty {marker(center,13,gold)}
    }
}
