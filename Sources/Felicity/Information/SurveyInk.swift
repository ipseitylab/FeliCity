import SwiftUI
import simd

@MainActor enum SurveyInk {
    static func draw(_ context:inout GraphicsContext,s:Studio,size:CGSize,project:(V3)->CGPoint?) {
        let mode=s.activeLayer,town=s.city.town
        let terrain=s.built.geometry.floor
        func pin(_ p:V2,_ y:Float=1)->CGPoint? {project(xyz(p,Land.sample(terrain,p)+y))}
        func arrow(_ a:CGPoint,_ b:CGPoint,_ tint:Color,dashed:Bool=false) {
            let dx=b.x-a.x,dy=b.y-a.y,len=hypot(dx,dy)
            guard len>6 else{return}
            let u=dx/len,v=dy/len
            var path=Path();path.move(to:a);path.addLine(to:b)
            context.stroke(path,with:.color(tint),style:StrokeStyle(lineWidth:dashed ? 1.6:2.75,dash:dashed ? [5,5]:[]))
            let x=a.x+dx*0.62,y=a.y+dy*0.62
            var head=Path()
            head.move(to:CGPoint(x:x+7*u,y:y+7*v))
            head.addLine(to:CGPoint(x:x-5*u+4*v,y:y-5*v-4*u))
            head.addLine(to:CGPoint(x:x-5*u-4*v,y:y-5*v+4*u))
            head.closeSubpath()
            context.fill(head,with:.color(tint))
        }
        if mode.chain {
            guard let p=s.mapPin,let index=town.lot(at:p,range:16),town.lots[index].trading else{return}
            let lot=town.lots[index]
            guard let a=pin(lot.center,8) else{return}
            let inbound=mode == .supplier
            let active=ChainLinks(lot,in:town,inbound:inbound)
            let shipping=Set(active.shipments.map{inbound ? $0.source:$0.destination})
            let close=active.peers.sorted{distance_squared($0.center,lot.center)<distance_squared($1.center,lot.center)}
            var count=0
            for peer in close {
                let actual=shipping.contains(peer.id)
                if !actual && count>=12 {continue}
                guard let b=pin(peer.center,8) else{continue}
                if !actual {count+=1}
                let tint=actual ? Color.mint:StudioPalette.amber
                arrow(inbound ? b:a,inbound ? a:b,tint,dashed:!actual)
                if count<9 || actual {
                    let label=Text("#\(peer.id)  "+s.text(peer.product.rawValue)).font(.caption.bold()).foregroundColor(tint)
                    let caption=context.resolve(label)
                    let span=caption.measure(in:size)
                    let box=CGRect(x:b.x-span.width/2-5,y:b.y-span.height/2-3,width:span.width+10,height:span.height+6)
                    context.fill(Path(roundedRect:box,cornerRadius:6),with:.color(StudioPalette.background.opacity(0.9)))
                    context.draw(caption,at:b)
                }
            }
            return
        }
        if let guide=s.windGuide,let a=pin(guide.origin,5),let b=pin(guide.edge(1,0),5) {
            var cone=Path()
            for (i,p) in [guide.edge(0,-1),guide.edge(1,-1),guide.edge(1,1),guide.edge(0,1)].enumerated(){
                guard let q=pin(p,5) else{continue}
                if i==0 {cone.move(to:q)}else{cone.addLine(to:q)}
            }
            cone.closeSubpath()
            context.fill(cone,with:.color(StudioPalette.amber.opacity(0.174)))
            context.stroke(cone,with:.color(StudioPalette.amber),style:StrokeStyle(lineWidth:1.4,dash:[5,4]))
            arrow(a,b,.white)
        }
        let guide=s.windGuide
        if mode == .transit {
            let colors=Dictionary(uniqueKeysWithValues:town.lines.filter{$0.operating(town.hour)}.map{($0.id,$0.paint)})
            for entry in PassengerAccess.displayed(town,s.built.streets) {
                if let color=colors[entry.line],let q=pin(entry.point,4) {
                    let ring=Path(ellipseIn:CGRect(x:q.x-4,y:q.y-4,width:8,height:8))
                    context.fill(ring,with:.color(swatch(color)))
                    context.stroke(ring,with:.color(.white),lineWidth:1.25)
                }
            }
            return
        }
        guard ![ServiceLayer.relief,.age,.savings,.population,.vacancies,.happiness,.levels,.profit,.freight,.outside,.trafficLoad,.residential,.commerce,.industrial,.offices,.knowledgeSites,.creativeSites].contains(mode) else{return}
        let symbol=context.resolve(Text(Image(systemName:mode.icon)).font(.system(size:11,weight:.bold)).foregroundColor(.white))
        let warning=context.resolve(Text(Image(systemName:"exclamationmark.triangle.fill")).font(.system(size:12)).foregroundColor(.yellow))
        var claimed=Set<Int>()
        for site in town.lots {
            let exposed=guide?.affected(site) ?? false
            guard exposed || mode.facility(site) else{continue}
            guard let q=pin(site.center,Float(site.occupiedFloors)*3.74+5),
                  q.x>8,q.x<size.width-8,q.y>12,q.y<size.height-12 else{continue}
            let cell=Int(q.x/28)+Int(q.y/28)*4096
            guard claimed.insert(cell).inserted else{continue}
            let disk=Path(ellipseIn:CGRect(x:q.x-10,y:q.y-10,width:20,height:20))
            context.fill(disk,with:.color(StudioPalette.background.opacity(0.91)))
            context.stroke(disk,with:.color(exposed || !site.active ? StudioPalette.coral:accent),lineWidth:1.5)
            context.draw(exposed ? warning:symbol,at:q)
        }
    }
}
