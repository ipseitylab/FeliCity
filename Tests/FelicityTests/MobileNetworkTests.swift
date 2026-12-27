import Foundation
import Testing
import CivicCore
import Metal
import SwiftUI
@testable import Felicity

@Suite(.serialized)
struct MobileNetworkTests {
    private func block(_ uses:[Use],step:Float=188,hour:Int=8)throws->MotorLab {
        var lab=try MotorLab(uses,step:step)
        lab.city.town.hour=hour
        lab.city.town.treaties=GridExchange(road:1,powerBuy:90000,waterBuy:2200)
        for i in uses.indices where uses[i] == .telecom {lab.city.town.lots[i].plant=Engineering(transceiver:.urbanNR)}
        try lab.city.town.assess(lab.graph,land:lab.city.land)
        return lab
    }

    @Test func arrivalsRefreshOccupancyWithoutChangingHeadcount()throws {
        var city=try MotorLab([.apartment,.retail]).city
        let actor=try #require(city.people.first?.number)
        let home=city.town.lots[0].id,destination=city.town.lots[1].id
        city.people.arrive(actor,at:home,day:0)
        let initial=city.currentPhones()
        city.traffic.transfers=[TripResolution(actor:actor,destination:destination,interrupted:false,releaseBay:nil)]
        let pending=city.currentPhones()
        city.ingestReceipts()
        let continuous=city.currentPhones()
        var cold=MobileLedger()
        let rebuilt=cold.demand(city.town,people:city.people,traffic:city.traffic,second:0)
        #expect(continuous.occupants==rebuilt.occupants && continuous.occupants==pending.occupants)
        #expect(continuous.occupants[0]==initial.occupants[0]-1)
        #expect(continuous.occupants[1]==initial.occupants[1]+1)
        city.ingestReceipts()
        let repeatSample=city.currentPhones()
        #expect(repeatSample.occupants==continuous.occupants)
    }

    private func at(_ s:Int,_ c:inout City,_ graph:StreetGraph)throws->Connectivity {
        c.calendar.within=s*CityCalendar.ticksPerSecond
        try c.refreshMobile(graph)
        let net=try #require(c.town.reports?.connectivity)
        #expect(net.valid && net.sampledSecond==s && c.town.reports?[.telemetry].residual==0)
        #expect(c.town.lots.allSatisfy{$0.transmitter?.valid != false})
        return net
    }

