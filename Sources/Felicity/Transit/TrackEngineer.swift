import Foundation
import simd
import FelicityContracts

struct TrackEngineer {
    let land:Land
    var lines:Railway
    var network:Network?
    var override=false
    var depth:Float=0
    var maxSpeed=90
    var includeYard=true
    var depot:Int?
    var powered=true
    var lots=[Lot]()
    var parcels:ParcelIndex?
    var trunk:TransitBody?
    var hsr:Bool {maxSpeed>=250 || trunk != nil}

    private func stationEntry(_ center:V2,_ tangent:V2,_ design:PlatformType)->[V2] {
        var access=[V2]()
        for sign:Float in [-1,1] {
            let desired=center+tangent*(sign*42)
            var point=desired+perp(tangent)*sign*11
            if let net=network,let hit=net.nearest(desired,limit:53) {
                let radius=net.cells[Network.key(hit.point.plane)]?.first(where:{$0.road==hit.road})?.half ?? 9
                let normal=perp(hit.tangent)*sign
                for shift:Float in [0,8,-8,18,-18,32,-32] {
                    let test=hit.point.plane+normal*(radius+2.7)+hit.tangent*shift
                    if land.h(test)>0 && !net.occupied(test,extra:1.1) {point=test;break}
                }
            }
            if land.depth(point)<0.15 && land.territory.owns(point,margin:2){access.append(point)}
        }
        if design == .interchange {
            let q=center+perp(tangent)*36
            if land.h(q)>0 && land.territory.owns(q,margin:3){access.append(q)}
        }
        return access
    }
    private func station(_ marks:[RailAnchor],_ i:Int,id:Int,others:[RailStation])throws->RailStation{
        let k=marks[i],p=k.point
        let previous=marks[max(i-1,0)].point,following=marks[min(i+1,marks.count-1)].point
        let tangent=unit(unit(p-previous)+unit(following-p))
        guard length_squared(tangent)>0.9 else{throw Violation("trackBend")}
        guard land.territory.owns(p,margin:18) else{throw Violation("tileBoundary")}
        let ground=land.h(p)
        if !override && land.depth(p)>0.25{throw Violation("dryStation")}
        let h=ground+k.tier.altitude+(k.tier.underground ? -depth:0)
        let close=others+lines.stations.values
        var hall=id,best:Float=145
        for s in close {
            let d=distance(s.center.plane,p)
            if d<98 && abs(h-s.center.y)<7.2 && !override {throw Violation("metroOverlap")}
            if d<best || (d==best && s.concourse<hall){hall=s.concourse;best=d}
        }
        let entrance=try k.design.modern ? hallSite(p,along:tangent,design:k.design,level:k.tier):nil
        let entries=entrance?.1 ?? stationEntry(p,tangent,k.design)
        guard !entries.isEmpty else{throw Violation("dryStation")}
        return RailStation(id:id,title:k.name,center:xyz(p,h),tangent:tangent,surface:ground,tier:k.tier,
                           design:k.design,concourse:hall,access:entries,opening:0,portalAxis:entrance?.0)
    }
    private func profile(_ a:RailStation,_ b:RailStation,id:Int,siblings:[Track])throws->Track {
        let p=a.center.plane,q=b.center.plane
        let length=distance(p,q)
        if hsr && length<(maxSpeed>=250 ? 380:292) {throw Violation("rapidSpacing")}
        guard (145...22500).contains(length) else{throw Violation("platformSpacing")}
        let dir=unit(q-p)
        let ta=dot(a.tangent,dir)<0 ? -a.tangent:a.tangent
        let tb=dot(b.tangent,dir)<0 ? -b.tangent:b.tangent
        let lead=hsr ? 116:min(66,0.245*length)
        let u=p+ta*lead,v=q-tb*lead
        let handle=min(distance(u,v)*0.405,hsr ? 3300:780)
        var line=[V2]()
        func addLine(_ x:V2,_ y:V2) {
            let n=max(1,Int(ceil(distance(x,y)/8)))
            for j in 0..<n{line.append(lerp(x,y,Float(j)/Float(n)))}
        }
        addLine(p,u)
        let n=max(3,Int(ceil(distance(u,v)/6.4)))
        for j in 0..<n {line.append(Alignment.cubic(u,u+ta*handle,v-tb*handle,v,Float(j)/Float(n)))}
        addLine(v,q);line.append(q)
        var stations=[Float](repeating:0,count:line.count)
        var radius:Float=1e6
        for i in 1..<line.count {
            let x=line[i-1],y=line[i]
            let d=distance(x,y)
            if d<0.04 || d>15.8{throw Violation("trackBend")}
            stations[i]=stations[i-1]+d
            if i>=2 {
                let prev=line[i-2],s=x-prev,t=y-x
                let den=2*abs(cross2(s,t))
                if den>0.001 {radius=min(radius,simd_length(s)*d*distance(prev,y)/den)}
            }
        }
        if hsr && radius<(maxSpeed>=250 ? 360:172) && !override {throw Violation("rapidBend")}
        if radius<67 && !override {throw Violation("trackBend")}
        let total=stations.last!
        let bothBelow=a.tier.underground && b.tier.underground
        let bothHigh=a.tier == .viaduct && b.tier == .viaduct
        var elevations=line.indices.map{j in mixF(a.center.y,b.center.y,smooth((stations[j]-lead)/(total-2*lead)))}
        elevations[0]=a.center.y;elevations[elevations.count-1]=b.center.y
        let terrain=line.map{land.h($0)}
        // Propagate cover and clearance constraints outward. The slope envelope
        // excludes platform throats, where passenger doors require level floors.
        if bothBelow || bothHigh {
            for j in line.indices where stations[j]>lead && stations[j]<total-lead{
                if bothBelow {elevations[j]=min(elevations[j],terrain[j]-6.8)}
                else {elevations[j]=max(elevations[j],max(0,terrain[j])+7.6)}
            }
            for _ in 0..<2 {
                for end in [false,true] {
                    for i in 1..<line.count {
                        let k=end ? line.count-1-i:i,src=end ? k+1:k-1
                        let h=abs(stations[k]-stations[src])*(hsr ? 0.024:0.049)
                        if stations[k]<=lead || stations[k]>=total-lead {continue}
                        if bothBelow{elevations[k]=min(elevations[k],elevations[src]+h)}
                        else{elevations[k]=max(elevations[k],elevations[src]-h)}
                    }
                }
            }
        }
        var cover:Float=1e6,slope:Float=0
        var path=[V3]()
        for i in line.indices {
            let h=elevations[i],point=xyz(line[i],h)
            if !land.territory.owns(line[i],margin:6){throw Violation("tileBoundary")}
            if i>0 {
                slope=max(slope,abs(elevations[i]-elevations[i-1])/distance(line[i],line[i-1])*100)
                stations[i]=stations[i-1]+distance(path[i-1],point)
            }
            let depth=terrain[i]-h
            if bothBelow{cover=min(cover,depth)}
            if !override {
                if bothBelow && depth<5.7 {throw Violation("tunnelCover")}
                if bothHigh && -depth<6.7 {throw Violation("viaductClearance")}
                if !bothBelow && !bothHigh && abs(depth)<5.5 {
                    if land.depth(line[i])>0.44{throw Violation("trackWet")}
                    if let road=network?.nearest(line[i],limit:14),abs(h-road.point.y)<5.7 && distance(road.point.plane,line[i])<9 {
                        throw Violation("railConflict")
                    }
                }
            }
            path.append(point)
        }
        if hsr && slope>(maxSpeed>=250 ? 3.5:4.3) && !override {throw Violation("rapidSlope")}
        if slope>6.5 && !override{throw Violation("trackSlope")}
        if !override {
            let block=Set(path.map{Network.key($0.plane)})
            for old in Array(lines.tracks.values)+siblings where ![old.a,old.b].contains(a.id) && ![old.a,old.b].contains(b.id) {
                for w in old.path {
                    let k=Network.key(w.plane)
                    if !block.contains(k) && !block.contains(k+1) && !block.contains(k-1) && !block.contains(k+2048) && !block.contains(k-2048){continue}
                    if path.contains(where:{abs($0.y-w.y)<6 && distance_squared($0.plane,w.plane)<92}) {throw Violation("metroOverlap")}
                }
            }
        }
        let speed=min(maxSpeed,max(18,Int(3.6*sqrt(radius*1.15))))
        return Track(id:id,a:a.id,b:b.id,path:path,stations:stations,designSpeed:speed,distance:stations.last!,
                     grade:slope,radius:radius,cover:cover,power:powered)
    }
    func design(_ marks:[RailAnchor])throws->TrackPlan{
        guard (2...32).contains(marks.count),((25...140).contains(maxSpeed) || [250,300,350].contains(maxSpeed) || (trunk == .commuter && maxSpeed==160)),(0...40).contains(depth) else{throw Violation("lineHint")}
        var added=[RailStation](),selected=[RailStation](),aligned=[RailStation](),rails=[Track]()
        var datum:Float?
        if let tier=marks.first?.tier,(tier.underground || tier == .viaduct),marks.allSatisfy({$0.tier==tier || tier.underground && $0.tier.underground && $0.station != nil}) {
            var low:Float=220,high:Float=0
            let fixed=marks.compactMap{$0.station.flatMap{lines.stations[$0]?.center.y}}
            for (a,b) in zip(marks,marks.dropFirst()){
                let samples=min(8000,max(2,Int(ceil(distance(a.point,b.point)/8))))
                for i in 0...samples {
                    let h=land.h(lerp(a.point,b.point,Float(i)/Float(samples)))
                    low=min(low,h);high=max(high,h)
                }
            }
            if tier.underground {datum=min(low+tier.altitude-depth,fixed.min() ?? 300)}
            else {datum=max(high+tier.altitude,fixed.max() ?? -300)}
        }
        var structure=MetroRoute(stops:[],links:[],yard:0)
        var cost:Int64=0
        for (i,mark) in marks.enumerated(){
            let current:RailStation
            if let key=mark.station {
                guard var old=lines.stations[key],old.border==nil,old.design.metro != hsr else{throw Violation("badMetro")}
                if let prior=selected.first(where:{$0.id==key}) {old=prior}
                else if old.stationHouse != nil && !lines.commissioned(old.id) {
                    let before=marks[max(0,i-1)].point,after=marks[min(marks.count-1,i+1)].point
                    let dir=unit(unit(old.center.plane-before)+unit(after-old.center.plane))
                    guard length_squared(dir)>0.9 else{throw Violation("trackBend")}
                    old.tangent=dir;aligned.append(old)
                }
                current=old
            }
            else if i==marks.count-1,marks.count>=4,let s=selected.first,s.tier==mark.tier,distance(mark.point,s.center.plane)<24 {current=s}
            else{
                guard mark.design.metro != hsr else{throw Violation("badMetro")}
                var new=try station(marks,i,id:lines.nextStation+added.count,others:added)
                if let datum {new.center.y=datum}
                let bundle=new.levels
                if !override {
                    for other in added+lines.stations.values {
                        let d=distance(other.center.plane,new.center.plane)
                        if d<98 && bundle.contains(where:{abs($0.center.y-other.center.y)<7.2}){throw Violation("metroOverlap")}
                    }
                }
                added+=bundle;current=bundle[0]
                cost+=Int64(new.design.factor)*new.tier.cost
            }
            if let a=selected.last{
                if let existing=lines.segment(a.id,current.id){structure.links.append(existing)}
                else{
                    let item=try profile(a,current,id:lines.nextTrack+rails.count,siblings:rails)
                    rails.append(item);structure.links.append(item.id)
                    cost+=Int64(item.distance)*(a.tier.cost+current.tier.cost)/2
                }
            }
            structure.stops.append(current.id);selected.append(current)
        }
        var yard:TrainYard?
        if let depot,let option=lines.yards[depot],option.active {
            guard lines.linked(option.platform,to:Set(structure.stops)) else{throw Violation("yardDisconnected")}
            structure.yard=depot
        }else if includeYard,let origin=selected.first{
            let tangent=origin.tangent
            var loc:V2?
            for f:Float in [-1,1] {for k:Float in [1,-1,0] {
                let q=origin.center.plane+tangent*f*(hsr ? 168:123)+perp(tangent)*k*(hsr ? 51:38)
                if !origin.tier.underground && k==0 {continue}
                if land.territory.owns(q,margin:34) && land.depth(q)<0.05 && !(network?.occupied(q,extra:6) ?? false) {loc=q;break}
            }}
            if loc==nil && origin.tier.underground {loc=origin.center.plane+origin.tangent*35}
            guard let q=loc else{throw Violation("yardSite")}
            yard=TrainYard(id:lines.nextYard,platform:origin.id,yard:xyz(q,origin.tier.underground ? origin.center.y:land.h(q)+0.2),tracks:4)
            structure.yard=lines.nextYard;cost+=165_000_000
        }else{throw Violation("yardNeeded")}
        return TrackPlan(stations:added,tracks:rails,yard:yard,route:structure,cost:cost,aligned:aligned,
                         express:trunk ?? (hsr ? (maxSpeed==350 ? .fast350:maxSpeed==300 ? .fast300:.fast250):nil))
    }
}
extension Railway {
    func linked(_ origin:Int,to target:Set<Int>)->Bool{
        if target.contains(origin){return true}
        var seen=Set([origin]),queue=[origin]
        while let p=queue.popLast(){
            for link in tracks.values where link.a==p || link.b==p {
                let q=p==link.a ? link.b:link.a
                if target.contains(q){return true}
                if seen.insert(q).inserted {queue.append(q)}
            }
        }
        return false
    }
}
