import Foundation
import Metal
import simd
import FelicityContracts

/// A fully connected editor fixture with one runway across several map
/// pages. Stand depth, terrain, service roads and tie-ins use editor rules.
enum AviationInspection {
    static let equipment:[Airliner]=[.coastalJet,.oceanJet,.doubleDeckJet,.pacificCargo,.continentalCargo]
    static func build()throws->City {
        var c=try CampusInspection.build(stations:[.urbanNR,.municipalWiFi,.packetUMTS,.voiceGSM,.satelliteEarth,.urbanNR])
        c.town.displayName=nil;c.town.nameKey="skyportName"
        let area=Boundary(ring:[[-1910,-947],[1910,-947],[1910,-440],[-1910,-440]])
        c.town.campuses?[2].area=area
        Land.box([-1024,-1024],[1024,-578],16){i,p in
            let w=1-smooth((p.y+633)/52)
            c.land.bed[i]=mixF(c.land.bed[i],6,w)
            c.land.water[i].x=max(0,-c.land.bed[i])
        }
        var fill=RoadGrading()
        fill.add([-1860,6,-771],[1860,6,-771],radius:261,shoulder:465,keepWet:false)
        c.land.region=fill.compile(c.land)
        let net=try Network(c.plan,land:c.land)
        var a=Airfield()
        let lines:[(AirsideKind,V2,V2)]=[
            (.runwayStrip,[-1800,-818],[1800,-818]),
            (.taxiStrip,[-1750,-686],[-1750,-818]),(.taxiStrip,[-1750,-686],[0,-686]),
            (.taxiStrip,[0,-686],[1750,-686]),(.taxiStrip,[1750,-686],[1750,-818]),
            (.contactStand,[-440,-686],[-440,-587]),(.wideStand,[-318,-686],[-318,-587]),
            (.wideStand,[-204,-686],[-204,-587]),(.heavyStand,[124,-686],[124,-584]),
            (.heavyStand,[241,-686],[241,-584])]
        for (kind,start,end) in lines {
            try a.pave(a.design(kind,from:start,to:end,in:area,land:c.land,net:net,lots:c.town.lots,rail:c.town.rapid))
        }
        for (i,model) in equipment.enumerated() {
            try a.createRoute(model,localName:["FL 315","FL 211","FL 865","FE 502","FE 791"][i],corridor:model.cargo ? 2:nil)
            a.carriers[i].fleet=1
            a.carriers[i].sector=[1320,7210,9340,6790,5430][i]
        }
        let lots=c.town.members(c.town.estates[2].id)
        a.tower=true;a.hangar=true
        a.passenger=lots.first{$0.wing?.unit == .passengerTerminal}?.id
        a.cargo=lots.first{$0.wing?.unit == .cargoTerminal}?.id
        guard a.ready,a.board.count==5,a.carriers.allSatisfy({a.issue($0)==nil}) else{throw Violation("invalid fixture gates")}
        c.town.campuses?[2].flights=a
        try c.town.validateCampuses()
        c.rig.camera=Camera(focus:[-216,11,-640],yaw:-0.67,pitch:0.45,range:211)
        return c
    }
    static func saveExample(_ initial:City,to directory:URL)throws {
        var demo=initial
        try CampusInspection.advance(&demo,hours:33)
        demo.town.environment.solarClock=true
        demo.town.environment.lockedWeather=nil
        let sites=demo.town.lots.filter{$0.kind == .telecom}
        guard Set(sites.map{$0.engineer.phone})==Set(ExchangeNode.stations),
              let tower=sites.first(where:{$0.engineer.phone == .satelliteEarth}),
              let hub=demo.town.estates[2].flights,hub.movements>0 else{throw Violation("skyportDemo")}
        let airport=Camera(focus:[-248,16,-619],yaw:-0.52,pitch:0.427,range:337)
        let cargo=Camera(focus:[173,14,-617],yaw:0.44,pitch:0.45,range:211)
        let runway=Camera(focus:[-118,12,-814],yaw:-1.34,pitch:0.28,range:422)
        let mast=Camera(focus:xyz(tower.center,demo.land.h(tower.center)+6),yaw:1.53,pitch:0.47,range:64)
        let city=Camera(focus:[-65,15,94],yaw:0.36,pitch:0.88,range:1188)
        demo.rig.marks=[airport,demo.rig.camera,cargo,runway,mast,city]+Array(demo.rig.marks.prefix(3))
        demo.rig.camera=airport
        let file=directory.appendingPathComponent("Skyport.fel")
        try WorldFile.write(demo,to:file)
        var restored=try WorldFile.read(file)
        let graph=StreetGraph(restored.plan,try Network(restored.plan,land:restored.land))
        guard restored.town.campuses==demo.town.campuses,restored.reconcilePeople(graph),restored.people.validReservations else{throw Violation("badFile")}
        print("Skyport",demo.people.count,"residents",sites.count,"transmitters",hub.carriers.count,"airlines",hub.movements,"movements",hub.aircraft.count,"in flight")
    }
    @MainActor static func run(_ device:MTLDevice,args:[String])throws {
        let lens=try FieldCamera(device,args)
        let c=try build()
        if lens.keys.isEmpty || lens.keys.contains("archive-only") {
            try saveExample(c,to:lens.root)
            if lens.keys.contains("archive-only"){return}
        }
        let w=try BuiltWorld(c)
        let hub=c.town.estates[2].flights!
        try lens.take("terminal",c,w,c.rig.camera)
        try lens.take("apron",c,w,Camera(focus:[-106,15,-648],yaw:0.13,pitch:0.87,range:671))
        for (i,line) in hub.carriers.enumerated() {
            let station=hub.stands[i],p=lerp(station.a,station.b,0.5),shape=TransportShape(line.type)
            let frame=p+[0,shape.axis,0]
            let name=line.type.model.rawValue
            let label=String(describing:line.type.model)
            print("Stand",station.id,name,label,"span",line.type.spec.span,"strip",hub.longest)
            try lens.take(label,c,w,Camera(focus:frame,yaw:0.747,pitch:0.44,range:line.type.length*1.08))
            try lens.take(label+"-front",c,w,Camera(focus:frame+[0,0,line.type.length*0.388],yaw:-0.37,pitch:0.147,range:line.type.length*0.26))
            guard let route=hub.board.first(where:{$0.stand==station.id}),hub.fits(line.type,route),
                  let f=Sortie.depart(line,on:route,now:0) else{throw Violation("taxi route")}
            var moving=c
            moving.town.campuses?[2].flights?.aircraft=[f]
            for (stage,height) in [("rotate",Float(0.1)),("climb",Float(22)),("approach",Float(12))] {
                let first=f.times.count-88
                let index=f.points.indices.first{$0>=first && f.points[$0].y>f.ground.end.y+height} ?? first
                let t=stage=="approach" ? f.length-f.times[index]:f.times[index]
                moving.traffic.exactClock=Double(t)
                guard let pose=f.position(at:Double(t)) else{throw Violation("no flight")}
                let angle=atan2(-pose.dir.x,pose.dir.y)+0.96
                try lens.take(label+"-"+stage,moving,w,Camera(focus:pose.origin+[0,shape.axis,0],yaw:angle,pitch:0.14,range:line.type.length*0.99))
            }
        }
    }
}
