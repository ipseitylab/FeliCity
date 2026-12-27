import Foundation
import simd
import FelicityContracts

extension Lot {
    var hazardLoad:Float {
        switch kind {
        case .works,.warehouse,.garbage,.postHub:2.25
        case .power,.heating,.servicePoint,.maintenance:1.61
        case .retail,.department,.leisure:1.14
        case .waterworks,.treatment,.park,.forestWatch:0.24
        default:1
        }
    }
    func ignitionChance(risk:Float,coverage:Float)->Float {
        let load=clamp(Float(residents+workers)/352,0,1)
        let hazard=hazardLoad*(0.83+load*0.34+max(0,1-reliability)*0.38)
        let response=clamp(1-coverage*0.67,0.3,1)
        return (0.000056+0.000184*risk)*hazard*response
    }
    mutating func indicateHeat(_ heat:Float) {
        if desk.fire==heat{return}
        if serviceRecord==nil {serviceRecord=Doorstep()}
        serviceRecord?.fire=heat
    }
}

extension Town {
    @discardableResult
    mutating func structureFire(at i:Int,heat:Float=0.29)->Int? {
        guard lots.indices.contains(i),lots[i].inService else{return nil}
        if environment.fires==nil {environment.fires=Fireground()}
        guard let id=environment.fires?.ignite(lots[i],hour:hour,heat:heat) else{return nil}
        lots[i].indicateHeat(clamp(heat,0,1))
        return id
    }
    /// The civic calendar is compressed. A front advances at each city
    /// hour. Suppression also samples the road simulation during dwell.
    mutating func advanceFires(on land:Land)->Bool {
        let env=environment
        let risk=env.fireRisk
        let index=Int(env.climateSeed ?? 0) &+ hour &* 99371
        if risk>0.51 && hour%6==2 && land.region.sheet.manifest.canopy>0.17 &&
            hashF(index &+ 12)<0.024*risk*risk && env.fires?.active ?? 0<9 {
            let candidates=lots.isEmpty ? land.region.sheet.manifest.start:lots[(index & Int.max)%lots.count].center
            let point=candidates+V2(hashF(index &+ 5004)-0.5,hashF(index &+ 814)-0.5)*1130
            if land.h(point)>0.6 && land.fluid(point).x<0.1 && noise(point/106)>0.45 &&
                !lots.contains(where:{distance_squared(point,$0.center)<676}) {
                let watched=lots.contains(where:{$0.kind == .forestWatch && $0.inService && distance_squared(point,$0.center)<1250*1250})
                if !watched || hashF(index &+ 493)<0.19 {
                    environment.startWildfire(point,radius:watched ? 28:67,hour:hour)
                }
            }
        }
        guard var field=environment.fires,!field.sites.isEmpty else{return false}
        let warming=smooth((env.temperature+4)/21)
        let regen=(0.18+0.82*warming)*(0.52+0.85*env.damp)*(1-0.55*env.snow)
        let active=field.active>0
        let wind=env.wind*min(1,env.velocity/16)
        let wet=env.actualRain*0.17+env.newSnow*0.108
        var idToLot=[Int:Int](),usuallyDry=[V2]()
        if active {
            idToLot.reserveCapacity(lots.count)
            for j in lots.indices {idToLot[lots[j].id]=j}
        }
        var exposed=[Int](),changed=false
        let now=hour
        for j in field.sites.indices {
            var s=field.sites[j]
            if !s.burning {
                let span:Float=s.forest ? 1160+1360*s.peak:320+772*s.peak
                field.sites[j].recovery=min(1,s.recovery+regen/span)
                continue
            }
            let i=idToLot[s.lot]
            if !s.forest && (i==nil || lots[i!].damaged || distance_squared(lots[i!].center,s.point)>0.25) {
                s.finish(hour:now);field.sites[j]=s
                if let i {lots[i].indicateHeat(0)}
                continue
            }
            let load=i.map{lots[$0].hazardLoad} ?? 1
            let air:Float=0.43+0.52*s.heat+0.48*risk+0.32*length(wind)
            let growth=(s.forest ? 0.0178:0.0114)*air*sqrt(load)*s.fuel
            let rain=s.forest ? wet+env.snow*0.035:wet*0.126
            s.fuel=max(0,s.fuel-s.heat*(s.forest ? 0.032:0.022))
            s.heat=clamp(s.heat+growth-rain-s.moisture*0.028-(s.fuel<0.1 ? 0.057:0),0,1)
            s.peak=max(s.peak,s.heat)
            s.moisture*=0.91
            if s.heat<0.037 {
                s.finish(hour:now);field.resolved+=1
            }else if s.forest {
                let scale=0.51+0.89*risk
                s.radius=min(218,s.radius+scale*s.heat*(0.9+length(wind))*s.fuel)
                if (now+s.id)%8==0 && risk>0.47 && s.heat>0.57 && s.fuel>0.24 &&
                    hashF(index &+ j)<risk*0.48 {
                    let drift=wind+V2(hashF(index &+ j*31)-0.5,hashF(index &+ j*47)-0.5)
                    let to=s.point+drift*(s.radius+19)
                    if land.h(to)>0.4 && land.fluid(to).x<0.08 &&
                        !field.sites.contains(where:{distance(to,$0.point)<$0.radius*0.87}) {
                        usuallyDry.append(to)
                    }
                }
            }else if let i,s.heat>=0.995 {
                lots[i].damaged=true
                protectFrontage(lots[i],until:now+3)
                s.failed=true;s.finish(hour:now)
                field.losses+=1;changed=true
            }
            if let i {lots[i].indicateHeat(s.heat)}
            if s.burning && (s.forest || s.heat>0.54) && (now+s.id)%3==0 {
                let reach=s.radius+(s.forest ? 13:15)
                for k in lots.indices where lots[k].inService && lots[k].id != s.lot && lots[k].desk.fire==0 {
                    let offset=lots[k].center-s.point
                    let limit=reach+length(lots[k].footprint)*0.25
                    if length_squared(offset)>limit*limit {continue}
                    let dir=dot(wind,offset)/max(1,length(offset))
                    let hit=smooth((1-length(offset)/limit)*1.86)
                    let chance=hit*s.heat*(0.082+0.28*risk)*(1+dir*0.82)
                    if hashF(index &+ k*6151 &+ j*193)<chance {exposed.append(k)}
                }
            }
            field.sites[j]=s
        }
        field.sites.removeAll{$0.recovery>=1}
        for p in usuallyDry.prefix(6){field.ignite(p,radius:13,heat:0.28,hour:now)}
        for i in exposed.prefix(24) where lots[i].desk.fire<=0 {
            if field.ignite(lots[i],hour:now,heat:0.26) != nil {lots[i].indicateHeat(0.26)}
        }
        environment.fires=field
        return changed
    }
}
