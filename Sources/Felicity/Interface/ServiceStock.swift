import SwiftUI

struct ServiceStock:View {
    @ObservedObject var s:Studio
    var line:Line?
    var edit=true
    private func t(_ k:String)->String{s.text(k)}
    private var h:HUD {HUD(s:s)}
    private var town:Town {s.city.town}
    private var mode:TransitKind {line?.mode ?? s.lineType}
    private var depot:Int? {line != nil ? line?.configuration.depot:s.transit.draftBase}
    private var site:Lot? {
        guard let depot,mode.duty != nil else{return nil}
        return town.lots.first{$0.id==depot}
    }
    private var request:Line {
        if let line{return line}
        var request=Line(id:town.availableLineID ?? town.lineID,mode:mode,stops:s.stops)
        request.fleet=LineFleet(depot:depot,vehicle:s.transit.draftBody)
        return request
    }
    private var automatic:Bool {line?.route==nil && mode.duty != nil && mode.choices.count>1}
    private var candidate:Binding<TransitBody?>{
        Binding(get:{
            let pinned=request.fleet?.vehicle
            return automatic ? pinned:(pinned ?? mode.choices[0])
        },set:{body in
            if line==nil {s.transit.draftBody=body}
            else{s.transitEdit{l in
                var c=l.configuration;c.vehicle=body;c.seats=nil;c.consist=nil;l.fleet=c;l.allocatedBody=nil
            }}
        })
    }
    private var garage:Binding<Int?>{
        Binding(get:{depot},set:{key in
            if line==nil {s.transit.draftBase=key}
            else{s.transitEdit{l in var c=l.configuration;c.depot=key;l.fleet=c}}
        })
    }
    private func title(_ b:TransitBody)->String {
        var name=t("vehicle_"+b.rawValue)
        if b == .cityBus || b == .batteryBus || b == .intercityBus {name+=" · 12 m"}
        if b == .commuter {name+=" · 160 km/h"}
        return name
    }
    private func illustration(_ v:VehicleModel,_ bodyType:TransitBody,_ allocation:StockAllocation)->some View {
        let paint:FleetPaint=mode == .taxi ? .cityTaxi:v == .rescueRotor ? v.portraitPaint:.civicTransit
        let tint=line.map{swatch($0.paint)} ?? StudioPalette.sky
        let power=bodyType == .batteryBus || bodyType == .trolleybus ? PowerSource.batteryDrive:v.power
        let speed=Int(min(v.topSpeed,bodyType.speed*3.6).rounded())
        return HStack(spacing:9) {
            Button {s.exhibit = .vehicle(v,paint)}label:{
                ZStack{
                    LightTable(tint:tint,selected:true)
                    ModelArt(v,paint).equatable().scaleEffect(1.16)
                    Image(systemName:"view.3d").font(.system(size:10,weight:.medium))
                        .padding(4).background(ink.opacity(0.64),in:Circle()).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).padding(5)
                }.frame(width:126,height:99).clipShape(RoundedRectangle(cornerRadius:10))
            }.buttonStyle(.plain).accessibilityLabel(t("garageLookup")).help(t("garageLookup"))
            Button{
                if edit && mode.choices.count>1 {stockField.open()}
                else{s.exhibit = .vehicle(v,paint)}
            }label:{
                VStack(alignment:.leading,spacing:6){
                    Text(title(bodyType)).instrument(12,weight:.bold)
                    if mode == .taxi {
                        Label("\(allocation.count)  "+t("serviceTaxi"),systemImage:"car.fill").instrument(11)
                    }else{
                        Label("\(line?.seatCount ?? bodyType.seats)   ·   \(speed) km/h",systemImage:"person.2.fill")
                            .instrument(11).foregroundStyle(StudioPalette.sky)
                    }
                    Text(t(power.rawValue)+(mode.rail ? "   ·   × \(line?.consist ?? bodyType.cars)":""))
                        .instrument(11).foregroundStyle(dim)
                    if edit && mode.choices.count>1 {
                        Label(t("changeModel"),systemImage:"square.grid.2x2.fill")
                            .instrument(11).foregroundStyle(accent)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.padding(7).recess(13)
    }
    @ViewBuilder private func depots(_ role:FleetDuty)->some View {
        let sites=town.lots.filter{$0.kind == .station || role == .taxiDuty && $0.kind == .taxiStand}
        HStack(spacing:6) {
            ChoiceField(s,t("serviceBase"),hint:t("choiceGarage"),selection:garage,
                        choices:[Int?.none]+sites.map{Optional($0.id)}){id in
                guard let id else{return GameOption(t("serviceAnyBase"),"arrow.triangle.branch",t("serviceAutoDetail"))}
                guard let l=sites.first(where:{$0.id==id}) else{return GameOption(t("serviceGone")+" #\(id)","exclamationmark.triangle")}
                let count=town.models(role,at:l).count
                return GameOption(s.vehicleName(l),"car.2.fill",t("playMotors")+" × \(count)",art:l.asset?.id,hue:role.color,badge:"#\(id)")
            }
            BadgeButton(symbol:"car.2.fill",title:t("serviceAt"),extent:29){
                s.showGarage(site,task:role)
            }
        }
    }
    var stockField:ChoiceField<TransitBody?>{
        ChoiceField(s,t(line==nil ? "serviceBody":"vehicleChoice"),hint:t("serviceBrowse"),selection:candidate,
                    choices:(self.automatic ? [TransitBody?.none]:[])+self.mode.choices.map{Optional($0)}){stock in
            guard let stock else{return GameOption(t("serviceAuto"),"wand.and.stars",t("serviceAutoDetail"))}
            let art=stock.rollingStock.map{StudioLight.portraitKey($0,$0 == .rescueRotor ? $0.portraitPaint:.civicTransit)}
            let capacity="\(stock.seats) "+t("passengerUnit")
            let detail=capacity+" · \(stock.ratedSpeed) km/h"
            return GameOption(title(stock),mode.choiceSymbol,detail,art:art,hue:mode.choiceHue,badge:capacity)
        }
    }
    var body:some View {
        let item=request
        let selection=town.allocation(item,seed:item.id,graph:s.built.streets)
        let kind=selection.body ?? item.body
        VStack(alignment:.leading,spacing:9){
            if let v=selection.model ?? kind.rollingStock {illustration(v,kind,selection)}
            if edit {
                if mode.choices.count>1 && (selection.model ?? kind.rollingStock)==nil {stockField}
                if let role=mode.duty,line?.route==nil {depots(role)}
            }
            if let issue=selection.issue {
                Label(t(issue.rawValue),systemImage:"exclamationmark.triangle.fill")
                  .font(.system(size:11.5,weight:.medium)).foregroundStyle(StudioPalette.amber)
                  .fixedSize(horizontal:false,vertical:true)
            }else if automatic && item.fleet?.vehicle==nil {
                Label(t("serviceAutoDetail"),systemImage:"wand.and.stars").font(.caption).foregroundStyle(dim)
                    .fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}