    @Test func actualClockTransfersWorkersWithoutBillingAgain()async throws {
        let lab=try block([.telecom,.tower,.office,.telecom],step:238)
        var c=lab.city
        let people=c.people.map(\.number)
        #expect(people.count>20)
        let home=2,job=3,n=min(people.count,110)
        // The native resolver has already settled short trips for this hour.
        for id in people.prefix(n) {c.people.arrive(id,at:job,day:c.town.day)}
        let trips=people.prefix(n).map{FelRadioTrip(actor:Int32($0),origin:Int32(home),destination:Int32(job),
            depart:90,finish:480,mode:1,viaX:100,viaZ:20,first:FelRadioRide(),second:FelRadioRide())}
        c.radio.book(Array(trips),at:c.town.hour,people:c.people)
        let before=try at(60,&c,lab.graph)
        let oldWest=try #require(c.town.lots[0].transmitter?.clients)
        let paid=c.town.reports?.paid,fuel=c.town.publicWorks?.combustible,balance=c.town.balance
        let locations=c.people
        let world=try BuiltWorld(c)
        let worker=SimulationWorker(try Solver(#require(MTLCreateSystemDefaultDevice())))
        c.calendar.within=90*25-c.calendar.rate.rawValue
        let epoch=try await worker.process(city:c,world:world,steps:1)
        c=epoch.state
        #expect(epoch.report==nil && c.town.hour==8)
        #expect(c.town.reports?.connectivity?.sampledSecond==90)
        #expect(c.town.reports?.connectivity?.mobile?.street==n)
        let after=try at(510,&c,lab.graph)
        #expect(before.devices==people.count && after.devices==before.devices)
        #expect(c.town.lots[0].transmitter?.clients==oldWest-n && c.town.lots[3].transmitter?.clients==n)
        #expect(c.town.reports?.paid==paid && c.town.balance==balance && c.town.publicWorks?.combustible==fuel)
        #expect(c.people==locations)
        c.town.hour=17
        for id in people.prefix(n) {c.people.arrive(id,at:home,day:c.town.day)}
        let returning=trips.map{FelRadioTrip(actor:$0.actor,origin:$0.destination,destination:$0.origin,
            depart:120,finish:850,mode:0,viaX:100,viaZ:20,first:FelRadioRide(),second:FelRadioRide())}
        c.radio.book(returning,at:c.town.hour,people:c.people)
        _=try at(30,&c,lab.graph)
        #expect(c.town.lots[3].transmitter?.clients==n)
        _=try at(900,&c,lab.graph)
        #expect(c.town.lots[0].transmitter?.clients==oldWest)
    }

    @Test func platformTrainAndAlightingMoveTheSamePhones()throws {
        let lab=try block([.telecom,.telecom,.telecom],step:371)
        var c=lab.city
        let stops=c.town.lots.map(\.center)
        var line=Line(id:1,mode:.subway,stops:stops)
        line.dispatches=TransitReport(hour:8,interval:600,active:2,journey:400,stopIDs:[0,1,2],arrivals:[0,200,400])
        c.town.lines=[line]
        func call(_ j:Int32,_ board:Int32,_ off:Int32,_ load:Int32)->StationCall {
            StationCall(FelCall(start:8*3600+300,line:1,back:0,stop:j,boarded:board,alighted:off,aboard:load,
                 changing:0,waited:board*120,earned:0,spare:board | (load<<16)))
        }
        c.town.calls=[call(0,260,0,260),call(1,0,80,180),call(2,0,180,0)]
        c.radio.book([],at:c.town.hour,people:c.people)
        let early=try at(0,&c,lab.graph)
        let queue=try at(150,&c,lab.graph)
        #expect(early.devices==0 && queue.mobile?.platform==130 && queue.mobile?.onboard==0)
        #expect(c.town.lots[0].transmitter?.mobile?.platform==130)
        let start=try at(330,&c,lab.graph)
        #expect(start.devices==260 && start.mobile?.onboard==260 && start.mobile?.platform==0)
        #expect(c.town.lots[0].transmitter?.mobile?.onboard==260)
        let mid=try at(510,&c,lab.graph)
        #expect(mid.devices==180 && c.town.lots[1].transmitter?.mobile?.onboard==180)
        _=try at(670,&c,lab.graph)
        #expect(c.town.lots[2].transmitter?.mobile?.onboard==180)
        let end=try at(710,&c,lab.graph)
        #expect(end.devices==0 && end.mobile?.total==0)
        // Reduce the first site's capacity to verify a passing train
        // can cause a local overload and then clear it on its own.
        c.town.lots[0].plant?.capacity=5
        let boarding=try at(330,&c,lab.graph)
        #expect(boarding.saturated==1 && c.town.lots[0].transmitter?.congested==true)
        #expect(c.town.lots[1].transmitter?.mobile?.onboard ?? 0>0)
        let departed=try at(510,&c,lab.graph)
        #expect(departed.saturated==0 && c.town.lots[0].transmitter?.clients==0)
        c.town.lines[0].enabled=false
        let closed=try at(330,&c,lab.graph)
        #expect(closed.devices==0)
    }

    @Test func crowdOverloadsSlotsAndSpillsIntoNeighbour()throws {
        let lab=try block([.stadium,.telecom,.telecom],step:140,hour:19)
        var c=lab.city
        c.town.lots[1].plant?.capacity=10
        c.town.market.festival=19
        c.town.market.performance=TicketOffice(kind:.stadiumGame,venue:1,capacity:720,price:10,reserved:Array(1...40),visitors:600,receipts:600000)
        let during=try at(180,&c,lab.graph)
        let main=try #require(c.town.lots[1].transmitter),next=try #require(c.town.lots[2].transmitter)
        #expect(during.devices==600 && during.mobile?.audience==600 && during.online==600)
        #expect(main.congested && main.registered==main.limit && main.requests>main.limit)
        #expect(next.clients>0 && main.clients+next.clients==600)
        #expect(c.town.busyStation==2)
        c.town.market.finishEvent(.eventInterrupted)
        let after=try at(210,&c,lab.graph)
        #expect(after.saturated==0 && after.mobile?.audience==0 && after.devices==0)
        #expect(c.town.lots[1].transmitter?.registered==1)
    }

    @Test func ignitionUploadsSaturateBandwidthBeforeSlots()throws {
        let lab=try block([.works,.telecom],step:165,hour:12)
        var c=lab.city
        try c.town.lots[0].specialize(.spaceport,hour:0)
        c.town.market.festival=12
        c.town.market.performance=TicketOffice(kind:.orbitalLaunch,venue:1,capacity:2650,price:10,visitors:2000,
                                              receipts:2_000_000,launched:true)
        let rise=try at(60,&c,lab.graph)
        let peak=try #require(c.town.lots[1].transmitter)
        #expect(peak.clients==2000 && peak.registered<peak.limit && peak.busyData && peak.congested)
        #expect(peak.diagnosis=="cellBusyData" && rise.saturated==1)
        let tail=try at(2100,&c,lab.graph)
        let steady=try #require(c.town.lots[1].transmitter)
        #expect(steady.clients==peak.clients && !steady.congested && tail.saturated==0)
        #expect(steady.rate>peak.rate && tail.megabits>rise.megabits)
        c.town.hour+=3
        let end=try at(0,&c,lab.graph)
        #expect(end.devices==0 && c.town.lots[1].transmitter?.clients==0)
        print("Launch radio · \(peak.clients) phones · \(peak.demandKbps ?? 0) / \(peak.budgetKbps ?? 0) kbps · \(peak.rate) → \(steady.rate) Mb/s")
    }

    @MainActor @Test func bookedJourneysSurviveReloadAndKeepPhoneCount()async throws {
        let p=try CityGenerator.layout(blocks:10)
        var c=p.city
        var bookings=0
        for _ in 0..<4 {
            try c.advanceClock(p.graph,network:p.network)
            bookings+=c.radio.trips.count
            if !c.radio.trips.isEmpty,let path=ProcessInfo.processInfo.environment["FEL_RADIO_CAPTURE"] {
                let url=URL(fileURLWithPath:path).appendingPathComponent("Morning.fel")
                var scene=c
                scene.calendar.rate = .balanced
                let times=[0,300,900,1500,2700,3300]
                var readings=[Int:[StationMeter]]()
                for time in times {
                    _=try at(time,&scene,p.graph)
                    for tower in scene.town.lots {
                        guard let report=tower.transmitter,report.limit>0 else{continue}
                        readings[tower.id,default:[]].append(report)
                    }
                }
                func movement(_ id:Int)->Int {
                    let clients=(readings[id] ?? []).map(\.clients)
                    return (clients.max() ?? 0)-(clients.min() ?? 0)
                }
                if let id=readings.keys.sorted().max(by:{movement($0)<movement($1)}),
                   let tower=scene.town.lots.first(where:{$0.id==id}) {
                    scene.rig.camera=Camera(focus:xyz(tower.center,scene.land.h(tower.center)+18),yaw:0.45,pitch:0.65,range:925)
                    for (time,report) in zip(times,readings[id] ?? []) {
                        print("Station #\(id) • \(time/60) min • \(report.clients) clients • \(report.mobile?.total ?? 0) moving • \(report.requests) requests")
                    }
                }
                _=try at(0,&scene,p.graph)
                try WorldFile.write(scene,to:url)
                let (copy,backup,world)=try WorldFile.recoverForPlay(url)
                #expect(!backup && copy.town.reports?.connectivity==scene.town.reports?.connectivity)
                let worker=SimulationWorker(try Solver(#require(MTLCreateSystemDefaultDevice())))
                let epoch=try await worker.process(city:copy,world:world,steps:25)
                #expect(epoch.state.town.reports?.connectivity?.sampledSecond==30)
                #expect(epoch.state.town.reports?.paid==copy.town.reports?.paid)
                #expect(epoch.state.town.hour==copy.town.hour && epoch.state.people.count==copy.people.count)
                print("Reopened playable city • first radio refresh at 30s • \(epoch.state.town.reports?.connectivity?.mobile?.total ?? 0) travelling")
            }
            let sample=try at(1470,&c,p.graph)
            let sites=c.town.lots.reduce(0){$0+($1.delivery?.network?.handsets ?? 0)}
            #expect(sample.devices==sites+(sample.mobile?.total ?? 0))
            var counts=[Int]()
            var riders=0
            for second in stride(from:0,to:3600,by:120) {
                var ledger=c.radio
                let view=ledger.demand(c.town,people:c.people,traffic:c.traffic,second:second)
                let moving=view.groups.reduce(0){$0+$1.count}
                #expect(Int(view.occupants.reduce(0,+))+moving==c.people.count)
                counts.append(moving)
                riders=max(riders,view.groups.reduce(0){$0+($1.group == .passengers ? $1.count:0)})
            }
            if !c.radio.trips.isEmpty {
                #expect(Set(counts).count>1)
                print("Morning hour \(c.town.hour%24) • \(c.people.count) residents • \(c.radio.trips.count) bookings • \(counts.min() ?? 0)…\(counts.max() ?? 0) travelling • \(riders) peak on board")
            }
            if c.radio.trips.isEmpty {continue}
            let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
            defer {try? FileManager.default.removeItem(at:url)}
            try WorldFile.write(c,to:url)
            var saved=try WorldFile.read(url)
            #expect(c.radio.trips.count==saved.radio.trips.count)
            let next=try at(1650,&c,p.graph),restored=try at(1650,&saved,p.graph)
            #expect(next==restored)
            #expect(c.town.lots.compactMap(\.transmitter)==saved.town.lots.compactMap(\.transmitter))
            break
        }
        #expect(bookings>0)
    }
}

extension MobileNetworkTests {
    @Test func localPassengersTransferAcrossTheHourAndReverseDirection()throws {
        let lab=try block([.tower,.telecom,.telecom,.office],step:231)
        var c=lab.city
        let ids=Array(c.people.prefix(24).map(\.number))
        let n=Int32(ids.count)
        #expect(n==24)
        let points=c.town.lots.map(\.center)
        func train(_ id:Int,_ a:V2,_ b:V2)->Line {
            var line=Line(id:id,mode:.subway,stops:[a,b])
            line.dispatches=TransitReport(hour:8,interval:600,active:2,journey:240,stopIDs:[0,1],arrivals:[0,240])
            return line
        }
        c.town.lines=[train(1,points[0],points[1]),train(2,points[3],points[2])]
        func run(_ id:Int32,_ time:Int,_ back:Int32)->StationCall {
            StationCall(FelCall(start:Int64(8*3600+time),line:id,back:back,stop:back,boarded:n,alighted:0,aboard:n,
                                changing:0,waited:n*60,earned:0,spare:0))
        }
        c.town.calls=[run(1,3420,0),run(2,3780,1)]
        let trips=ids.map { id in
            FelRadioTrip(actor:Int32(id),origin:1,destination:4,depart:3240,finish:4110,mode:2,viaX:0,viaZ:0,
                         first:FelRadioRide(line:1,start:3420,wait:60,board:0,off:1),
                         second:FelRadioRide(line:2,start:3780,wait:60,board:1,off:0))
        }
        c.radio.book(trips,at:8,people:c.people)
        let population=c.people.count
        for (t,kind) in [(3270,PhoneGroup.street),(3360,.platform),(3420,.passengers),
                         (3600,.passengers),(3690,.street),(3720,.platform),(3810,.passengers),(4050,.street),(4140,.stationary)] {
            if t==3600 {
                c.town.hour=9
                for id in ids {c.people.arrive(id,at:4,day:0)}
                c.radio.book([],at:9,people:c.people)
                #expect(c.radio.trips.count==ids.count)
            }
            let sample=try at(t%3600,&c,lab.graph)
            var expected=MobileCounts()
            expected.add(ids.count,kind)
            #expect(sample.devices==population && sample.mobile==expected)
            if t==3720 {#expect(c.town.lots[2].transmitter?.mobile?.platform==ids.count)}
            if t==3810 {#expect(c.town.lots[2].transmitter?.mobile?.onboard==ids.count)}
        }
    }

    @Test func onlyAdmittedResidentsChangeActivityAndVisitorsAreAdditional()throws {
        let lab=try block([.tower,.stadium,.telecom],hour:19)
        var c=lab.city
        let ids=Array(c.people.prefix(35).map(\.number))
        let population=c.people.count
        for id in ids.prefix(25) {c.people.arrive(id,at:2,day:0)}
        c.town.market.festival=19
        c.town.market.performance=TicketOffice(kind:.stadiumGame,venue:2,capacity:420,price:10,
            reserved:Array(ids.suffix(10)),admitted:Array(ids.prefix(25)),visitors:60,receipts:85000)
        let seen=try at(60,&c,lab.graph)
        #expect(seen.devices==population+60 && seen.mobile?.audience==85)
        #expect(c.town.lots[1].delivery?.network?.handsets==0)
        #expect(c.town.lots[2].transmitter?.mobile?.audience==85)
        c.town.market.finishEvent(.eventComplete)
        let outside=try at(90,&c,lab.graph)
        #expect(outside.devices==population && outside.mobile?.audience==0)
        #expect(c.town.lots[1].delivery?.network?.handsets==25)
    }
}


extension MobileNetworkTests {
    @Test @MainActor func launchInspector()throws {
        guard let path=ProcessInfo.processInfo.environment["FEL_RADIO_CAPTURE"] else{return}
        _=NSApplication.shared
        let s=try Studio(#require(MTLCreateSystemDefaultDevice()))
        s.chinese=true
        let lab=try block([.works,.telecom],step:165,hour:12)
        var c=lab.city
        try c.town.lots[0].specialize(.spaceport,hour:0)
        c.town.market.festival=12
        c.town.market.performance=TicketOffice(kind:.orbitalLaunch,venue:1,capacity:2650,price:10,visitors:2000,
                                              receipts:2_000_000,launched:true)
        func inspect(_ seconds:Int,_ title:String)throws ->some View {
            _=try at(seconds,&c,lab.graph)
            s.city=c
            let h=HUD(s:s)
            let radio=h.radioPanel(c.town.lots[1])
            return VStack(alignment:.leading,spacing:12) {
                HStack {h.title("telecom","antenna.radiowaves.left.and.right");Text("#2").foregroundStyle(dim)}
                Text(title).font(.headline).foregroundStyle(accent)
                Divider()
                radio
            }.padding(16).frame(width:296).hud()
        }
        let rise=try inspect(60,"点火升空")
        let tail=try inspect(2100,"观礼继续")
        c.town.hour+=3
        c.town.market.finishEvent(.eventComplete)
        let end=try inspect(0,"观众离场")
        let panels=HStack(alignment:.top,spacing:16) {rise;tail;end}
            .padding(22).background(StudioPalette.background)
            .environment(\.locale,s.activeLocale).colorScheme(.dark).foregroundStyle(.white)
        let host=NSHostingView(rootView:panels)
        host.frame=NSRect(origin:.zero,size:host.fittingSize)
        host.appearance=NSAppearance(named:.darkAqua)
        let bitmap=try #require(Verification.controls(host))
        try StudioLight.png(bitmap,to:URL(fileURLWithPath:path).appendingPathComponent("RadioLaunch.png"))
    }
}

