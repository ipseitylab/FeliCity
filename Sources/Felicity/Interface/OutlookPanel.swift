import SwiftUI
import simd

extension CitySense {
    var tint:Color {switch self{case .opportunity:StudioPalette.aqua;case .wellBeing:StudioPalette.amber;case .security:StudioPalette.sky}}
}
extension Studio {
    func showSense(_ sense:CitySense,district:Int?=nil) {
        if city.town.outlook==nil || city.town.business==nil {city.town.recordOutlook(built.streets)}
        if tool != .manage || page != 5 {changeManagement(5)}
        engineer.survey=sense;engineer.area=district;engineer.business=false
        panel=true
    }
}
struct SenseStrip:View {
    @ObservedObject var s:Studio
    let values:V3?
    var district:Int?
    var top=false
    var compact=false
    var body:some View{
        HStack(spacing:top ? (compact ? 4:10):7){
            ForEach(CitySense.allCases,id:\.self){m in
                let score=values.map{Int(($0[m.index]*100).rounded())}
                let value=score.map{"\($0)%"} ?? "—"
                Button{s.showSense(m,district:district)}label:{
                    VStack(alignment:top ? .leading:.center,spacing:3){
                        Text(s.text(m.rawValue)).font(.system(size:top ? 10.8:11.6,weight:.medium))
                            .foregroundStyle(dim).lineLimit(1).minimumScaleFactor(0.72)
                        HStack(spacing:3){
                            Image(systemName:m.symbols).font(.system(size:top ? 10:13,weight:.bold)).foregroundStyle(m.tint)
                            Text(value).instrument(top ? 12.6:14,weight:.bold).lineLimit(1).minimumScaleFactor(0.75)
                        }
                        if !top {
                            GeometryReader{p in
                                Capsule().fill(m.tint.opacity(0.12))
                                    .overlay(alignment:.leading){Capsule().fill(m.tint).frame(width:p.size.width*CGFloat(score ?? 0)/100)}
                            }.frame(height:3)
                        }
                    }
                    .padding(.horizontal,top ? 0:8).padding(.vertical,top ? 0:9)
                    .frame(minWidth:top ? (compact ? 45:58):nil,maxWidth:top ? (compact ? 55:77):.infinity)
                    .background{if !top{RoundedRectangle(cornerRadius:10).fill(m.tint.opacity(0.087))}}
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(s.text(m.rawValue)+" "+value).help(s.text(m.rawValue)+" · "+s.text("showSense"))
            }
        }
    }
}
struct PulseChart:View {
    let samples:[Float]
    let hue:Color
    var body:some View{
        Canvas{ctx,rect in
            let h=rect.height-8
            func point(_ i:Int,_ v:Float)->CGPoint{
                CGPoint(x:4+CGFloat(i)/CGFloat(max(1,samples.count-1))*(rect.width-8),y:4+h*CGFloat(1-v))
            }
            for y in [CGFloat(0),0.5,1] {
                var line=Path()
                line.move(to:CGPoint(x:0,y:4+h*y));line.addLine(to:CGPoint(x:rect.width,y:4+h*y))
                ctx.stroke(line,with:.color(.white.opacity(0.15)),style:StrokeStyle(lineWidth:0.6,dash:[3,4]))
            }
            var path=Path()
            for (i,v) in samples.enumerated() {
                let p=point(i,v)
                if i==0 {path.move(to:p)}else{path.addLine(to:p)}
            }
            if let first=samples.first,let end=samples.last {
                let p=point(samples.count-1,end)
                var area=path
                area.addLine(to:point(samples.count-1,0));area.addLine(to:point(0,0));area.closeSubpath()
                ctx.fill(area,with:.linearGradient(Gradient(colors:[hue.opacity(0.28),hue.opacity(0.02)]),
                                                   startPoint:point(0,max(first,end)),endPoint:point(0,0)))
                ctx.stroke(path,with:.color(hue),lineWidth:2)
                ctx.fill(Path(ellipseIn:CGRect(x:p.x-3,y:p.y-3,width:6,height:6)),with:.color(hue))
            }
        }.frame(height:61)
    }
}

struct OutlookPanel:View {
    @ObservedObject var s:Studio
    var sense:CitySense{s.engineer.survey ?? .wellBeing}
    var report:CommunitySurvey{s.city.town.outlook ?? CommunitySurvey()}
    private func t(_ key:String)->String{s.text(key)}
    private func percentage(_ x:Float)->String{String(format:"%.1f%%",x*100)}
    @ViewBuilder private func row(_ i:Int,_ v:Float)->some View{
        let weight=Int((sense.weights[i]*100).rounded())
        let tint=v<0.45 ? StudioPalette.coral:sense.tint
        VStack(alignment:.leading,spacing:4){
            HStack{
                Text(t(sense.factors[i])).instrument(12,weight:.semibold).lineLimit(1).minimumScaleFactor(0.7)
                Text("· \(weight)%").instrument(10).foregroundStyle(dim)
                Spacer()
                Text(percentage(v)).instrument(12,weight:.bold).foregroundStyle(tint)
            }
            GeometryReader{p in
                Capsule().fill(tint.opacity(0.13)).overlay(alignment:.leading){
                    Capsule().fill(tint).frame(width:CGFloat(clamp(v,0,1))*p.size.width)
                }
            }.frame(height:4)
        }
    }
    private var selector:some View{
        Picker("",selection:$s.engineer.area) {
            Text(t("cityOutlook")).tag(Int?.none)
            ForEach(s.city.town.districts.indices,id:\.self){i in Text(s.districtName(i)).tag(Optional(i))}
        }.labelsHidden()
    }
    var body:some View{
        let r=report.result(s.engineer.area)
        let values=r.scores.values
        let data=report.history(s.engineer.area,sense:sense)
        let current=values[sense.index]
        let factors=r.scores[sense]
        let hud=HUD(s:s)
        VStack(alignment:.leading,spacing:10){
            HStack{
                selector
                Spacer()
                Label(r.residents.formatted(),systemImage:"person.2.fill").instrument(11).foregroundStyle(dim)
                BadgeButton(symbol:"person.text.rectangle",title:t("selectResident")){s.engineer.survey=nil}
            }
            Picker("",selection:$s.engineer.business){
                Text(t("residentExperience")).tag(false)
                Text(t("businessClimate")).tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            if s.engineer.business,let climate=s.city.town.business {
                ClimatePanel(s:s,climate:climate)
            }else {
            SenseStrip(s:s,values:r.residents>0 ? values:nil,district:s.engineer.area)
            if r.residents==0 {
                Text(t("surveyEmpty")).foregroundStyle(dim).font(.caption)
            }else{
                VStack(alignment:.leading,spacing:9){
                    HStack {
                        Label(t(sense.rawValue),systemImage:sense.symbols).foregroundStyle(sense.tint)
                        Spacer()
                        if let start=data.first,data.count>1 {
                            Text(String(format:"%+.1f",(current-start)*100)+" "+t("scorePoints"))
                                .instrument(11,weight:.bold).foregroundStyle(current>=start ? accent:StudioPalette.coral)
                        }
                    }
                    if data.count>1 {
                        PulseChart(samples:data+[current],hue:sense.tint)
                        HStack {
                            Text("\(data.count) "+t("pastDays"));Spacer();Text(t("nowScore")+"  "+percentage(current))
                        }.instrument(11).foregroundStyle(dim)
                    }
                    ForEach(0..<4,id:\.self){i in row(i,factors[i])}
                    Text(t("outlookWeights")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
                }.padding(12).recess(12)
                hud.title("wardComparison","map")
                ForEach(report.districts.indices.filter{report.districts[$0].residents>0},id:\.self){i in
                    let ward=report.districts[i]
                    Button{
                        s.engineer.area=i
                    }label:{
                        HStack {
                            Text(s.districtName(i)).lineLimit(1)
                            Spacer()
                            Text(ward.residents.formatted()).foregroundStyle(dim)
                            Text(percentage(ward.scores.values[sense.index])).foregroundStyle(sense.tint)
                        }.instrument(12).padding(8)
                    }.buttonStyle(TouchPoint(on:s.engineer.area==i))
                }
            }
            hud.workforcePanel
            }
        }
    }
}
