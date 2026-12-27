import Foundation
import Metal
import simd
import FelicityContracts

enum BridgeInspection {
    static func approach()throws->City {
        var c=try HarborInspection.city(populate:false)
        var h=c.town.waterfront
        h.services=h.services.filter{$0.bay==3}
        var ship=h.services[0]
        ship.stage = .sailingOut;ship.apron=0;ship.distance=301
        ship.speed=10.3;ship.payload=6012;ship.loaded=6012;ship.deliveredHere=true
        h.services[0]=ship;c.town.harbor=h
        c.town.exchange.mined=ship.payload
        c.town.exchange.serial=2
        c.town.exchange.incoming=[Shipment(source:1,destination:0,amount:ship.payload,item:.electronics,due:20,serial:1,state:.held,created:0,port:c.town.gateways?.first?.id,
                                         sea:SeaNote(line:ship.id,stage:.outboundHull))]
        try c.town.validatePortLinks()
        return c
    }
    static func span(_ c:City,_ form:WaterStructure) throws->City {
        var after=c
        var deck=Section.preset(.freeway)
        deck.profile = .automatic;deck.lamps=true
        if form != .surveySpan {deck.water=WaterDesign(form,clearHeight:61)}
        try after.plan.make(.straight,[[1540,-1570],[1540,1570]],deck,c.land,waterTraffic:c.town.waterTraffic)
        let net=try Network(after.plan,land:after.land)
        try after.surveyPorts(net)
        return after
    }
    @MainActor static func run(_ device:MTLDevice,args:[String])throws {
        let lens=try FieldCamera(device,args,width:2400,height:1500)
        let initial=try approach()
        for form in [WaterStructure.tiedArch,.fanStayed,.wireSuspension,.surveySpan] {
            var c=try span(initial,form)
            let world=try BuiltWorld(c)
            guard let opening=c.plan.roads.last?.navigation?.first,
                  c.town.waterfront.services[0].course.passages.isEmpty,
                  c.town.waterfront.services[0].course.clearance>SeaHull.oceanCarrier.mast+0.72 else{throw Violation("waterwayHeight")}
            for _ in 0..<113 {c.town.sail(0.1,land:c.land,traffic:[])}
            let ship=c.town.waterfront.services[0]
            let focus=V3(1540,57,0)
            lens.revision &+= 1
            let name=form.rawValue
            print("Fixed \(form) • \(opening.width) m • fairway \(opening.clearWidth) m • measured gap \(ship.course.clearance) m • \(world.geometry.verts.count) vertices")
            try lens.take(name,c,world,Camera(focus:focus,yaw:-1.08,pitch:0.189,range:max(342,opening.width*1.02)))
            if form == .fanStayed {
                try lens.take("channel",c,world,Camera(focus:[1550,39,-25],yaw:-0.71,pitch:0.059,range:333),sun:3.88)
                try lens.take("riverDeck",c,world,Camera(focus:[1541,76,187],yaw:-0.08,pitch:0.124,range:147),sun:2.3)
            }
            for _ in 0..<321 {c.town.sail(0.1,land:c.land,traffic:[])}
            guard c.town.waterfront.services[0].position.x>1710,c.town.lift.isEmpty else{throw Violation("blocked")}
        }
    }
}
