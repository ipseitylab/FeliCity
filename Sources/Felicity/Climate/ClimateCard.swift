import SwiftUI
import Foundation
import FelicityContracts

extension ClimateZone {
    var climateKey:String {"climate"+rawValue}
    var symbol:String {
        switch group {
        case .A:"cloud.sun.rain.fill"
        case .B:"sun.haze.fill"
        case .C:"leaf.fill"
        case .D:"mountain.2.fill"
        case .E:"snowflake"
        }
    }
}
struct ClimateCard:View {
    @ObservedObject var s:Studio
    @Binding var code:ClimateZone?
    let latitude,rain:Float
    var selectedDay:Int=0
    @State private var month:Int?
    private var zone:ClimateZone {code ?? .estimate(latitude:latitude,rainfall:rain)}
    private func t(_ key:String)->String {s.text(key)}
    private var profile:SeasonalWeather {SeasonalWeather(zone,latitude:latitude,rainfall:rain)}
    var body:some View {
        let page=profile
        let index=month ?? clamp((selectedDay%365)*12/365,0,11)
        let day=Float(index)*365/12+15
        let temp=page.mean+(2*page.summer(day)-1)*page.amplitude
        let water=page.moisture(day)*page.stormFrequency*sqrt(rain)
        VStack(alignment:.leading,spacing:6){
            HStack(spacing:5) {
                Image(systemName:zone.symbol).foregroundStyle(StudioPalette.aqua)
                Text(t("climateClass")).instrument(11.5).foregroundStyle(dim)
                Spacer()
                Picker("",selection:$code) {
                    Text(t("mapClimateAuto")).tag(ClimateZone?.none)
                    ForEach(ClimateZone.Group.allCases,id:\.self){g in
                        SwiftUI.Section(t("zone"+g.rawValue)) {
                            ForEach(ClimateZone.allCases.filter{$0.group==g},id:\.self){band in
                                Text(band.rawValue+"  "+t(band.climateKey)).tag(Optional(band))
                            }
                        }
                    }
                }.labelsHidden().fixedSize(horizontal:false,vertical:true).frame(maxWidth:155)
            }
            if code==nil {Text(zone.rawValue+"   "+t(zone.climateKey)).instrument(12)}
            GeometryReader {g in
                let w=g.size.width/12
                Canvas{context,size in
                    var line=Path()
                    for j in 0..<12 {
                        let d=Float(j)*365/12+15
                        let temp=page.mean+page.amplitude*(2*page.summer(d)-1)
                        let measure=page.moisture(d)*page.stormFrequency*sqrt(rain)
                        let x=CGFloat(j)*w
                        let h=size.height*CGFloat(min(0.95,measure*1.07))
                        let bar=CGRect(x:x+1.5,y:size.height-h,width:max(1,w-3),height:h)
                        let color:Color=temp<0 ? .white:StudioPalette.sky
                        context.fill(Path(roundedRect:bar,cornerRadius:2),with:.color(color.opacity(index==j ? 0.96:0.43)))
                        let y=size.height*CGFloat(1-clamp((temp+40)/82,0.04,0.98))
                        let p=CGPoint(x:x+w/2,y:y)
                        if j==0 {line.move(to:p)}else{line.addLine(to:p)}
                        if j==index {context.fill(Path(ellipseIn:CGRect(x:p.x-3,y:y-3,width:6,height:6)),with:.color(StudioPalette.amber))}
                    }
                    context.stroke(line,with:.color(StudioPalette.amber),lineWidth:1.65)
                }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged{v in
                    if w>0 {month=clamp(Int(v.location.x/w),0,11)}
                })
            }.frame(height:51)
            HStack(spacing:4) {
                Text(t("monthShort"+String(index+1))).instrument(11.5)
                Spacer()
                Text(String(format:"%.1f °C",temp)).foregroundStyle(StudioPalette.amber)
                Spacer()
                Label(t(water<0.22 ? "drySeason":water>0.54 ? "wetSeason":"mildSeason"),systemImage:temp<0 ? "snowflake":"drop.fill")
                    .foregroundStyle(StudioPalette.sky)
            }.instrument(11.5)
        }.padding(9).recess(10).help(t("climateChart"))
    }
}
