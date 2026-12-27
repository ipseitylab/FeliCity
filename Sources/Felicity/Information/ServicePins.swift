import SwiftUI
import simd

@MainActor enum ServicePins {
    static func draw(_ ctx:inout GraphicsContext,s:Studio,size:CGSize,project:(V3)->CGPoint?) {
        let mode=s.activeLayer
        guard mode != .normal,mode != .congestion else{return}
        if mode.survey {SurveyInk.draw(&ctx,s:s,size:size,project:project);return}
        guard mode != .attainment,mode != .bikeHire else{return}
        let town=s.city.town
        let list=town.services?.facilities ?? town.lots.indices.filter{mode.source(town.lots[$0])}
        let icon=ctx.resolve(Text(Image(systemName:mode.icon)).font(.system(size:12,weight:.semibold)).foregroundColor(.white))
        var claimed=Set<Int>()
        for i in list where town.lots.indices.contains(i) {
            let l=town.lots[i]
            guard mode.source(l) else{continue}
            let point=l.center
            let height=s.built.geometry.floor.height(point)
            let top=mode.radio ? l.engineer.phone.profile.height:Float(l.asset?.floors ?? l.kind.floors)*3.72
            guard let xy=project(xyz(point,height+top+2)),xy.x>14,xy.y>16,xy.x<size.width-14,xy.y<size.height-20 else{continue}
            let key=Int(xy.x/32)+Int(xy.y/32)*4096
            guard claimed.insert(key).inserted else{continue}
            let hot=(mode.stage != nil && (l.settlement?.enrolled ?? 0)>=l.teachingSeats) || l.transmitter?.congested==true
            let available=l.inService && town.hour>=l.born+3 && (mode.radio ? (l.transmitter?.limit ?? 0)>0:l.responseStrength>0)
            let tint:Color=available ? hot ? StudioPalette.amber:accent:StudioPalette.coral
            let center=CGPoint(x:xy.x,y:xy.y-10)
            let disk=Path(ellipseIn:CGRect(x:center.x-11,y:center.y-11,width:22,height:22))
            ctx.fill(disk,with:.color(StudioPalette.background.opacity(0.94)))
            ctx.stroke(disk,with:.color(tint),lineWidth:1.65)
            ctx.draw(icon,at:center)
        }
        if s.showBuilding,let site=s.draft.building,mode.source(site.lot) {
            let p=site.lot.center
            let radius=mode.radio ? site.lot.engineer.phone.profile.radius:425
            var arc=Path(),new=true
            for i in 0...96 {
                let a=Float(i)*Float.pi/48
                let q=p+V2(sin(a),cos(a))*radius
                guard let u=project(xyz(q,s.built.geometry.floor.height(q)+0.3)) else{new=true;continue}
                if new {arc.move(to:u);new=false}else{arc.addLine(to:u)}
            }
            let hue:Color=site.valid ? .white:StudioPalette.coral
            ctx.stroke(arc,with:.color(.black.opacity(0.43)),lineWidth:3.6)
            ctx.stroke(arc,with:.color(hue),style:StrokeStyle(lineWidth:1.72,dash:[7,4]))
        }
    }
}
