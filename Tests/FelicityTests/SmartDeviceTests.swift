import Foundation
import Metal
import SwiftUI
import Testing
@testable import Felicity

struct SmartDeviceTests {
    private func block(_ uses:[Use],hour:Int=2)throws->MotorLab {
        var lab=try MotorLab(uses,step:48)
        lab.city.town.hour=hour
        lab.city.town.treaties=GridExchange(road:1,powerBuy:90000,waterBuy:2200)
        for i in uses.indices {
            lab.city.town.lots[i].workers=0
            lab.city.town.lots[i].residents=0
        }
        lab.city.town.employed=0
        lab.city.town.reconcile()
        return lab
    }

    @Test func vacantAndOffShiftEquipmentRunsWithoutHandsets()throws {
        let lab=try block([.cottage,.tower,.retail,.works,.office])
        var t=lab.city.town
        try t.assess(lab.graph,land:lab.city.land)
        let city=try #require(t.reports?.connectivity)
        let meter=try #require(city.equipment)
        #expect(city.devices==0 && city.speech==0 && city.online==0)
        #expect(meter.online>0 && meter.installed==meter.wired && meter.wireless==0)
        #expect(Float(city.onlineTotal)==t.environment.bandwidth)
        #expect(t.population==0 && t.employed==0)
        #expect(t.reports?[.telemetry].used==Int64(CellAllocation.sensorKbps*meter.installed))
        var sum=EquipmentMeter()
        for l in t.lots {
            let m=try #require(l.delivery?.network?.equipment)
            #expect(m.building>0 && m.online==m.installed && m.valid)
            #expect((m.home>0)==(l.housing>0))
            #expect(l.delivery?.network?.handsets==0 && l.delivery?.network?.serving==0)
            #expect(l.delivery?.signal==0 && l.delivery?.fixedAccess==1)
            #expect(ServiceLayer.smartDevices.value(l,Catchment())==1)
            sum.add(m)
        }
        #expect(sum==meter)
        let vacant=try #require(t.lots[1].delivery?.network?.equipment)
        let cottage=try #require(t.lots[0].delivery?.network?.equipment)
        #expect(vacant.home>cottage.home)
        t.lots[1].residents=18
        t.reconcile()
        try t.assess(lab.graph,land:lab.city.land)
        let occupied=try #require(t.lots[1].delivery?.network?.equipment)
        #expect(occupied.home>vacant.home && occupied.building==vacant.building)
        #expect(t.reports?.connectivity?.devices==18 && t.reports?.connectivity?.online==0)
        try t.validate()
    }

    @Test func cellularAlarmUsesOneRegistrationWithoutVoice()throws {
        let lab=try block([.apartment,.telecom])
        var t=lab.city.town
        try t.assess(lab.graph,land:lab.city.land)
        let access=try #require(t.lots[0].delivery?.network)
        let m=try #require(access.equipment)
        let station=try #require(t.lots[1].transmitter)
        #expect(station.registered==1 && station.gateways==1 && station.clients==0)
        #expect(station.valid && station.requests==1)
        #expect(access.speech==0 && access.handsets==0 && access.serving==0 && access.gatewaySite==2)
        #expect(m.wireless==1 && m.installed==m.wired+1)
        #expect(t.lots[0].delivery?.fixedKbps==CellAllocation.sensorKbps*m.wired)
        let bill=try #require(t.reports)
        #expect(bill[.telemetry].used==Int64(CellAllocation.sensorKbps*m.wired+32))
        #expect(bill[.telemetry].residual==0)
        t.lots[1].plant=Engineering(transceiver:.voiceGSM)
        try t.assess(lab.graph,land:lab.city.land)
        let fixed=try #require(t.lots[0].delivery?.network?.equipment)
        #expect(fixed.wired==m.installed && fixed.wireless==0)
        #expect(t.lots[1].transmitter?.registered==0 && t.lots[1].transmitter?.diagnosis=="cellIdle")
        t.lots[1].plant=Engineering(transceiver:.urbanNR)
        t.lots[1].campus=CivicBuilding(serves:[1])
        try t.assess(lab.graph,land:lab.city.land)
        #expect(t.lots[0].delivery?.network?.equipment==fixed)
    }

