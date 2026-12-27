import SwiftUI

extension HUD {
    @ViewBuilder func mobileRows(_ counts:MobileCounts,_ seconds:Int?) ->some View {
        if let seconds {
            row("cellReading",String(format:"%02d:%02d:%02d",town.hour%24,seconds/60,seconds%60))
        }
        row("cellStreet",counts.street.formatted())
        row("cellTransit","\(counts.platform.formatted()) · \(counts.onboard.formatted())")
        if counts.audience>0 || town.market.performance != nil {
            row("cellAudience",counts.audience.formatted(),accent)
        }
    }
    @ViewBuilder func radioPanel(_ l:Lot)->some View {
        let type=l.engineer.phone,spec=type.profile
        let meter=l.transmitter ?? StationMeter()
        let tint:Color=meter.limit==0 ? .red:meter.congested ? .orange:accent
        HStack {
            if let id=l.asset?.id {ModelArt(id,small:true,symbol:"antenna.radiowaves.left.and.right").frame(width:68,height:66)}
            VStack(alignment:.leading,spacing:5) {
                Text(t(type.rawValue)).instrument(13,weight:.bold)
                Text(t(type.usesFibre ? "ductBackhaul":"skyBackhaul")).instrument(11.5).foregroundStyle(dim)
                Text("\(Int(spec.radius)) m  ·  "+(type.data ? "\(Int(spec.peak)) Mb/s":t("callsOnly")))
                    .instrument(11.8,weight:.medium)
            }
            Spacer(minLength:0)
        }.padding(8).recess(11)
        row("deviceCapacity","\(meter.registered.formatted()) / \(meter.limit.formatted())",tint)
        ProgressView(value:min(1,Float(meter.registered)/Float(max(1,meter.limit)))).tint(tint)
        if let gateways=meter.gateways {
            row("phoneAndGateway","\(meter.clients.formatted()) · \(gateways.formatted())")
        }
        row("cellRequests",meter.requests.formatted())
        if let counts=meter.mobile {mobileRows(counts,town.reports?.connectivity?.sampledSecond)}
        if let offered=meter.demandKbps,let capacity=meter.budgetKbps,capacity>0 {
            let rate=Float(offered)/Float(capacity)
            row("cellRateLoad",percent(rate),meter.busyData ? .orange:accent)
            ProgressView(value:min(1,rate)).tint(meter.busyData ? .orange:accent)
        }
        row(type.usesFibre ? "ductBackhaul":"skyBackhaul",percent(meter.backhaul))
        if type.data && meter.registered>0 {row("activeClientRate",value(meter.rate)+" Mb/s")}
        if let message=meter.diagnosis {
            Text(t(message)).font(.caption).foregroundStyle(meter.registered==0 && meter.backhaul>0 ? dim:.orange)
                .fixedSize(horizontal:false,vertical:true)
        }
    }
    @ViewBuilder func equipmentRows(_ meter:EquipmentMeter) ->some View {
        row("smartOnline","\(meter.online.formatted()) / \(meter.installed.formatted())",
            meter.online==meter.installed ? accent:.orange)
        if meter.home>0 {row("smartHome",meter.home.formatted())}
        row("smartPlant",meter.building.formatted())
        row("smartPaths","\(meter.wired.formatted()) · \(meter.wireless.formatted())")
    }
    func stationLink(_ id:Int,_ label:String)->some View {
        Button{ s.selectFacility(id) }label:{
            Label(t(label)+"  #\(id)",systemImage:"antenna.radiowaves.left.and.right")
                .instrument(12,weight:.semibold)
        }.buttonStyle(.plain).foregroundStyle(accent)
    }
    @ViewBuilder func connectionRows(_ net:RadioAccess,power:Float) ->some View {
        if let meter=net.equipment {
            equipmentRows(meter)
            if meter.online<meter.installed {
                Text(t(power<=0.1 ? "smartPowerLoss":"smartLinkLoss")).font(.caption)
                    .foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            }
            if let site=net.gatewaySite {stationLink(site,"smartGateway")}
        }
        if net.handsets != 0 {
            if let n=net.handsets {row("phoneDemand",n.formatted())}
            row("voiceService",percent(net.speech))
            row("networkCoverage",percent(net.connections))
            if net.connections>0 {row("activeClientRate",value(net.throughput)+" Mb/s")}
            if net.serving>0 {stationLink(net.serving,"servingRadio")}
        }
    }
    @ViewBuilder func cityConnections(_ coverage:Connectivity)->some View {
        if let meter=coverage.equipment,meter.installed>0 {
            equipmentRows(meter)
            chip("smartMap",s.activeLayer == .smartDevices){s.pickInformation(.smartDevices)}
        }
        row("phonesOnline","\(coverage.online.formatted()) / \(coverage.devices.formatted())")
        if let live=coverage.mobile {mobileRows(live,coverage.sampledSecond)}
        if coverage.devices>0 {
            row("voiceService",percent(coverage.callFraction))
            row("networkCoverage",percent(coverage.dataFraction))
            if coverage.online>0 {row("activeClientRate",value(coverage.megabits)+" Mb/s")}
        }
        let centres=town.lots.filter{$0.industry == .cloudDistrict}
        if !centres.isEmpty {
            let gpu=centres.filter{$0.product == .cloudCompute}
            let count=gpu.reduce(0){$0+($1.enterprise?.manufactured ?? 0)}
            row("computeCentres","\(gpu.count) / \(centres.count)")
            row("cloudCompute","\(count) / h",accent)
            Menu(t("visitDataCentre")){
                ForEach(centres,id:\.id){site in
                    Button("#\(site.id)  "+t(site.product.rawValue)+" · "+percent(site.dataReadiness)){s.selectFacility(site.id)}
                }
            }.menuStyle(.borderlessButton)
        }
        row("cellsAtLimit","\(coverage.saturated) / \(coverage.stations)",coverage.saturated==0 ? accent:.orange)
        if coverage.saturated>0,let site=town.busyStation {
            stationLink(site,"cellTrouble")
        }
    }
}
