import Foundation
import MetalKit
import simd
import FelicityContracts

@MainActor enum FireInspection {
    static func sample()throws->City {
        var c=try City.start(sample:false)
        c.town=Town(sandbox:true);c.town.hour=24*153+13;c.town.nameKey="fireExercise"
        c.town.environment.autoClimate=false;c.town.environment.wind=[0.89,0.456];c.town.environment.windspeed=3.1
        Land.box([-640,-230],[640,316],14){i,p in
            let fraction=smooth((max(abs(p.y-32)-196,abs(p.x)-537)+17)/74)
            c.land.bed[i]=mixF(6.46+0.19*cos(p.x/37)+0.18*sin(p.y/25),c.land.bed[i],fraction)
            c.land.water[i].x=max(0,-c.land.bed[i])
        }
        var avenue=Section.preset(.avenue)
        avenue.trees=false;avenue.lamps=true
        try c.plan.make(.straight,[[-495,0],[475,0]],avenue,c.land)
        let g=StreetGraph(c.plan,try Network(c.plan,land:c.land))
        // Keep the apron and the approach to the burning office clear.
        // The exercise continues to run as a neighbourhood after the truck
        // returns. Supply drinking water and electricity through the street.
        let sites:[(Use,BuildingEdition,Float,Float)]=[
            (.fireBase,.regional,-305,1),(.fire,.district,-211,1),(.office,.district,-112,1),
            (.apartment,.district,-58,1),(.retail,.district,31,1),(.hotel,.district,138,1),
            (.waterworks,.local,239,1),(.power,.local,379,1),(.park,.local,48,-1),
            (.clinic,.local,-28,-1),(.garbage,.local,309,-1),(.school,.local,136,-1)
        ]
        for (i,lot) in sites.enumerated() {
            let (use,level,x,side)=lot
            guard let k=g.closest([x,0]) else{throw Violation("badAddress")}
            let n=g.nodes[k]
            var l=BuildingAsset(use,level).makeLot(id:i+1,at:[x,side*32],axis:[-side,0],road:n.road,index:n.index,born:0)
            l.center.y=side*(avenue.half+0.5*l.footprint.y+2.6)
            l.quality=0.87;l.reliability=1;l.workers=l.jobs;l.residents=l.housing
            c.town.lots.append(l)
        }
        c.town.nextID=sites.count+1;c.town.reconcile()
        _=c.reconcilePeople(g)
        c.rig.camera=Camera(focus:[-173,11,30],yaw:2.63,pitch:0.42,range:209)
        return c
    }
    static func run(_ device:MTLDevice,args:[String])throws {
        let lens=try FieldCamera(device,args)
        let archiveOnly=lens.keys.contains("archive-only")
        var c=try sample()
        let w=try BuiltWorld(c)
        c.tick=3420
        let yard=Camera(focus:[-304,12,43],yaw:2.55,pitch:0.57,range:75)
        try lens.take("flight-line",c,w,yard)
        for (name,model) in [("pump",VehicleModel.fireTender),("ladder",.ladderTruck),("heli",.attackRotor),("drone",.waterDrone),("vtol",.suppressionLift)] {
            if !lens.keys.isEmpty && !lens.keys.contains(where:{$0.hasPrefix(name)}) && !(archiveOnly && name=="ladder") {continue}
            var exercise=c
            exercise.town.lots[model.aerial ? 1:0].reliability=0.01
            let k=model.aerial ? 0:1
            exercise.town.lots[k].fleet=FleetSelection(enabled:[model.aerial ? .rescueAirDuty:.fireDuty:[model]])
            let initial:Float=model.isDrone ? 0.29:0.584
            guard let id=exercise.town.structureFire(at:2,heat:initial) else{throw Violation("fireExercise")}
            var ledger=CivicJournal()
            try exercise.departments(w.streets,book:&ledger)
            exercise.deploy(w.streets)
            guard let truck=exercise.town.publicWorks?.operations.first(where:{$0.alarm==id && $0.vehicle==model})?.truck else{throw Violation("fireDispatch")}
            var frames=0
            for frame in 0..<3800 {
                exercise.tickTraffic(0.1,w.streets)
                exercise.tick+=UInt64(2+frame%2)
                guard let move=exercise.traffic.running.first(where:{$0.driver?.id==truck}) else{break}
                guard let dwell=move.driver?.dwell,dwell>0,let fire=exercise.town.environment.fires?.sites.first else{continue}
                let incident=IncidentScene(fire,w.geometry,exercise.town.lots[2])
                let seconds=Int(round((model.suppression.seconds-dwell)*10))
                let target=model.aerial ? incident.roof:incident.front
                let delta=target-move.position
                let pos=move.position+delta*0.46+V3(0,1,0)
                let range=max(25,length(delta)*1.68)
                let view=Camera(focus:pos,yaw:2.11,pitch:model.aerial ? 0.17:0.28,range:range)
                if seconds==3 || seconds==Int(model.suppression.seconds*(model.isLift ? 2.92:4.3)) || seconds==Int(model.suppression.seconds*7.6) {
                    let prefix=seconds==3 ? "-arrive":frames==1 ? "":"-late"
                    print("Response",name,seconds,move.position,incident.front,incident.roof,fire.heat)
                    try lens.take(name+prefix,exercise,w,view)
                    if prefix=="" {
                        let offset=model.isDrone ? V3(0,0,0):model.aerial ? V3(0,1,0):V3(0,2,0)
                        let near=Camera(focus:move.position+offset,yaw:2.63,pitch:0.23,range:model.isDrone ? 5.9:model.isRotor ? 19.1:14.1)
                        try lens.take(name+"-detail",exercise,w,near)
                        let far=Camera(focus:pos,yaw:2.63,pitch:0.41,range:range*2.17)
                        try lens.take(name+"-scene",exercise,w,far)
                        if name=="ladder" && (lens.keys.isEmpty || archiveOnly || lens.keys.contains("ladder-demo")) {
                            var demo=exercise
                            demo.rig.camera=far;demo.rig.marks=[far,view,near,yard,c.rig.camera]
                            demo.town.lots[0].reliability=1
                            let file=lens.root.appendingPathComponent("Turnout.fel")
                            try WorldFile.write(demo,to:file)
                            let loaded=try WorldFile.read(file)
                            guard loaded.traffic.running.first(where:{$0.driver?.id==truck})?.driver?.dwell==dwell,
                                  loaded.town.environment.fires?.sites.first?.heat==fire.heat else{throw Violation("badFile")}
                        }
                    }
                    frames+=1
                }
            }
            guard frames==3,!exercise.traffic.running.contains(where:{$0.driver?.id==truck}) else{throw Violation("fireReturn")}
        }
        let park=V2(112,126)
        let scene=Camera(focus:xyz(park,10),yaw:0.47,pitch:0.43,range:91)
        try lens.take("wood-before",c,w,scene)
        c.town.environment.fires=Fireground()
        c.town.environment.fires?.ignite(park,radius:39,heat:0.86,hour:c.town.hour)
        try lens.take("wood-burn",c,w,scene)
        c.town.environment.fires?.wet(1,dose:1,litres:1803,flying:true,hour:c.town.hour)
        let original=c.town.hour
        for _ in 0..<4800 {
            c.town.hour+=1
            _=c.town.advanceFires(on:c.land)
            switch c.town.hour-original {
            case 9:try lens.take("wood-char",c,w,scene)
            case 1500:try lens.take("wood-restore",c,w,scene)
            case 4799:try lens.take("wood-new",c,w,scene)
            default:break
            }
        }
    }
}
