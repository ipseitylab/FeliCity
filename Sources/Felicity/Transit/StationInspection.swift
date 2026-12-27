import Foundation
import MetalKit
import simd
import FelicityContracts

enum StationInspection {
    /// Synthetic survey for renderer and persistence regression. The designer
    /// uses the same terrain, road, proximity and budget checks as the player.
    static func junction()throws->City {
        var c=try City.start(sample:false)
        c.town=Town(sandbox:true);c.town.hour=9;c.town.nameKey="hubDemo"
        c.town.environment.solarClock=false
        Land.box([-1000,-460],[1000,540],18){i,p in
            let t=smooth((max(abs(p.y-40)-422,abs(p.x)-915)+28)/83)
            c.land.bed[i]=mixF(5.9+0.09*sin(p.x/24)+0.07*cos(p.y/28),c.land.bed[i],t)
            c.land.water[i].x=max(0,-c.land.bed[i])
        }
        var avenue=Section.preset(.avenue)
        avenue.trees=false;avenue.lamps=true
        try c.plan.make(.straight,[[-830,0],[830,0]],avenue,c.land)
        var section=Section.preset(.street)
        section.trees=true;section.lamps=true
        for x:Float in [-349,-144,144,349] {
            try c.plan.make(.straight,[[x,-377],[x,408]],section,c.land)
        }
        try c.plan.make(.straight,[[-693,-38],[693,-38]],section,c.land)
        try c.plan.make(.straight,[[-680,136],[680,136]],section,c.land)
        let net=try Network(c.plan,land:c.land)
        let hub=V2(0,36)
        for (slot,d) in [V2(1,0),V2(0,1),unit(V2(1,1))].enumerated(){
            let existing=c.town.rapid.connection(at:hub,level:.subsurface,hsr:false)
            let marks=[RailAnchor(point:hub-d*349,tier:.subsurface,design:.glassHall),
                       RailAnchor(point:hub,tier:.subsurface,design:.tripleDeck,station:existing?.id),
                       RailAnchor(point:hub+d*349,tier:.subsurface,design:.glassHall)]
            let plan=try TrackEngineer(land:c.land,lines:c.town.rapid,network:net).design(marks)
            try c.town.openRail(plan,title:["Jade","Amber","Azure"][slot],color:[0x1ca891,0xe38130,0x2382c0][slot])
        }
        let fast=[-720,0,720].map{RailAnchor(point:[Float($0),-85],tier:.viaduct,design:.highSpeedHall)}
        let alignment=try TrackEngineer(land:c.land,lines:c.town.rapid,network:net,maxSpeed:300).design(fast)
        let plan=try c.withTerminalAccess(alignment,net:net)
        c.plan=try c.installing(plan.accessRoads)
        try c.town.openRail(plan,title:"Aurora",color:0x1c6587,fleet:4)
        c.town.prepareTransit()
        c.rig.camera=Camera(focus:xyz([0,-24],11),yaw:0.48,pitch:0.65,range:246)
        c.rig.marks=[c.rig.camera,
                     Camera(focus:[0,10,36],yaw:0.64,pitch:0.45,range:61),
                     Camera(focus:[0,24,-85],yaw:0.58,pitch:0.51,range:212),
                     Camera(focus:[106,23,-85],yaw:1.08,pitch:0.18,range:56)]
        return c
    }
    @MainActor static func run(_ device:MTLDevice,args:[String])throws {
        let lens=try FieldCamera(device,args)
        let city=try junction()
        let path=lens.root.appendingPathComponent("Confluence.fel")
        try WorldFile.write(city,to:path)
        var c=try WorldFile.read(path)
        let w=try BuiltWorld(c),rail=c.town.rapid
        guard let hall=rail.stations.values.first(where:{$0.stationHouse==$0.id}),
              let single=rail.stations[1],let high=c.town.lines.last,let route=high.route,
              let terminal=rail.stations[route.stops[1]],let time=high.dispatches else{throw Violation("badMetro")}
        print("\(rail.stations.count) pairs · \(rail.tracks.count) alignments · \(rail.platforms(in:hall).count) levels · \(high.body.rawValue) · \(time.interval) s")
        let offset=Double(high.phase(time,back:false))
        c.traffic.exactClock=Double(time.arrivals[1])+13+offset+Double(time.active*time.interval)
        try lens.take("confluence",c,w,c.rig.camera)
        func pose(_ s:RailStation,_ angle:Float,_ pitch:Float,_ r:Float,_ dh:Float)->Camera{
            let k=s.mainAxis
            let yaw=angle+atan2(k.y,k.x)
            let y=s.design.metro ? w.geometry.floor.height(s.home):s.center.y
            return Camera(focus:xyz(s.home,y+dh),yaw:yaw,pitch:pitch,range:r)
        }
        try lens.take("atrium",c,w,pose(hall,0.64,0.45,61,4.2))
        try lens.take("portico",c,w,pose(hall,-0.33,0.184,41,3.2))
        try lens.take("gate",c,w,pose(single,0.52,0.36,34,2.8))
        try lens.take("terminal",c,w,pose(terminal,0.58,0.51,212,5.1))
        try lens.take("express",c,w,pose(terminal,-1.06,0.252,177,5.3))
        try lens.take("forecourt",c,w,pose(terminal,0.12,0.14,109,5.4))
        var transfer=pose(terminal,-0.42,0.19,47,5.4-terminal.tier.altitude)
        transfer.focus+=xyz(terminal.mainAxis*41+perp(terminal.mainAxis)*24,0)
        try lens.take("metro-transfer",c,w,transfer)
        var night=c
        night.town.environment.solarClock=true;night.town.hour=22
        try lens.take("last-train",night,w,pose(terminal,0.64,0.55,210,5))
        try lens.take("metro-night",night,w,pose(hall,-0.41,0.29,54,4.87))
        let x=terminal.center+xyz(terminal.tangent*95,3.6)
        try lens.take("platform",c,w,Camera(focus:x,yaw:1.08,pitch:0.1,range:29))
    }
}