    @Test func satelliteGroupsEndpointsAndHonoursSharedCapacity()throws {
        var lab=try block([.tower,.telecom,.telecom])
        var t=lab.city.town
        lab.graph.routing.fibre=Array(repeating:false,count:lab.graph.routing.count)
        lab.graph.routing.peers=[:]
        t.lots[0].customization=PropertyRules(housing:2000)
        for i in 1...2 {t.lots[i].plant=Engineering(transceiver:.satelliteEarth,capacity:1)}
        try t.assess(lab.graph,land:lab.city.land)
        let partial=try #require(t.lots[0].delivery?.network?.equipment)
        let stations=t.lots.compactMap(\.transmitter)
        #expect(stations.count==2 && stations.allSatisfy{$0.registered==$0.limit && $0.valid})
        #expect(partial.wireless==12*stations.reduce(0){$0+$1.registered})
        #expect(partial.online>0 && partial.online<partial.installed && partial.wired==0)
        #expect(t.reports?.connectivity?.saturated==2 && t.reports?[.telemetry].used==0)
        t.lots[1].plant?.capacity=100
        try t.assess(lab.graph,land:lab.city.land)
        let full=try #require(t.lots[0].delivery?.network?.equipment)
        #expect(full.wireless==partial.installed && full.wired==0)
        #expect(t.lots[1].transmitter?.registered==(full.installed+11)/12)
        #expect(t.reports?.connectivity?.speech==0 && t.reports?[.telemetry].used==0)
        t.lots[1].plant=Engineering(transceiver:.urbanNR)
        t.lots[2].campus=CivicBuilding(enabled:false)
        try t.assess(lab.graph,land:lab.city.land)
        #expect(t.lots[1].transmitter?.diagnosis=="cellNoFibre")
        #expect(t.lots[2].transmitter?.diagnosis=="cellStopped")
        #expect(t.lots[0].delivery?.network?.equipment?.online==0)
        #expect(ServiceLayer.smartDevices.value(t.lots[0],Catchment())==0)
    }

    @Test func peakLoadSharesRealSlotsAndFibreCongestion()throws {
        var lab=try block([.tower,.telecom],hour:20)
        var t=lab.city.town
        t.lots[0].customization=PropertyRules(housing:600)
        t.lots[0].residents=600
        t.lots[1].plant=Engineering(transceiver:.urbanNR,capacity:1)
        t.reconcile()
        try t.assess(lab.graph,land:lab.city.land)
        let station=try #require(t.lots[1].transmitter)
        let phones=try #require(t.reports?.connectivity)
        let devices=try #require(phones.equipment)
        #expect(station.registered==station.limit && station.gateways==1)
        #expect(station.clients==station.limit-1 && station.requests==601)
        #expect(phones.devices==600 && phones.online==station.clients && phones.speech==station.clients)
        #expect(devices.wireless==1 && devices.online==devices.installed)
        #expect(station.diagnosis=="cellSaturation")
        lab.graph.routing.peers=lab.graph.routing.peers.mapValues{_ in 100}
        try t.assess(lab.graph,land:lab.city.land)
        let congested=try #require(t.reports)
        #expect(congested[.telemetry].residual==0 && congested[.telemetry].used<congested[.telemetry].requested)
        #expect((congested.connectivity?.equipment?.online ?? -1)<devices.online)
        #expect((t.lots[0].delivery?.fixedAccess ?? 1)<1)
        lab.graph.routing.peers=[:]
        try t.assess(lab.graph,land:lab.city.land)
        #expect(t.lots[1].transmitter?.diagnosis=="cellUpstream")
        #expect(t.reports?.connectivity?.onlineTotal==0)
    }

    @Test func powerAndOpeningGateEquipment()throws {
        let lab=try block([.apartment,.telecom,.office,.retail,.works])
        var t=lab.city.town
        t.lots[2].born=t.hour
        t.lots[3].damaged=true
        t.lots[4].campus=CivicBuilding(enabled:false)
        t.treaties?.powerBuy=0
        try t.assess(lab.graph,land:lab.city.land)
        let cold=try #require(t.reports?.connectivity?.equipment)
        #expect(cold.installed>0 && cold.online==0 && t.reports?[.telemetry].used==0)
        #expect(t.lots[1].transmitter?.diagnosis=="cellNoPower")
        #expect(t.lots.dropFirst().allSatisfy{$0.delivery?.network?.equipment==nil})
        t.treaties?.powerBuy=90000
        t.hour+=3
        try t.assess(lab.graph,land:lab.city.land)
        let active=try #require(t.reports?.connectivity?.equipment)
        #expect(active.installed>cold.installed && active.online==active.installed)
        #expect(t.lots[2].delivery?.network?.equipment != nil)
        #expect(t.lots[3].delivery?.network?.equipment==nil && t.lots[4].delivery?.network?.equipment==nil)
    }

