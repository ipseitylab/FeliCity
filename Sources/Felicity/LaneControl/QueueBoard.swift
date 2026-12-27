import SwiftUI

extension HUD {
    @ViewBuilder func queueBoard(_ traffic:Traffic)->some View{
        let report=traffic.queues ?? TrafficQueues()
        title("corridorHotspots","point.topleft.down.to.point.bottomright.curvepath")
        HStack {
            GaugeLabel(title:t("queueSize"),value:String(report.stops),icon:"car.2.fill",color:accent)
            Spacer()
            GaugeLabel(title:t("queueSlow"),value:String(report.over30),icon:"hourglass",color:StudioPalette.amber)
            Spacer()
            GaugeLabel(title:t("sensorWait"),value:"\(Int(report.longest)) s",icon:"clock",color:report.over90>0 ? StudioPalette.coral:accent)
        }.padding(10).recess(12)
        if report.lines.isEmpty{
            Label(t("queuesEmpty"),systemImage:"checkmark.circle").font(.caption).foregroundStyle(dim)
        }
        ForEach(report.lines.prefix(5)) {line in
            let color=line.wait>60 ? StudioPalette.coral:line.wait>25 ? StudioPalette.amber:accent
            HStack(spacing:8){
                Button{s.inspectQueue(line)}label:{
                    VStack(spacing:5){
                        HStack(spacing:5){
                            Image(systemName:line.cause.icon).foregroundStyle(color)
                            Text(t(line.cause.rawValue)).lineLimit(1).minimumScaleFactor(0.7)
                            Spacer()
                            Text("\(Int(line.wait)) s").instrument(12,weight:.bold).foregroundStyle(color)
                        }
                        HStack {
                            Text(line.lane?.symbol ?? "#\(line.first)")
                            Spacer()
                            Image(systemName:"car.fill")
                            Text("\(line.count)  ·  \(Int(line.length.rounded())) m")
                        }.instrument(10).foregroundStyle(dim)
                        GeometryReader{proxy in
                            Capsule().fill(color.opacity(0.14))
                                .overlay(alignment:.leading){
                                    Capsule().fill(color).frame(width:proxy.size.width*CGFloat(clamp(line.wait/90,0.04,1)))
                                }
                        }.frame(height:3)
                    }.padding(8).contentShape(Rectangle())
                }.buttonStyle(TouchPoint(on:false)).help(t("queueZoom"))
                BadgeButton(symbol:"scope",title:t("queueWatch")){s.followVehicle(line.id)}
            }
        }
        Text(t("queueSource")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
        Divider()
    }
}
