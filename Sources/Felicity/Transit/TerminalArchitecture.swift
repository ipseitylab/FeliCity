import Foundation
import simd

enum RailEnvelope:Hashable,Sendable {
    case entrance,pavilion,atrium,express(raised:Bool,metro:Bool)
    var regional:Bool {if case .express=self {return true};return false}
}
extension Geometry {
    /// Station instances are part of the immutable foundation, so a local
    /// roadway edit reuses the same packets and does not append a second hall.
    mutating func stationGround(_ city:City,_ footprint:inout Set<Int>) {
        guard let rail=city.town.metro else{return}
        let land=city.land
        let metroHalls=rail.metroHalls
        for s in rail.stations.values.sorted(by:{$0.id<$1.id}) where s.servesHouse {
            let lot=s.plot
            let form:RailEnvelope
            switch s.design {
            case .tripleDeck:form = .atrium
            case .glassHall:form = .pavilion
            case .highSpeedHall:form = .express(raised:s.tier == .viaduct,metro:metroHalls.contains(s.concourse))
            default:
                var spec=BuildingForm(BuildingAsset(.station,.local))
                spec.terminus = .entrance
                let model=cityMesh.library.model(spec)
                for p in s.access {
                    Land.box(p,p,6){i,_ in footprint.insert(i)}
                    let instance=LibrarySite(at:xyz(p,land.h(p)),axis: -perp(s.tangent),height:model.height,spans:model.spans)
                    cityMesh.library.place(instance)
                    for lamp in model.lamps {lamps.append(instance.world(lamp))}
                }
                continue
            }
            let h=form.regional ? s.center.y-s.tier.altitude:land.h(s.home)
            let r=length(lot.half)+7
            func elevation(_ p:V2,_ v:Float)->Float {mixF(h,v,smooth(lot.distanceToBoundary(p)/6))}
            floor.region.edit(lot.center,lot.center,r,core:land.bed){p,v in elevation(p,v)}
            Land.box(lot.center,lot.center,r){i,p in
                if lot.contains(p,extra:2.35){footprint.insert(i)}
                floor[i]=elevation(p,floor[i])
            }
            cache.estates.add(BuiltPlot(outline:lot,lot:-s.id,front:0,base:h+0.13))
            var spec=BuildingForm(BuildingAsset(.station,.regional))
            spec.terminus=form
            let model=cityMesh.library.model(spec)
            let base=xyz(s.home,form.regional ? s.center.y:h+0.07)
            let instance=LibrarySite(at:base,axis:s.mainAxis,height:form.regional ? -124:model.height,spans:model.spans)
            cityMesh.library.place(instance)
            for t in model.trees {forest.append(V4(instance.world(t.xyz3),t.w))}
            for p in model.lamps {lamps.append(instance.world(p))}
        }
        for line in rail.tracks.values where rail.stations[line.a]?.tier.underground==false || rail.stations[line.b]?.tier.underground==false {
            for p in line.path where land.h(p.plane)<p.y+1 {
                Land.box(p.plane,p.plane,9){i,_ in footprint.insert(i)}
            }
        }
        for yard in rail.yards.values where rail.stations[yard.platform]?.tier.underground==false {
            Land.box(yard.yard.plane,yard.yard.plane,35){i,_ in footprint.insert(i)}
        }
    }
}
extension Exterior {
    mutating func terminal(_ model:RailEnvelope) {
        switch model {
        case let .express(raised,metro):
            half=PlatformType.highSpeedHall.footprint/2
            intercityHall(raised:raised,metro:metro)
        case .entrance:
            let size=PlatformType.island.footprint
            half=[size.y/2,size.x/2]
            subwayStair()
        case .atrium,.pavilion:
            half=(model == .atrium ? PlatformType.tripleDeck:.glassHall).footprint/2
            metroHall(multi:model == .atrium)
        }
    }
    /// A folded wing identifies the metro without using any city's logo.
    mutating func metroMark(_ x:Float,_ z:Float,_ y:Float,_ scale:Float) {
        let save=tier;tier=1
        let p=V3(x,y,z)
        block(x,z-0.082,y+0.60*scale,scale*1.21,0.16,scale*1.2,0x106364)
        let points:[V2]=[[-0.39,-0.33],[-0.39,0.27],[0,-0.09],[0.39,0.27],[0.39,-0.33]]
        for (a,b) in zip(points,points.dropFirst()){
            let delta=perp(unit(b-a))*scale*0.061
            let u=p+V3(a.x,a.y,0)*scale,v=p+V3(b.x,b.y,0)*scale
            let q=V3(delta.x,delta.y,0.012)
            quad(u+q,v+q,v-q+V3(0,0,0.024),u-q+V3(0,0,0.024),Finish.beacon)
        }
        tier=save
    }
    mutating func metroHall(multi:Bool) {
        let regional=spec.module == .railLink || (spec.terminus==nil && edition == .regional)
        let front=d*0.28
        let eave:Float=multi ? 6.82:4.65
        if spec.terminus != nil {
            block(0,0,0.07,2*w,2*d,1.25,Finish.concrete,top:Finish.tile)
        }else{
            slab(0,0,0.07,2*w-0.16,2*d-0.16,Finish.tile)
        }
        passengerShell(air:false,large:multi,front:front,back: -d*0.68,radius:w-0.42,eave:eave)
        let depth=min(3.15,d*0.38)
        let width=min(multi ? 13.65:6.52,w*0.86)
        if regional {
            for sign:Float in [-1,1] {
                passengerGate(sign<0 ? .metro:.express,x:sign*w*0.365,z:front,base:0.07,width:w*0.56,depth:depth)
            }
        }else{
            passengerGate(.metro,x:0,z:front,base:0.07,width:width,depth:depth)
        }
        tier=1
        let gates=multi ? 4:2
        for j in 0..<gates {
            let offset=Float(j)-Float(gates-1)*0.5
            let x=regional ? (j<2 ? -1:1)*w*0.365+(Float(j%2)-0.5)*(w*0.56-0.64)/2:offset*width/Float(gates)
            slab(x,(front+d)/2+0.24,0.094,0.32,d-front-0.55,0xd4b273)
            tier=2
            for k in -1...1 {slab(x+Float(k)*0.09,(front+d)/2+0.24,0.101,0.032,d-front-0.55,0xf2d694)}
            tier=1
        }
        if multi {
            metroMark(0,front+0.34,7.21,2.26)
            for (i,ink) in [0x0fa895,0xe38a31,0x2383ae].enumerated() {
                block((Float(i)-1)*2.08,front+0.22,5.92,1.97,0.16,0.22,ink)
            }
        }
        let signX=regional ? -w*0.69:width*0.59
        let signZ=d*0.81
        block(signX,signZ,3.78,1.15,0.43,3.71,Finish.graphite)
        metroMark(signX,signZ+0.34,3.3,0.98)
        tier=2
        notice("METRO",at:[signX,2.48,signZ+0.23],height:0.24)
        notice("A",at:[signX,1.81,signZ+0.23],height:0.58)
        for k in 0..<(multi ? 3:1) {
            let ink=[0x068977,0xd78925,0x297ead][k]
            block(signX,signZ+0.22,1.275-Float(k)*0.237,0.78,0.04,0.153,ink)
        }
        for side:Float in [-1,1] {
            let x=side*(w-1.43),z=d*0.75
            if let clear=spec.clearFront, x+1.15>clear.x,x-1.15<clear.y {continue}
            let bed=Loop([x,z],[0.94,d*0.21],0.79,segments:3)
            volume(bed,0.07,0.49,Finish.concrete,roof:Finish.planted)
            tree(x,z,multi ? 4.8:3.51,0.49)
            for k in -2...2 {
                block(x-side*0.99,z+Float(k)*0.29,0.535,0.48,0.25,0.092,Finish.cedar)
            }
        }
        tier=0
    }
}