    @Test func oldReportsLoadPausedAndRoundTrip()throws {
        var city=try PlayableCity.skyport.read()
        let graph=StreetGraph(city.plan,try Network(city.plan,land:city.land))
        let hour=city.town.hour,paid=city.town.reports?.paid,storage=city.town.environment.aquifer
        let fuel=city.town.publicWorks?.combustible
        city.town.reports?.connectivity?.equipment=nil
        try city.town.upgradeConnectivity(graph,land:city.land)
        let summary=try #require(city.town.reports?.connectivity)
        let m=try #require(summary.equipment)
        let stations=city.town.lots.compactMap(\.transmitter)
        #expect(m.home>0 && m.online>0 && m.valid)
        #expect(stations.allSatisfy{$0.valid && $0.registered<=$0.limit})
        #expect(city.town.hour==hour && city.town.reports?.paid==paid)
        #expect(city.town.publicWorks?.combustible==fuel && city.town.environment.aquifer==storage)
        #expect(city.town.reports?[.telemetry].residual==0)
        try city.town.upgradeConnectivity(graph,land:city.land)
        #expect(city.town.reports?.connectivity==summary)
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".fel")
        defer {try? FileManager.default.removeItem(at:url)}
        try WorldFile.write(city,to:url)
        let restored=try WorldFile.read(url)
        #expect(restored.town.reports?.connectivity==summary)
        #expect(restored.town.lots.compactMap(\.transmitter)==stations)
        #expect(restored.town.lots.compactMap{$0.delivery?.network}==city.town.lots.compactMap{$0.delivery?.network})
        print("Skyport IoT \(m.online)/\(m.installed), fibre \(m.wired), radio \(m.wireless), stations \(stations.map(\.registered))")
    }
}

extension SmartDeviceTests {
    @MainActor @Test func communicationInspectors()throws {
        guard let path=ProcessInfo.processInfo.environment["FEL_RADIO_CAPTURE"] else{return}
        _=NSApplication.shared
        let device=try #require(MTLCreateSystemDefaultDevice())
        let s=try Studio(device)
        try s.changeCity(PlayableCity.skyport.read())
        let camera=try FieldCamera(device,["Felicity","smart",path],width:1600,height:1000)
        let pose=try #require(s.city.rig.marks.dropFirst(5).first)
        try camera.take("SmartMap",s.city,s.built,pose,layer:.smartDevices)
        try camera.take("MobileMap",s.city,s.built,pose,layer:.internet)
        let t=s.city.town
        let report=try #require(t.reports?.connectivity)
        let house=try #require(t.lots.first{l in
            l.residents>0 && (l.delivery?.network?.equipment?.home ?? 0)>0 && l.delivery?.network?.gatewaySite != nil
        })
        let service=try #require(house.delivery)
        let net=try #require(service.network)
        let tower=try #require(t.lots.first{$0.id==net.gatewaySite})
        let h=HUD(s:s)
        for chinese in [true,false] {
            s.chinese=chinese
            let panels=HStack(alignment:.top,spacing:16) {
                VStack(alignment:.leading,spacing:12) {
                    h.title("skyportDemo","globe.asia.australia.fill")
                    Divider()
                    h.cityConnections(report)
                }.padding(16).frame(width:288).hud()
                VStack(alignment:.leading,spacing:12) {
                    HStack {h.title(house.kind.rawValue,"building.2.fill");Text("#\(house.id)").foregroundStyle(dim)}
                    Divider()
                    h.connectionRows(net,power:service.electric)
                }.padding(16).frame(width:288).hud()
                VStack(alignment:.leading,spacing:12) {
                    HStack {h.title("telecom","antenna.radiowaves.left.and.right");Text("#\(tower.id)").foregroundStyle(dim)}
                    Divider()
                    h.radioPanel(tower)
                }.padding(16).frame(width:288).hud()
            }.padding(22).background(StudioPalette.background)
                .environment(\.locale,s.activeLocale).colorScheme(.dark).foregroundStyle(.white)
            let host=NSHostingView(rootView:panels)
            host.frame=NSRect(origin:.zero,size:host.fittingSize)
            host.appearance=NSAppearance(named:.darkAqua)
            let bitmap=try #require(Verification.controls(host))
            let file=URL(fileURLWithPath:path).appendingPathComponent(chinese ? "Connectivity.png":"Connectivity-en.png")
            try StudioLight.png(bitmap,to:file)
        }
    }
}
