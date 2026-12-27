import simd
import Foundation
import SwiftUI

extension Studio {
    var drawingDistrict:Bool {tool == .city && action == .paintDistrict && !busy && !cityWide && paintDistrict}
    func traceDistrict(_ p:V2) {
        guard let last=districtTrail.last,districtTrail.count<2048 else{return}
        let d=distance(p,last)
        let step=max(radius*0.29,3.7)
        if d<min(4,step){return}
        let n=min(2048-districtTrail.count,max(1,Int(ceil(d/step))))
        districtTrail+=(1...n).map{lerp(last,p,Float($0)/Float(n))}
    }
    func policyChanged(boundary:Bool=false) {
        built.streets.ordinances.invalidate()
        if boundary {districtCursor=DistrictDisplay();city.checkBays(built,geometry:false)}
        city.validateTrips(built.streets)
        city.town.prepareTransit(graph:built.streets)
        canUndo=history.canUndo;canRedo=history.canRedo
        dirty=true;version+=1;refreshNeeded=true
    }
    func applyDistrict(_ samples:[V2]) {
        if busy {return}
        do {
            var t=city.town
            let change=try t.brushDistrict(district,trail:samples,radius:radius,territory:city.land.territory,erase:eraseDistrict)
            var entry=Edit(sites:[],after:[],balanceChange:0)
            entry.lots=nil;entry.districtEdits=change
            try history.push(entry)
            city.town=t
            policyChanged(boundary:true)
        }catch{toast(local(error))}
    }
    func districtName(_ id:Int)->String {
        if city.town.districts.indices.contains(id),let label=city.town.districts[id].name,!label.isEmpty{return label}
        return text("district")+" "+String(id+1)
    }
    func newDistrict(){
        guard !busy else{return}
        if city.town.districts.count>=Town.districtLimit {toast("capacity");return}
        city.town.districts.append(District())
        city.town.watch?.wards.append(WatchBudget())
        let count=city.town.districts.count
        city.town.enforcement?.includeDistricts(count)
        district=count-1
        cityWide=false;showDistrict=true;paintDistrict=true;eraseDistrict=false
        version+=1;dirty=true
    }
    func setMotorcycleBan(_ ban:Bool,for key:Int?) {
        let before=key.map{city.town.districts[$0].law} ?? city.town.cityPolicy.law
        var next=before;next.motorcyclesBanned=ban
        if next != before {adopt(.access(key,before,next))}
    }
    func setRestriction(_ group:FleetClass?,_ value:EmissionRule,for key:Int?) {
        let before=key.map{city.town.districts[$0].law} ?? city.town.cityPolicy.law
        var law=before
        if let group {law[group]=value}else{for use in FleetClass.allCases {law[use]=value}}
        guard before != law else{return}
        adopt(.access(key,before,law))
    }
}

func districtColor(_ number:Int)->Color {
    let palette:[Int]=[0x3cdac5,0xf4b548,0xf48568,0x69aeff,0xbc95ff,0xe891bf,0x9fc95c,0x4fbaca]
    if number>=palette.count {
        let f=(Double(number)*0.618034).truncatingRemainder(dividingBy:1)
        return Color(hue:f,saturation:0.56,brightness:0.95)
    }
    return swatch(palette[max(0,number)])
}

