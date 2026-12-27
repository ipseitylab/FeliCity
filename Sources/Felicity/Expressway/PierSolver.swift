import Foundation
import simd

struct PierSolver {
    struct Space {
        var right:V2
        var origin:V3
        var lateral:Float
        var offset:Float
        var half:Float
        var station:Float
        var road:Int
    }
    var strips=[Int:[StripRange]]()
    var rulers=[Int:Chainage]()
    var verges=[Int:[RampVerge]]()
    var excluded=[Int:[(p:V2,distance:Float)]]()
    init(_ net:Network,_ all:[Road]) {
        for r in all where r.section.custom || r.openings != nil || net.aprons[r.id] != nil {
            let parts=r.section.layout.filter{$0.strip.kind == .pierReserve}
            if parts.isEmpty && r.openings==nil && net.aprons[r.id]==nil {continue}
            strips[r.id]=parts;rulers[r.id]=Chainage(net.design.alignment(r))
            for j in net.byRoad[r.id] ?? [] {
                let n=net.junctions[j]
                if n.paved {
                    excluded[r.id,default:[]].append((n.center.plane,n.span+4))
                }
                for tie in n.rampTies ?? [] {
                    if let verge=RampVerge(tie,r){verges[r.id,default:[]].append(verge)}
                }
            }
        }
    }
    func supports(_ q:V3,axis:V2,road:Road,map:[Int:Road],net:Network,land:Land)->Pier? {
        let normal=perp(axis),width=road.section.half
        var neighbors=[Int:Space]()
        net.around(q.plane){s in
            if s.road==road.id || s.covered {return}
            let v=(s.b-s.a).plane
            let f=clamp(dot(q.plane-s.a.plane,v)/max(1e-5,length_squared(v)),0,1)
            let p=lerp(s.a,s.b,f)
            if p.y>q.y+0.94 {return}
            let d=distance(p.plane,q.plane)
            if d>s.half+min(11,width)+4 || d>=(neighbors[s.road]?.offset ?? .infinity) {return}
            let tangent=unit(v),right=perp(tangent)
            let m=rulers[s.road]?.station(s.i,f) ?? 0
            neighbors[s.road]=Space(right:right,origin:p,lateral:dot(q.plane-p.plane,right),offset:d,
                half:s.half,station:m,road:s.road)
        }
        let headroom=q.y-land.h(q.plane)
        let anchor=clamp(0.85+max(0,headroom-8)*0.022,0.85,2.65)
        var candidates:[Float]=[]
        for n in neighbors.values.sorted(by:{$0.road<$1.road}) {
            let cosine=dot(n.right,normal)
            guard abs(cosine)>0.85,n.offset<n.half else{continue}
            for part in strips[n.road] ?? [] {
                let shift=(part.center-n.lateral)/cosine
                if abs(shift)<width*0.74 {candidates.append(shift)}
            }
        }
        candidates.sort{abs($0)<abs($1)}
        candidates.append(0)
        if road.connector?.bend != nil {candidates.append(contentsOf:[width*0.42,-width*0.42,width*0.64,-width*0.64])}
        for step in candidates {
            let p=q+xyz(normal*step,0)
            var clear=true,radius=anchor
            var protected:Int?
            for n in neighbors.values {
                guard let lower=map[n.road] else{continue}
                let delta=p.plane-n.origin.plane,x=dot(delta,n.right)
                if length(delta)>n.half+anchor+1.05 {
                    if let strips=verges[n.road],strips.contains(where:{verge in
                        x*Float(verge.side)>0 && abs(x)>n.half+verge.shift(n.station)-anchor-0.72 &&
                        abs(x)<n.half+verge.shift(n.station)+anchor+0.8
                    }) {clear=false;break}
                    continue
                }
                if let slot=strips[n.road]?.first(where:{abs(x-$0.center)<$0.strip.width*0.5-1.18}),
                    q.y-n.origin.y>=6.5,abs(dot(normal,n.right))>0.8,
                    !lower.medianClear(n.station,margin:3.75),
                    excluded[n.road]?.contains(where:{distance(p.plane,$0.p)<$0.distance}) != true {
                    radius=min(radius,slot.strip.width*0.5-0.57-abs(x-slot.center))
                    protected=n.road;continue
                }
                // When the sidewalk moves outside a ramp it leaves a protected
                // foundation strip between the running lanes and the footway.
                if road.connector?.touches(n.road)==true,let aisles=verges[n.road],
                   aisles.contains(where:{verge in
                       let v=x*Float(verge.side)
                       return v>verge.limit+anchor+0.4 && v+anchor+0.38<verge.limit+verge.shift(n.station)
                   }) {continue}
                clear=false;break
            }
            if !clear || radius<0.59 {continue}
            return Pier(road:road.id,top:p,shift:abs(step),radius:radius,axis:axis,half:width,
                        deckCenter:q,protected:protected)
        }
        return nil
    }
}
extension Geometry {
    mutating func concretePier(_ pier:Pier,ground:Float) {
        if let portal=pier.portal {portalBent(pier,portal,ground);return}
        let q=pier.top,axis=pier.axis,normal=perp(axis)
        let center=pier.deckCenter ?? q
        let r=pier.radius,height=q.y-ground
        if height<1.45 {return}
        let cap=clamp(height*0.092,0.47,1.35)
        let head=q-V3(0,0.97+cap,0)
        let wing=min(max(0.5,pier.half*0.72),height*0.85)
        let base=xyz(q.plane,ground-1.1)
        let stem=head-V3(0,min(max(0.18,height*0.215),4.35),0)
        let s=V2(r*2,r*2.42)
        civilBeam(base,stem,s.x*1.14,s.y*1.08,0x999992,axis:normal,end:s,cap:false)
        if height>4 {
            let shoe=xyz(q.plane,ground+0.22)
            civilBeam(base,shoe,s.x*1.28,s.y*1.31,0x797971,axis:normal)
        }
        let headCenter=xyz(center.plane,head.y)
        civilBeam(stem,headCenter,s.x,s.y,0xaaaaa1,axis:normal,end:V2(min(wing*1.64,s.x*4.2),s.y*1.08),cap:false)
        let top=headCenter+V3(0,cap*0.5,0)
        let bar=xyz(normal*wing,0)
        civilBeam(top-bar,top+bar,s.y*1.21,cap,0xb4b4aa,topColor:0xbebeb6)
        for point in pier.shoulders ?? [] {
            let arm=unit(point.plane-center.plane)
            let root=top+xyz(arm*min(wing*0.48,3.8),-0.21)
            let bearing=point-V3(0,1.51,0)
            civilBeam(root,bearing+xyz(arm*1.22,0),s.y*1.18,cap+0.52,0xa9aba3,
                      end:V2(s.y*0.93,0.84),topColor:0xb6b6ab)
            civilBeam(bearing,point-V3(0,0.84,0),1.36,s.y*0.78,0x505659,axis:normal)
        }
        if !reduced && height>3 {
            let n=clamp(Int(ceil(wing/3)),2,6)
            for i in 0..<n {
                let contact=top+bar*(1.83*Float(i)/Float(n-1)-0.915)+V3(0,cap*0.5,0)
                civilBeam(contact,contact+V3(0,0.42,0),min(1.35,wing*0.5),s.y*0.81,0x45484a,axis:normal)
            }
        }
    }
}
extension Network {
    /// At the last bearing before the deck a full separate column can foul
    /// the running surface below. Seat the ramp on the nearest shared bent.
    mutating func supportMerge(_ at:V3,_ link:StackRamp,_ branch:[V3])->Bool {
        let rule=Chainage(branch)
        var choice:(index:Int,contact:V3,cost:Float)?
        for i in piers.indices where piers[i].road==link.upper && !piers[i].mainTower {
            let pier=piers[i],top=pier.deckCenter ?? pier.top
            let longitudinal=abs(dot(at.plane-top.plane,pier.axis))
            if longitudinal>20.5 || distance_squared(top.plane,at.plane)>43*43 {continue}
            let m=rule.closest(top.plane)
            let point=rule.point(m)
            let radius=distance(top.plane,point.plane)
            let h=top.y-point.y
            if h>2.6 || h < -0.25 || radius>pier.half+6.8 || abs(dot(rule.tangent(m),pier.axis))<0.928 {continue}
            let score=longitudinal+max(0,h)*3
            if score<(choice?.cost ?? 1e6) {choice=(i,point,score)}
        }
        guard let choice else{return false}
        var seats=piers[choice.index].shoulders ?? []
        if !seats.contains(where:{distance_squared($0,choice.contact)<0.15}) {seats.append(choice.contact)}
        piers[choice.index].shoulders=seats
        return true
    }
}
