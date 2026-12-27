import SwiftUI

@MainActor
struct GameBar:View {
    @ObservedObject var s:Studio
    let width:CGFloat
    private var compact:Bool {width<1200}
    private var town:Town {s.city.town}
    private var money:HUD {HUD(s:s)}
    private func t(_ k:String)->String{s.text(k)}
    @ViewBuilder private var cityMenu:some View {
        HStack(spacing:10) {
            Button {s.presentMenu()} label: {CivicMark().frame(width:32,height:32).contentShape(Rectangle())}
                .buttonStyle(.plain).accessibilityLabel(t("menuHome")).help(t("menuHome"))
            VStack(alignment:.leading,spacing:2) {
                Text(s.mapName).font(.system(size:15,weight:.bold,design:.rounded))
                    .lineLimit(1).allowsTightening(true).minimumScaleFactor(0.75)
                    .frame(minWidth:compact ? 103:126,maxWidth:compact ? 125:176,alignment:.leading)
                    .help(s.mapName)
                HStack(spacing:5){
                    Text(t("name")).tracking(0.16)
                    if s.dirty {Circle().fill(StudioPalette.amber).frame(width:4,height:4)}
                }.font(.system(size:11,weight:.semibold,design:.rounded)).foregroundStyle(Color.white.opacity(0.76))
            }.fixedSize()
            Menu {
            Button(t("menuHome")){s.presentMenu()}
            Button(t("menuSettings")){s.presentMenu(.settings)}
            Button(t("menuHelp")){s.presentMenu(.help)}
            Button(t("menuAssets")){s.presentMenu(.assets)}
            Divider()
            if !s.marks.isEmpty {
                Menu(t("quickViews")) {
                    ForEach(s.marks.indices,id:\.self){i in
                        Button(s.viewLabel(i)){s.restore(i)}
                    }
                }
                Divider()
            }
            Button(t("menuExplore")){s.presentMenu(.explore)}
            Button(t("mapStudio")){s.browseMaps()}
            Button(t("mapLandscape")){s.saveLandscape()}
            Divider()
            Button(t("new")){s.reset(sample:false)}
            Button(t("newSandbox")){s.makeSandbox()}
            Divider()
            Button(t("open")){s.open()};Button(t("save")){s.savePanel()}
            }label:{
                Image(systemName:"chevron.down").font(.system(size:12,weight:.bold))
                    .frame(width:25,height:30)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(t("file"))
        }
    }
    private var weather:some View {ClockFace(s:s)}
    private func indicator(_ name:String,_ value:String,_ symbol:String,_ hue:Color,page:Int)->some View {
        Button{s.changeManagement(page)}label:{
            HStack(spacing:7) {
                Image(systemName:symbol).font(.system(size:16,weight:.bold)).symbolRenderingMode(.hierarchical)
                    .foregroundStyle(hue).frame(width:27,height:28)
                    .background(hue.opacity(0.107),in:RoundedRectangle(cornerRadius:9))
                VStack(alignment:.leading,spacing:1){
                    Text(name).font(.system(size:10.5,weight:.medium)).foregroundStyle(dim).lineLimit(1)
                    Text(value).instrument(compact ? 13:14,weight:.bold)
                }
            }.fixedSize().contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private var metrics:some View {
        let gain=town.revenue-town.expenses
        let regime=try? town.treasury.regime
        let amount=regime == .founding ? t("foundingAid"):regime == .sandbox ? t("sandbox"):money.compactMoney(town.balance)
        let text=(gain>0 ? "+":"")+money.compactMoney(gain)
        let scores=town.outlook?.city.scores.values
        return HStack(spacing:compact ? 11:18){
            indicator(t("residents"),town.population.formatted(),"person.2.fill",StudioPalette.sky,page:5)
            Divider().frame(height:24)
            indicator(t("treasuryLabel"),amount,"banknote.fill",accent,page:0)
                .help(t(regime == .founding ? "foundingHint":regime == .sandbox ? "sandboxHint":"netPerDay"))
            if !compact {
                VStack(alignment:.leading,spacing:1) {
                    Text(t("netPerDay")).instrument(10,weight:.medium).foregroundStyle(dim)
                    Text(text).foregroundStyle(gain<0 ? StudioPalette.coral:accent).instrument(12)
                }.fixedSize()
            }
            Divider().frame(height:24)
            SenseStrip(s:s,values:town.population>0 ? scores:nil,top:true,compact:compact)
        }.padding(.horizontal,compact ? 11:15).frame(height:52).cockpit(17)
    }
    private var actions:some View {
        HStack(spacing:5){
            BadgeButton(symbol:"arrow.uturn.backward",title:t("undo")){s.move(true)}.disabled(!s.canUndo).opacity(s.canUndo ? 1:0.37)
            BadgeButton(symbol:"arrow.uturn.forward",title:t("redo")){s.move(false)}.disabled(!s.canRedo).opacity(s.canRedo ? 1:0.37)
            Divider().frame(height:18).padding(.horizontal,2)
            BadgeButton(symbol:"map.fill",title:t("landRegistry"),active:s.showAtlas){s.toggleMap()}
            BadgeButton(symbol:s.saving ? "hourglass":"square.and.arrow.down",title:t("save")){s.savePanel()}
            Menu {
                Button(t("open")){s.open()}
                Button(t("language")){s.switchLanguage()}
                Button(t("photo")){s.savePanel(photo:true)}
                Button(t("survey")){s.changeTool(.survey)}
                Divider()
                Button(t("showPanel")){s.panel.toggle()}
            }label:{
                Image(systemName:"ellipsis").font(.system(size:15,weight:.heavy)).frame(width:29,height:30)
                    .background(.white.opacity(0.076),in:RoundedRectangle(cornerRadius:9))
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(t("tools"))
        }.padding(.horizontal,10).frame(height:52).cockpit(17)
    }
    var body:some View {
        HStack(spacing:10){
            HStack(spacing:compact ? 10:15){
                cityMenu
                Divider().frame(height:26)
                weather
            }.padding(.horizontal,compact ? 13:15).frame(height:52).cockpit(17)
            Spacer(minLength:1)
            metrics
            Spacer(minLength:1)
            actions
        }.fixedSize(horizontal:false,vertical:true)
    }
}

@MainActor struct TimeControls:View {
    @ObservedObject var s:Studio
    var compact:Bool
    var body:some View {
        let label=String(format:s.speed<1 ? "%.1f×":"%.0f×",s.speed)
        HStack(spacing:6) {
            Button{s.paused.toggle()}label:{
                Image(systemName:s.paused ? "play.fill":"pause.fill").font(.system(size:14,weight:.bold))
                    .frame(width:33,height:33)
            }.buttonStyle(TouchPoint(on:true,hue:s.paused ? StudioPalette.amber:accent,radius:11))
                .help(s.text(s.paused ? "play":"pause"))
            if !compact {
                HStack(spacing:3) {
                    ForEach([Float(1),2,5],id:\.self){rate in
                        Button{s.speed=rate;s.paused=false}label:{
                            HStack(spacing:1){
                                ForEach(0..<(rate==1 ? 1:rate==2 ? 2:3),id:\.self){_ in
                                    Image(systemName:"arrowtriangle.right.fill").font(.system(size:8))
                                }
                            }.frame(width:rate==5 ? 32:25,height:30)
                        }.buttonStyle(TouchPoint(on:!s.paused && s.speed==rate,quiet:true)).help("\(Int(rate))×")
                    }
                }
            }
            Menu {
                ForEach([Float(0.1),0.5,1,2,5,10],id:\.self){v in
                    Button{s.speed=v;s.paused=false}label:{
                        Label(String(format:v<1 ? "%.1f×":"%.0f×",v),systemImage:s.speed==v ? "checkmark":"")
                    }
                }
            }label:{
                HStack(spacing:3){
                    Text(label).instrument(12.5)
                    Image(systemName:"chevron.down").font(.system(size:8,weight:.bold))
                }.frame(height:31)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(s.text("speed"))
        }.padding(.leading,8).padding(.trailing,11).frame(height:50).cockpit(17)
    }
}

@MainActor struct DemandControls:View {
    @ObservedObject var s:Studio
    var compact:Bool
    var body:some View {
        let r=s.city.town.exchange.demand ?? DemandCurve()
        let bars=[r.housing,r.retail,r.employment],tints=[StudioPalette.meadow,StudioPalette.sky,StudioPalette.amber]
        HStack(spacing:10) {
            Button{s.chooseCivic(.zoneUpgrade)}label:{
                HStack(spacing:8) {
                    HStack(alignment:.bottom,spacing:4) {
                        ForEach(0..<3,id:\.self){i in
                            Capsule().fill(.white.opacity(0.08)).frame(width:7,height:28)
                                .overlay(alignment:.bottom){Capsule().fill(tints[i]).frame(height:CGFloat(clamp(bars[i],0.085,1))*28)}
                        }
                    }
                    if !compact {
                        VStack(alignment:.leading,spacing:3) {
                            Text(s.text("zoningNeed")).instrument(11,weight:.medium)
                            Text(bars.map{String(Int($0*100))}.joined(separator:" · ")).instrument(10).foregroundStyle(dim)
                        }
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(s.text("zoningNeed"))
            Divider().frame(height:22)
            BadgeButton(symbol:"sidebar.left",title:s.text("showPanel"),active:!s.panel){s.panel.toggle()}
        }.padding(.leading,13).padding(.trailing,8).frame(height:50).cockpit(17)
    }
}
