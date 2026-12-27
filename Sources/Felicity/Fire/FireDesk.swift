import Foundation
import SwiftUI
import simd

struct FireDesk:View {
    @ObservedObject var s:Studio
    var compact=false
    @State private var selection=0
    private var board:Fireground {s.city.town.environment.fires ?? Fireground()}
    private var town:Town {s.city.town}
    private var weather:Environment {town.environment}
    private func t(_ key:String)->String {s.text(key)}
    private func hue(_ n:Float)->Color {n>0.60 ? .red:n>0.31 ? .orange:.mint}
    private var calls:[FireSite] {
        board.sites.sorted{
            if $0.burning != $1.burning {return $0.burning}
            if $0.heat != $1.heat {return $0.heat>$1.heat}
            return $0.id>$1.id
        }
    }
    private func show(_ record:FireSite) {
        s.jumpTo(record.point,range:clamp(record.radius*3.2,93,670))
        let parcel=record.forest ? nil:town.lots.first{$0.id==record.lot}
        let scene=IncidentScene(record,s.built.geometry,parcel)
        let left=atan2(scene.axis.y,scene.axis.x)
        let rise=scene.roof.y-scene.point.y
        let range=max(s.viewRig.camera.range,rise*1.87)
        s.focusMap(Camera(focus:scene.point+V3(0,max(3.2,rise*0.44),0),yaw:left-0.51,pitch:0.51,range:range,fov:s.fov))
    }
    @ViewBuilder private func gauges()->some View {
        let risk=weather.fireRisk
        HStack(spacing:5) {
            GaugeLabel(title:t("fireRiskNow"),value:"\(Int(risk*100))%",icon:"thermometer.sun.fill",color:hue(risk))
            Spacer()
            GaugeLabel(title:t("fireOpen"),value:String(board.active),icon:"flame.fill",color:board.active>0 ? .orange:.mint)
            Spacer()
            GaugeLabel(title:t("fireSafe"),value:board.resolved.formatted(),icon:"checkmark.shield.fill",color:StudioPalette.sky)
        }
        HStack(spacing:2) {
            ForEach(0..<30,id:\.self){i in
                Capsule().fill(hue(Float(i)/29).opacity(i<=Int(risk*29) ? 1:0.19)).frame(height:5)
            }
        }.accessibilityLabel(t("fireRiskNow"))
    }
    @ViewBuilder private func row(_ record:FireSite)->some View {
        let parcel=record.forest ? nil:town.lots.first{$0.id==record.lot}
        let runs=(town.publicWorks?.operations ?? []).filter{$0.alarm==record.id}
        let percent=Int((record.burning ? record.heat:record.recovery)*100)
        Button {show(record)}label:{
            HStack(spacing:8) {
                Image(systemName:record.burning ? "flame.fill":"leaf.fill")
                    .font(.system(size:18)).foregroundStyle(record.burning ? Color.orange:.mint)
                VStack(alignment:.leading,spacing:3) {
                    Text((record.forest ? t("wildfire"):parcel.map(s.vehicleName) ?? t("structureBlaze"))+"  ·  #\(record.id)")
                        .font(.system(size:12.5,weight:.semibold)).lineLimit(1)
                    Text(t(record.burning ? "fireLoad":"regrowth")+"  \(percent)%  ·  \(Int(record.radius)) m")
                        .font(.system(size:11,weight:.medium)).foregroundStyle(dim)
                }
                Spacer(minLength:1)
                Image(systemName:"scope").foregroundStyle(StudioPalette.sky)
            }.padding(8).recess(8)
        }.buttonStyle(.plain).help(t("locateFire"))
        if !compact && !runs.isEmpty {
            ForEach(runs,id:\.id){job in
                if let model=job.vehicle {
                    let driver=s.city.traffic.running.first{$0.driver?.taskID==job.id}?.driver
                    let state=(driver?.dwell ?? 0)>0 ? "waterOn":(driver?.stopIndex ?? 0)>0 ? "fireBack":"fireOnWay"
                    Button {
                        s.dispatcher.kind=job.kind;s.traceRun(job)
                    }label:{
                        HStack(spacing:6) {
                            ModelArt(model,.fireService,small:true).equatable().frame(width:72,height:41)
                            VStack(alignment:.leading,spacing:3){
                                Text(t(model.label)).lineLimit(1).minimumScaleFactor(0.68)
                                Text(t(state)+"  ·  \(Int(model.suppression.litres)) L").foregroundStyle(dim)
                            }.font(.system(size:11.5,weight:.medium))
                            Spacer()
                            Image(systemName:"location.north.circle").foregroundStyle(StudioPalette.sky)
                        }
                    }.buttonStyle(.plain).help(t("locateFire"))
                }
            }
        }
    }
var body:some View {
        VStack(alignment:.leading,spacing:8) {
            gauges()
            let items=calls
            if !items.isEmpty {
                let index=clamp(selection,0,items.count-1)
                let target=items[index]
                if items.count>1 {
                    HStack(spacing:8){
                        BadgeButton(symbol:"chevron.left",title:t("previousFire"),extent:22){
                            selection=(index+items.count-1)%items.count
                        }
                        Text("\(index+1) / \(items.count)").instrument(12)
                        Spacer()
                        Text(t(target.burning ? "fireOpen":"fireScars")).foregroundStyle(dim)
                        BadgeButton(symbol:"chevron.right",title:t("nextFire"),extent:22){
                            selection=(index+1)%items.count
                        }
                    }
                }
                row(target)
            }
            if compact {
                Button {
                    s.changeManagement(7);s.siteID=nil;s.dispatcher.kind = .fireEngine
                }label:{Label(t("openFireDesk"),systemImage:"flame.circle.fill").frame(maxWidth:.infinity)}
                    .buttonStyle(TouchPoint(hue:.orange))
            }else{
                HStack(spacing:6) {
                    GaugeLabel(title:t("fireLitres"),value:"\(Int(board.waterUsed/1000)) m³",icon:"drop.fill",color:StudioPalette.sky)
                    Spacer()
                    GaugeLabel(title:t("fireLosses"),value:String(board.losses),icon:"building.2.crop.circle",color:.orange)
                }
                if weather.state == .thunderstorm || weather.state == .blizzard || weather.velocity>23 {
                    Label(t("fireNoFlights"),systemImage:"wind").foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                }
            }
        }.padding(9).recess(11)
    }
}
