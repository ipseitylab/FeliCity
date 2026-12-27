import Foundation
import simd

extension Exterior {
    mutating func campusModel(_ unit:CampusUnit) {
        switch unit {
        case .outpatientHall,.specialistClinic,.bedTower,.urgentCentre:
            medicalCentre()
            let z=d*0.593
            let text=unit == .bedTower ? "INPATIENT":spec.sign ?? "CLINIC"
            let ink:SignPaint=unit == .urgentCentre ? .vermilion:.jade
            let center = -w*0.14
            let label=Float(text.count)*0.779+1.5
            tier=1
            block(center,z,5.38,label,0.34,1.4,ink.face)
            block(center,z-0.46,5.3,label,0.76,1.23,Finish.alloy)
            notice(text,at:[center,4.68,z+0.19],height:0.778,paint:ink)
        case .rectorate,.facultyBlock,.residenceHall:
            terracedBlock()
            let text=unit == .rectorate ? "UNIVERSITY":unit == .residenceHall ? "RESIDENCE":spec.sign ?? "SCIENCES"
            block(0,d*0.644,4.66,Float(text.count)*0.541+0.97,0.29,1.04,SignPaint.marine.face)
            notice(text,at:[0,4.14,d*0.644+0.172],height:0.534,paint:.marine)
        case .labSchool,.diagnosticLab,.workshopHall,.artsStudio:
            teachingWing(unit)
        case .schoolGym:gymnasium()
        case .varsityGround:athleticPark()
        case .passengerTerminal,.departurePier:airTerminal(unit.concourse)
        case .hubTerminal,.hubGallery:longTerminal(unit.concourse)
        case .cargoTerminal,.hangarBay:aircraftShed(unit == .cargoTerminal)
        case .airControl:controlTower()
        case .railLink:
            metroHall(multi:true)
        default:break
        }
        tier=0
    }
    private mutating func teachingWing(_ unit:CampusUnit) {
        let studio=unit == .artsStudio
        let technical=unit == .workshopHall || unit == .diagnosticLab
        let panel=technical ? Finish.pearl:studio ? Finish.brass:Finish.cedar
        let glaze=technical || studio ? Finish.curtain:Finish.jade
        let levels=spec.floors,height=Float(levels)*3.88+0.43
        let anchor=V2(-w*0.18,-d*0.343)
        let main=Loop(anchor,[w*0.717,d*0.456],studio ? 5.18:1.64,rotation:studio ? 0.153:0,segments:7)
        let classroom=Loop([w*0.55,-d*0.112],[w*0.292,d*0.675],1.18,rotation:studio ? -0.247:0)
        let low=Loop([w*0.09,d*0.18],[w*0.56,d*0.28],1.51)
        let classHeight=height+(technical ? 2.63:studio ? 4.45:-1.078)
        for (i,plan) in [main,classroom].enumerated() {
            let top=i==0 ? height:classHeight
            tier=0
            volume(plan,0,top,glaze,roof:Finish.roof)
            let crown=plan.scaled(1.041)
            volume(crown,top-0.39,top+0.08,Finish.ceramic,roof:Finish.roof,bottom:Finish.cedar)
            frame(crown,crown.scaled(0.971),top+0.07,top+0.53,panel,top:Finish.alloy)
            fins(plan,from:0.07,to:top-0.22,spacing:technical ? 1.14:1.96,width:0.157,depth:0.53,material:panel,slant:studio ? 0.49:0)
            tier=1
            for n in 1..<levels {
                let y=Float(n)*top/Float(levels)
                frame(crown,plan.scaled(0.994),y-0.28,y+0.083,Finish.white,top:Finish.alloy,bottom:Finish.cedar)
                volume(plan.scaled(1.009),y+0.057,y+0.58,panel)
            }
            if i==0 {
                panels(anchor,top+0.089,max(2,Int(w*0.456)),rows:technical ? 2:3)
                for s:Float in [-1,1] {chiller(anchor.x+w*0.55*s,anchor.y,top+0.08)}
            }else {
                let vec=V2(w*0.55,-d*0.112)
                lantern(vec,top+0.08,top+1.33,[w*0.126,d*0.34],0.49)
            }
        }
        tier=0
        volume(low,0,4.36,Finish.glass,roof:Finish.planted)
        colonnade(low.scaled(1.063),4.45,4.51)
        frame(low.scaled(1.135),low,4.02,4.46,Finish.concrete,top:Finish.pale,bottom:Finish.timber)
        let z=d*0.46
        door(-0.4,z,4.35)
        awning(-0.4,z,3.83,min(14.2,w*0.62),2.37,panel)
        slab(0,z+(d-z)*0.5,0.084,8.46,d-z,Finish.tile)
        let text=technical ? (unit == .diagnosticLab ? "LABORATORY":"WORKSHOP"):spec.sign ?? "ARTS"
        block(-0.6,z+2.32,4.42,Float(text.count)*0.557+0.71,0.38,1.01,0x1a3d45)
        notice(text,at:[-0.6,3.915,z+2.536],height:0.53)
        let x=w*0.571
        tier=1
        for i in 0..<4 {
            let q=x+(Float(i)-1.5)*2.49
            let court=Loop([q,d*0.82],[1.21,1.71],1.06)
            volume(court,0.054,0.541,Finish.concrete,roof:Finish.planted)
            if i%2==0{tree(q,d*0.82,4.89,0.52)}
        }
        datum=max(height,classHeight)+0.59
        tier=0
    }
    private mutating func gymnasium(){
        let shape=Loop([0,-1.82],[w*0.877,d*0.694],3.48,segments:9)
        volume(shape,0,10.23,Finish.curtain,roof:Finish.roof)
        volume(shape.scaled(1.01),0,5.22,Finish.cedar)
        fins(shape.scaled(1.01),from:0.25,to:10.02,spacing:1.68,width:0.115,depth:0.66,material:Finish.ceramic)
        for i in -18..<18 {
            func section(_ j:Int)->(V3,V3) {
                let u=Float(j)/18,x=w*0.93*u
                let y=10.48+3.11*(1-u*u)
                return (V3(x,y,-d*0.87),V3(x,y,d*0.708))
            }
            let (a,b)=section(i),(c,e)=section(i+1)
            quad(a,b,e,c,i%9==0 ? Finish.skylight:Finish.pearl)
            quad(b,e,[e.x,10.02,e.z],[b.x,10.02,b.z],Finish.alloy)
            quad(a,c,[c.x,10.02,c.z],[a.x,10.02,a.z],Finish.alloy)
        }
        block(0,11.08,4.16,16,1.05,4.16,Finish.glass)
        door(0,11.62,5.8);awning(0,11.62,3.94,14.56,3.54,Finish.pearl)
        slab(0,15,0.078,15.89,7,Finish.tile)
        block(0,15.06,4.68,7.35,0.31,1.057,0x224148)
        notice("SPORT",at:[0,4.16,15.23],height:0.63)
        datum=13.88
    }
    private mutating func athleticPark(){
        let offset=V2(0,-1.03)
        let track=Loop(offset,[42,25.72],22.88,segments:18)
        let pitch=Loop(offset,[36.3,20.02],17.18,segments:18)
        volume(track,0.02,0.23,Finish.pale,roof:0xa14c3a)
        volume(pitch,0.21,0.26,Finish.concrete,roof:Finish.grass)
        for j in 1...5 {
            let radii=V2(42,25.72)-Float(j)*0.96
            let hoop=Loop(offset,radii,radii.y-2.84,segments:18)
            let inside=Loop(offset,radii-0.064,radii.y-2.904,segments:18)
            frame(hoop,inside,0.234,0.244,Finish.stripe,top:Finish.stripe)
        }
        for sign:Float in [-1,1] {
            slab(0,offset.y+sign*16.16,0.295,51.2,0.096,Finish.stripe)
            slab(sign*25.6,offset.y,0.295,0.096,32.34,Finish.stripe)
            for z:Float in [-1,1] {
                slab(sign*21.9,offset.y+z*8.25,0.294,7.4,0.106,Finish.stripe)
                post(sign*25.6,offset.y+z*2.84,0.29,2.47,0.069,Finish.white)
            }
            block(sign*25.6,offset.y,2.55,0.162,5.86,0.14,Finish.white)
            slab(sign*18.2,offset.y,0.297,0.107,16.5,Finish.stripe)
            for j in 0..<10 {
                let y=Float(j)*0.537+0.87
                let z=offset.y+sign*(26.28+Float(j)*0.793)
                block(0,z,y,47.25,0.81,y,Finish.pale,top:Finish.concrete)
                tier=1
                for k in -3...3 {
                    block(Float(k)*6.62,z,y+0.24,5.89,0.5,0.228,(j+k+3)%4==0 ? 0x6394a3:0x245570)
                }
                tier=0
            }
            for x:Float in [-21,-14,-7,0,7,14,21] {
                let root=V3(x,0.03,offset.y+sign*33.84)
                let v=root+V3(0,9.18,-sign*1.2)
                tube(root,v,0.19,0.15,Finish.white)
                tube(lerp(root,v,0.78),v-V3(0,0,sign*5.91),0.109,0.103,Finish.white)
            }
            block(0,offset.y+sign*30.68,9.53,49.7,8.23,0.28,Finish.pearl,top:Finish.skylight,soffit:true)
            for k:Float in [-1,1] {
                let x=34.3*k,z=offset.y+sign*21
                post(x,z,0,14.31,0.143,Finish.steel)
                block(x,z,14.85,3.12,0.47,1.83,Finish.graphite)
                for j in 0..<4 {block(x+Float(j)*0.72-1.08,z-sign*0.25,14.67,0.58,0.16,1.45,Finish.beacon)}
                glow(x,z-sign*1.28,14.09)
            }
        }
        slab(0,offset.y,0.293,0.12,32.34,Finish.stripe)
        ring(0,offset.y,0.295,4.52,0.124,Finish.stripe)
        datum=9.54
    }
}
