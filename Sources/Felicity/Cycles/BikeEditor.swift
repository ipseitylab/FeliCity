import Foundation
import simd
import FelicityContracts
import SwiftUI

struct BikeTool {
    var size:BaySize = .regular
    var remove=false
    var selected:Int?
}
struct BikeEdit:Sendable {
    let site:HireBay
    let install:Bool
    func apply(to town:inout Town,reverse:Bool)->Bool {
        var service=town.cycling ?? CycleService()
        if reverse != install {
            var bay=site
            // Undo reinstates the location, not an old copy of the fleet.
            bay.places=Array(repeating:.free,count:bay.places.count)
            do {try service.install(bay)} catch {return false}
        } else {
            guard service.index(site.id) != nil else{return false}
            service.remove(site.id)
        }
        town.cycling=service
        return true
    }
}
extension Studio {
    var onBikes:Bool {tool == .city && action == .bikePlanner}
    func bayUnder(_ p:V2)->HireBay? {
        let r=clamp(city.rig.camera.range*0.022,2.26,15)
        guard let sites=city.town.cycling?.bays else{return nil}
        var selected:HireBay?,best=r
        for b in sites {
            var distanceTo=distance(b.center,p)
            for v in b.strip?.edges ?? [] {distanceTo=min(distanceTo,distance(v.plane,p))}
            if distanceTo<best {best=distanceTo;selected=b}
        }
        return selected
    }
    func bikePreview(_ view:inout Draft,at p:V2) {
        if let current=bayUnder(p) {
            view.bicycle=current;return
        }
        if bikeTool.remove {return}
        do {
            let candidate=try SidewalkSurvey(city,built).proposal(p,size:bikeTool.size)
            view.bicycle=candidate
            if !city.town.unlimited && candidate.price>city.town.balance {view.problem="funds"}
        }catch{view.problem=local(error,"bikeNoRoom")}
    }
    func placeBikeBay(_ p:V2) {
        guard !busy else{return}
        do {
            let step:BikeEdit
            if let old=bayUnder(p) {
                bikeTool.selected=old.id
                if !bikeTool.remove {version &+= 1;return}
                step=BikeEdit(site:old,install:false)
            }else{
                if bikeTool.remove {toast("cycleDeleteHint");return}
                step=BikeEdit(site:try SidewalkSurvey(city,built).proposal(p,size:bikeTool.size),install:true)
            }
            var town=city.town
            if step.install {try town.pay(step.site.price)}
            var record=Edit(sites:[],after:[],balanceChange:0)
            record.lots=nil;record.bikeEdit=step
            record.cashDelta=town.balance-city.town.balance
            guard step.apply(to:&town,reverse:false) else{throw Violation("capacity")}
            try history.push(record)
            bikeTool.selected=step.install ? step.site.id:nil
            city.town=town
            refreshBays()
        }catch{toast(local(error,"bikeNoRoom"))}
    }
    func refreshBays() {
        city.checkBays(built)
        city.town.recordOutlook(built.streets)
        dirty=true;version &+= 1;draftID &+= 1
        canUndo=history.canUndo;canRedo=history.canRedo
        draft=Draft();message="";refreshNeeded=true
    }
    func cycleLaw(_ id:Int?,edit:(inout CyclePolicy)->Void) {
        let t=city.town
        if let id,!t.districts.indices.contains(id) {return}
        let prior=id.map{t.districts[$0].cycles} ?? t.council?.cycles
        var next=prior ?? CyclePolicy()
        edit(&next)
        let value=next==CyclePolicy() ? nil:next
        if prior != value {adopt(.cycling(id,prior,value))}
    }
}
extension HireBay {
    var price:Int64 {Int64(capacity*7200+18700)}
}
@MainActor enum BikeInk {
    static func draw(_ ctx:inout GraphicsContext,s:Studio,size:CGSize,project:(V3)->CGPoint?) {
        var cells=Set<Int>()
        for b in s.city.town.cycling?.bays ?? [] {
            let anchor=b.strip?.center ?? xyz(b.anchor,s.city.land.h(b.anchor))
            guard let u=project(anchor+V3(0,2.78,0)),u.x>12,u.y>14,u.x<size.width-12,u.y<size.height-16 else{continue}
            let k=Int(u.x/51)+Int(u.y/30)*2048
            guard cells.insert(k).inserted else{continue}
            let tint=b.online ? b.outside>0 || b.available==0 ? StudioPalette.amber:StudioPalette.aqua:StudioPalette.coral
            let box=CGRect(x:u.x-24,y:u.y-12,width:48,height:23)
            let shape=Path(roundedRect:box,cornerRadius:9)
            ctx.fill(shape,with:.color(.black.opacity(0.78)))
            ctx.stroke(shape,with:.color(tint),lineWidth:b.id==s.bikeTool.selected ? 2:1)
            let symbol=Image(systemName:b.online ? "bicycle":"exclamationmark.triangle.fill")
            let badge=Text("\(symbol) \(b.available)")
            ctx.draw(badge.font(.system(size:11,weight:.bold)).foregroundColor(tint),at:u)
        }
        guard s.onBikes,let strip=s.draft.bicycle?.strip else{return}
        let hue=s.draft.problem != nil || s.bikeTool.remove ? StudioPalette.coral:StudioPalette.aqua
        let points=strip.edges
        for i in 1..<(points.count-2) {
            let a=points[i],b=points[i+1]
            let n=xyz(perp(unit(b.plane-a.plane))*strip.half,0)
            let quad=[a+n,b+n,b-n,a-n].compactMap(project)
            guard quad.count==4 else{continue}
            var poly=Path();poly.addLines(quad);poly.closeSubpath()
            ctx.fill(poly,with:.color(hue.opacity(0.36)))
            ctx.stroke(poly,with:.color(hue.opacity(0.93)),lineWidth:1.15)
        }
    }
}