extension Exterior {
    /// Roadside stairs stay within the original 4 m by 9.4 m reservation.
    private mutating func subwayStair() {
        block(0,0,0.09,3.74,9.31,0.67,Finish.concrete,top:Finish.tile)
        block(0,-1.56,0.103,3.16,5.73,0.01,Finish.graphite)
        block(0,-4.21,2.52,3.45,0.24,2.46,Finish.louvers)
        let drop=V3(0,0.18,0)
        for j in 0..<8 {
            func edge(_ i:Int)->V3 {
                let u=Float(i)/8
                return [1.94,2.61+1.68*(2*u-u*u),9.12*u-4.56]
            }
            let a=edge(j),b=edge(j+1),span=V3(3.88,0,0)
            tier=0
            quad(a-span,a,b,b-span,j==0 || j==7 ? Finish.pearl:Finish.skylight)
            if j==7 {quad(b-span,b,b-drop,b-span-drop,Finish.white)}
            if j==0 {quad(a,a-span,a-span-drop,a-drop,Finish.white)}
            for s:Float in [-1,1] {
                tier=0
                let offset=s<0 ? span:V3.zero
                quad(a-offset,b-offset,b-offset-drop,a-offset-drop,Finish.ceramic)
                let p=a-offset-xyz([s*0.26,0],0),q=b-offset-xyz([s*0.26,0],0)
                quad(p-drop,q-drop,[q.x,0.93,q.z],[p.x,0.93,p.z],Finish.guardGlass)
                tier=1
                if j%2==0 {block(p.x,p.z,p.y-0.12,0.086,0.117,p.y-1.01,Finish.alloy)}
            }
            beam(a+[0,0.026,0],a-span+[0,0.026,0],0.092,Finish.alloy,0.082)
        }
        tier=1
        for s:Float in [-1,1] {
            block(s*1.68,0,0.98,0.25,9.14,0.9,Finish.ceramic,top:Finish.steel)
            block(s*1.51,0,0.94,0.07,8.96,0.052,Finish.beacon)
        }
        block(0,3.97,4.12,3.62,0.28,0.75,SignPaint.jade.face)
        notice("METRO",at:[0,3.77,4.127],height:0.55,paint:.jade)
        metroMark(-1.28,4.28,3.76,0.54)
        tier=2
        for i in 0..<7 {
            let f=Float(i)
            block(0,1.42+f*0.371,0.121+f*0.026,2.82,0.37,0.12+f*0.026,Finish.slate,top:Finish.tile)
        }
        slab(0,4.29,0.112,2.86,0.32,0xe7bc51)
        glow(0,2.82,3.43)
        tier=0
    }
}