/// A small display cache outside of the simulation snapshot. Interior edges
/// are removed and cells of the same row become a single fill strip.
final class DistrictDisplay {
    struct Patch {
        let from:V2,to:V2,district:Int
        var midpoint:V2 {(from+to)*0.5}
    }
    var strips=[Patch]()
    var border=[Patch]()
    var anchors=[Int:V2]()
    private var stamp:UInt64?
    private var size=0
    private var surveyHour = -1
    private var details=[Int:WardFacts]()
    private var areas=[Int:Int]()
    func population(_ town:Town,in id:Int)->WardFacts {
        update(town)
        if surveyHour != town.hour {
            surveyHour=town.hour
            details.removeAll(keepingCapacity:true)
            for l in town.lots {
                details[l.district,default:WardFacts()].properties+=1
                details[l.district]?.population+=l.residents
                details[l.district]?.employed+=l.workers
            }
        }
        var result=details[id] ?? WardFacts()
        result.cellCount=areas[id,default:0]
        return result
    }
    func update(_ town:Town) {
        let map=town.zoning
        if stamp==map.revision && size==town.lots.count {return}
        size=town.lots.count;stamp=map.revision
        strips.removeAll(keepingCapacity:true);border.removeAll(keepingCapacity:true);anchors=[:]
        var count=[Int:Int]()
        func remember(_ k:Int,_ p:V2){
            anchors[k,default:.zero]+=p;count[k,default:0]+=1
        }
        let step=DistrictMap.columns,h=DistrictMap.cell/2
        for id in map.cells.keys.sorted() {
            guard let key=map.cells[id] else{continue}
            let zone=Int(key),p=DistrictMap.center(id)
            remember(zone,p)
            let low=p-h,high=p+h
            if id%step==0 || map.cells[id-1] != key {
                var next=id
                while next%step<step-1 && map.cells[next+1]==key {next+=1}
                strips.append(Patch(from:low,to:DistrictMap.center(next)+h,district:zone))
                border.append(Patch(from:low,to:V2(low.x,high.y),district:zone))
            }
            if id%step==step-1 || map.cells[id+1] != key {border.append(Patch(from:V2(high.x,low.y),to:high,district:zone))}
            if map.cells[id-step] != key {border.append(Patch(from:low,to:V2(high.x,low.y),district:zone))}
            if map.cells[id+step] != key {border.append(Patch(from:V2(low.x,high.y),to:high,district:zone))}
        }
        areas=count;surveyHour = -1
        let represented=Set(count.keys)
        for lot in town.lots where !represented.contains(lot.district) {remember(lot.district,lot.center)}
        for (id,n) in count {anchors[id]!/=Float(n)}
    }
}
@MainActor
extension Overlay {
    func districts(_ ctx:inout GraphicsContext,camera:Camera,plot:(V2)->V3,project:(V3)->CGPoint?) {
        let cache=s.districtCursor
        cache.update(s.city.town)
        let colors=s.city.town.districts.indices.map(districtColor)
        let range=max(470,camera.range*2.6)
        for v in cache.strips where abs(v.from.y-camera.focus.z)<range {
            let a=v.from,b=v.to
            let vertices=[a,V2(a.x,b.y),b,V2(b.x,a.y)].compactMap{project(plot($0))}
            if vertices.count<3 {continue}
            var p=Path()
            p.addLines(vertices);p.closeSubpath()
            ctx.fill(p,with:.color(colors[v.district].opacity(v.district==s.district ? 0.29:0.157)))
        }
        var edges=[Int:Path]()
        for e in cache.border where simd_distance_squared(e.midpoint,camera.focus.plane)<range*range {
            guard let a=project(plot(e.from)),let b=project(plot(e.to)) else{continue}
            edges[e.district,default:Path()].move(to:a)
            edges[e.district]?.addLine(to:b)
        }
        for (id,path) in edges {
            ctx.stroke(path,with:.color(colors[id]),style:StrokeStyle(lineWidth:id==s.district ? 2.05:1.22,lineCap:.round))
        }
        for (id,center) in cache.anchors {
            if let p=project(plot(center)) {
                let title=Text(s.districtName(id)).font(.system(size:12.5,weight:.semibold,design:.rounded)).foregroundColor(.white)
                let display=ctx.resolve(title)
                let size=display.measure(in:CGSize(width:144,height:19))
                let box=CGRect(x:p.x-size.width/2-12,y:p.y-15,width:size.width+24,height:30)
                let pill=Path(roundedRect:box,cornerRadius:15)
                ctx.fill(pill,with:.color(Color.black.opacity(0.68)))
                ctx.stroke(pill,with:.color(colors[id]),lineWidth:1.35)
                ctx.draw(display,in:box.insetBy(dx:12,dy:6))
            }
        }
        if !s.districtTrail.isEmpty {
            let tint=s.eraseDistrict ? Color.orange:colors[s.district]
            for v in s.districtTrail.suffix(200) {
                if let q=project(plot(v)),let e=project(plot(v+camera.right.plane*s.radius)) {
                    let r=hypot(e.x-q.x,e.y-q.y)
                    let box=CGRect(x:q.x-r,y:q.y-r*0.71,width:r*2,height:r*1.42)
                    ctx.fill(Path(ellipseIn:box),with:.color(tint.opacity(0.067)))
                }
            }
        }
    }
}
