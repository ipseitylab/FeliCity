import Foundation
import simd
import MetalKit
import FelicityContracts

enum CampusInspection {
    /// A sandbox fixture. All parts are purchased and connected through the
    /// normal editor services, then allowed to run on the full city clock.
    static func build(stations:[ExchangeNode]=[])throws->City {
        var c=try City.start(sample:false)
        c.town=Town(sandbox:true);c.town.displayName="Lakewood"
        c.town.environment.solarClock=false
        c.town.environment.lockedWeather = .sunshine
        Land.box([-1000,-955],[1000,810],12){i,p in
            let a=smooth((max(abs(p.x)-968,abs(p.y+63)-818))/62)
            let slope:Float=(p.y+450)*0.00052+0.037*sin(p.x/43)
            c.land.bed[i]=mixF(6+slope,c.land.bed[i],a)
            c.land.water[i].x=max(0,-c.land.bed[i])
        }
        var main=Section.preset(.avenue)
        main.trees=true;main.lamps=true
        var lane=Section.preset(.street)
        lane.trees=false;lane.lamps=true
        for y:Float in [0,270,449,610,-470,-127,-289] {
            try c.plan.make(.straight,[[-902,y],[886,y]],y==270 || y == -470 ? main:lane,c.land)
        }
        for x:Float in [-810,-80,531,808] {
            try c.plan.make(.straight,[[x,-470],[x,682]],lane,c.land)
        }
        try c.plan.make(.straight,[[-810,143],[531,143]],lane,c.land)
        try c.plan.make(.straight,[[-810,357],[808,357]],lane,c.land)
        try c.plan.make(.straight,[[-810,526],[808,526]],lane,c.land)
        let net=try Network(c.plan,land:c.land)
        let g=StreetGraph(c.plan,net)
        func campus(_ type:CampusKind,_ lo:V2,_ hi:V2)throws->Int {
            let b=Boundary(ring:[lo,[hi.x,lo.y],hi,[lo.x,hi.y]])
            return try c.town.reserveCampus(type,b,land:c.land)
        }
        func place(_ id:Int,_ unit:CampusUnit,_ x:Float,_ z:Float,_ clinic:Specialty = .generalCare,_ academic:Subject = .engineeringCourse)throws {
            let group=c.town.estates.first{$0.id==id}!
            let planner=CampusSurvey(town:c.town,land:c.land,net:net,streets:g,parcels:ParcelIndex(c.town.lots),group:group)
            let opts=CampusPlacement(unit:unit,clinic:clinic,faculty:academic)
            let target=planner.propose([x,z],opts,district:0)
            if let issue=target.issue{throw Violation("\(unit) · \(x), \(z) · \(issue)")}
            try c.town.addWing(target)
        }
        let care=try campus(.medicalPark,[-787,3],[-391,241])
        try place(care,.outpatientHall,-582,117)
        try place(care,.specialistClinic,-650,118,.cardiology)
        try place(care,.bedTower,-649,42,.cardiology)
        try place(care,.urgentCentre,-513,118)
        try place(care,.diagnosticLab,-561,31)
        try place(care,.medicalPad,-474,28)
        try place(care,.bedTower,-714,109,.generalCare)
        try place(care,.motorCourt,-706,54)
        try place(care,.carPark,-436,119)
        try place(care,.gardenCourt,-608,55)
        try place(care,.specialistClinic,-658,169,.paediatrics)
        try place(care,.bedTower,-577,171,.paediatrics)
        try place(care,.railLink,-489,177)
        c.town.campuses?[0].medicine?.teams[.cardiology]=MedicalTeam(expertUntil:182)
        // These are ordinary standalone lots. Neither reserves a district or
        // claims the amenities and transit on the other side of the street.
        try c.town.zone([-310,114],as:.school,in:0,net:net,streets:g,land:c.land,instant:true,edition:.regional)
        try c.town.zone([-166,114],as:.middleSchool,in:0,net:net,streets:g,land:c.land,instant:true,edition:.regional)
        try c.town.zone([-322,162],as:.kindergarten,in:0,net:net,streets:g,land:c.land,instant:true,edition:.regional)
        try c.town.zone([-216,176],as:.seniorHigh,in:0,net:net,streets:g,land:c.land,instant:true,edition:.district)
        let university=try campus(.universityPark,[-46,4],[471,243])
        try place(university,.rectorate,158,112)
        try place(university,.facultyBlock,90,115,.generalCare,.computing)
        try place(university,.artsStudio,17,116,.generalCare,.performingArts)
        try place(university,.workshopHall,162,32)
        try place(university,.readingRoom,73,39)
        try place(university,.labSchool,251,118,.generalCare,.lifeSciences)
        try place(university,.varsityGround,366,85)
        try place(university,.studyMuseum,110,172)
        try place(university,.residenceHall,198,170)
        try place(university,.schoolGym,295,172)
        let airport=try campus(.airPortCity,[-997,-941],[998,-440])
        try place(airport,.passengerTerminal,-202,-508)
        try place(airport,.cargoTerminal,124,-512)
        try place(airport,.departurePier,-315,-495)
        try place(airport,.airControl,-15,-496)
        try place(airport,.hangarBay,237,-506)
        try place(airport,.layoverHotel,359,-511)
        try place(airport,.railLink,-123,-498)
        try place(airport,.carPark,-386,-499)
        let area=c.town.estates[2].area
        var air=Airfield()
        let lines:[(AirsideKind,V2,V2)]=[
            (.runwayStrip,[-955,-789],[955,-789]),(.taxiStrip,[-924,-674],[-924,-789]),
            (.taxiStrip,[-924,-674],[907,-674]),(.taxiStrip,[907,-674],[907,-789]),
            (.contactStand,[-202,-674],[-202,-594]),(.contactStand,[-316,-674],[-316,-594]),
            (.freightStand,[125,-674],[125,-586]),(.contactStand,[-437,-674],[-437,-592])]
        for (kind,start,end) in lines{
            let s=try air.design(kind,from:start,to:end,in:area,land:c.land,net:net,lots:c.town.lots,rail:c.town.rapid)
            try air.pave(s)
        }
        try air.createRoute(.passengerJet,localName:"Coast 201")
        try air.createRoute(.freightJet,localName:"Atlas 72",corridor:2)
        try air.createRoute(.regionalJet,localName:"Islands 54")
        air.carriers[2].paint=0x285a98;air.carriers[2].price=3400
        c.town.campuses?[2].flights=air
        guard let terminal=c.town.lots.first(where:{$0.wing?.unit == .cargoTerminal}) else{throw Violation("needFreight")}
        c.town.gateways=[OutsideLink(id:1,mode:.highwayGate,road:2,far:true),
                         OutsideLink(id:2,mode:.airCorridor,road:terminal.road,far:true,terminal:terminal.id)]
        // Connect distributed utilities along both ends of the terminal
        // boulevard, keeping the airport clear of the residential spurs.
        for (x,kind) in [(Float(-700),Use.power),(-620,.waterworks),(-265,.waterworks),(-540,.transformer),(420,.treatment),(610,.waterworks),(675,.power),(741,.transformer)] {
            try c.town.zone([x,-443],as:kind,in:0,net:net,streets:g,land:c.land,instant:true,edition:kind == .waterworks ? .local:kind == .power ? .district:.regional)
        }
        let cityServices:[Use]=[.power,.waterworks,.treatment,.transformer,.police,.fire,.garbage,.heating,.telecom,.post,.maintenance,.station]
        let district:[Use]=[.apartment,.mixed,.retail,.affordable,.office,.apartment,.tower,.eco,.rowhouse,.department,.tech,.mixed,.works,.warehouse,.office]
        var i=0,station=0
        for y:Float in [270,357,449,526,610,-127,-289] {
            for sign:Float in [-1,1] {
                for x in stride(from:Float(-775),through:783,by:44) {
                    let key=i%59
                    let type=key<cityServices.count ? cityServices[key]:district[(i*7)%district.count]
                    let q=V2(x,y+sign*21)
                    if c.town.estates.contains(where:{$0.area.contains(q)}) {continue}
                    do{
                        let tx=type == .telecom && !stations.isEmpty ? stations[station%stations.count]:nil
                        try c.town.zone(q,as:type,in:0,net:net,streets:g,land:c.land,instant:true,edition:tx?.grade ?? .district,radio:tx)
                        if tx != nil {station+=1}
                        i+=1
                    }catch{continue}
                }
            }
        }
        let stops:[V2]=[[-162,-469],[-162,-289],[-162,-127],[-162,143],[-162,356],[-162,610]]
        try c.town.addMetro(stops,tier:.subsurface,land:c.land,net:net,colour:0x1a908a,count:5)
        try c.town.addMetro([[-722,143],[-478,143],[-162,143],[140,143],[418,143]],tier:.deepBore,
                            land:c.land,net:net,colour:0xf8a646,count:5)
        c.town.prepareTransit(graph:g)
        c.town.networkUpkeep=c.plan.upkeep
        for _ in 0..<19 {try c.town.step(g,land:c.land)}
        c.reconcilePeople(g)
        c.rig.camera=Camera(focus:[-582,23,101],yaw:0.51,pitch:0.688,range:229)
        c.rig.marks=[c.rig.camera,Camera(focus:[-240,11,133],yaw:0.234,pitch:0.824,range:313),
            Camera(focus:[167,18,96],yaw:-0.56,pitch:0.767,range:332),
            Camera(focus:[-218,16,-530],yaw:0.52,pitch:0.46,range:252),
            Camera(focus:[-185,8,-647],yaw:2.95,pitch:0.274,range:188)]
        try c.town.validateCampuses()
        return c
    }
    static func advance(_ c:inout City,hours:Int)throws {
        let net=try Network(c.plan,land:c.land),g=StreetGraph(c.plan,net)
        for _ in 0..<hours {
            try c.advanceClock(g,stepSeconds:1.5,network:net,secondsPerHour:1.5)
        }
    }
    @MainActor static func run(_ device:MTLDevice,args:[String])throws {
        let lens=try FieldCamera(device,args)
        var c=try build()
        try advance(&c,hours:34)
        let archive=lens.root.appendingPathComponent("Academy.fel")
        try WorldFile.write(c,to:archive)
        let restored=try WorldFile.read(archive)
        guard restored.town.campuses==c.town.campuses else{throw Violation("invalidCampus")}
        c=restored
        let w=try BuiltWorld(c)
        for campus in c.town.estates {
            let wings=c.town.members(campus.id)
            print("\(campus.kind) • \(wings.count) buildings • \(wings.filter{$0.reliability>0.1}.count) served • \(campus.level) stars")
            for l in wings where l.reliability<0.1 {
                let power=Int((l.delivery?.electric ?? 0)*100),water=Int((l.delivery?.water ?? 0)*100)
                print("not served \(l.wing!.unit) #\(l.id) road \(l.road) · power \(power) water \(water)")
            }
            if let m=campus.medicine {print("consultations \(m.teams.values.reduce(0){$0+$1.consultations}) • patients \(m.admissions.count) • income \(m.teams.values.reduce(Int64(0)){$0+$1.cityRevenue+$1.patientRevenue+($1.insuranceRevenue ?? 0)})")}
            if let a=campus.college {print("local \(a.enrolled) / \(a.capacity) • exchange \(a.exchange) • works \(a.works)")}
            if let hub=campus.flights {print("active \(hub.aircraft.count) • carriers \(hub.carriers.count) • movements \(hub.movements) • stands \(hub.board.count) • freight \(hub.loading)")}
        }
        print("Population \(c.town.population) • \(c.town.lots.count) buildings • \(c.traffic.running.count) physical agents • file reload OK")
        fflush(stdout)
        try lens.take("medical",c,w,c.rig.camera)
        for (i,name) in ["school","university","terminal","ramp"].enumerated() {
            try lens.take(name,c,w,c.rig.marks[i+1])
        }
        try lens.take("clinic",c,w,Camera(focus:[-650,11,116],yaw:-0.337,pitch:0.22,range:66))
        try lens.take("field",c,w,Camera(focus:[354,12,87],yaw:0.566,pitch:0.63,range:114))
        try lens.take("airfield",c,w,Camera(focus:[-40,6,-684],yaw:-0.027,pitch:1.262,range:1530))
        if let flight=c.town.estates[2].flights?.aircraft.first {
            let dockTime=flight.began+Double(flight.length)-3
            if let park=flight.position(at:dockTime) {
                c.traffic.exactClock=dockTime
                try lens.take("docking",c,w,Camera(focus:park.origin+[0,3,0],yaw:-0.62,pitch:0.31,range:76))
            }
            for (label,index) in [("pushback",1),("taxi",flight.pushed+2),("rotate",flight.points.count-55),("departure",flight.points.count-42)] {
                let seconds=flight.began+Double(flight.times[index])
                c.traffic.exactClock=seconds
                guard let pose=flight.position(at:seconds) else{continue}
                let camera=Camera(focus:pose.origin+[0,3,0],yaw:-0.72,pitch:0.278,range:76)
                try lens.take(label,c,w,camera)
            }
        }
    }
}
