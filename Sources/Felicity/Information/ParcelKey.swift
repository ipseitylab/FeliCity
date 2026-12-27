import SwiftUI
import simd

extension Studio {
    var samplingMap:Bool {(activeLayer.economic || activeLayer.survey) && sampleMap}
    func sampleSite(_ point:V2) {
        guard samplingMap else{return}
        mapPin=point
        version &+= 1
    }
    func locateEconomicSite(){
        let t=city.town
        if information == .geology {
            let survey=ResourceSurvey(city.land)
            let c=city.rig.camera.focus.plane
            var best:V2?,merit:Float=0
            let x=Int(floor(c.x/ResourceSurvey.pitch)),y=Int(floor(c.y/ResourceSurvey.pitch))
            for j in y-5...y+5 {for i in x-5...x+5 {
                let p=survey.vein(i,j)
                guard simd_reduce_max(abs(p.center))<16350,city.land.depth(p.center)<0.3 else{continue}
                let score=p.grade/(1+distance(c,p.center)/1150)
                if score>merit{merit=score;best=p.center}
            }}
            if let best {mapPin=best;jumpTo(best,range:503)}
            return
        }
        var best:Float = -1,point:V2?
        for (i,l) in t.lots.enumerated() {
            if information == .provision && !l.trading {continue}
            let score:Float
            switch information {
            case .parcelPrice:score=t.price(at:i).index
            case .provision:score=1-l.supplyHealth
            default:score=1-t.environment.local(l.center).healthy
            }
            if score>best {point=l.center;best=score}
        }
        if let point {mapPin=point;jumpTo(point,range:427)}
    }
}
extension Deposit {
    var legend:Int {
        [0x939b9a,0xfdd244,0x4ae260,0xfb773a,0xcd7df5,0xeee5d8,0x37d7fb][Int(rawValue)]
    }
}
struct ParcelKey:View {
    @ObservedObject var s:Studio
    private var h:HUD {HUD(s:s)}
    private var town:Town {s.city.town}
    private func t(_ name:String)->String{s.text(name)}
    private func delta(_ key:String,_ value:Float)->some View {
        HStack{
            Text(t(key)).foregroundStyle(dim)
            Spacer()
            Text(String(format:"%+.2f",value)).monospacedDigit()
                .foregroundStyle(value<0 ? StudioPalette.coral:accent)
        }.instrument(11.5)
    }
    private func price(_ p:V2,_ i:Int?)->some View {
        let estimate=i.map{town.price(at:$0)} ?? ParcelValue(town.environment.local(p))
        return VStack(spacing:6) {
            LinearGradient(colors:[swatch(0x254487),swatch(0x34d9c3),swatch(0xffdf63)],startPoint:.leading,endPoint:.trailing)
                .frame(height:6).clipShape(Capsule())
            HStack{
                Text("1,080");Spacer();Text("3,024");Spacer();Text("4,968+")
            }.instrument(10.5).foregroundStyle(dim)
            HStack {
                Text("₣ \(estimate.price.formatted()) / m²").instrument(16,weight:.bold)
                Spacer()
                Text(h.value(estimate.index,2)+"×").instrument(13,weight:.semibold).foregroundStyle(accent)
            }
            delta("baseEstimate",estimate.ground)
            delta("localConnections",estimate.access)
            delta("publicAmenity",estimate.services)
            if i != nil {delta("occupancyPremium",estimate.occupancy)}
            delta("environmentCost",-estimate.burden)
        }
    }
    private func resources(_ p:V2)->some View {
        let sample=ResourceSurvey(s.city.land).sample(p)
        return VStack(alignment:.leading,spacing:7) {
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],alignment:.leading,spacing:6) {
                ForEach(Deposit.allCases.filter{$0 != .none},id:\.self){type in
                    HStack(spacing:6) {
                        Circle().fill(swatch(type.legend)).frame(width:9,height:9)
                        Text(t(type.label)).instrument(11.5,weight:type==sample.kind ? .bold:.regular)
                    }
                }
            }
            if sample.kind != .none {
                h.row(sample.kind.label,h.percent(sample.grade),swatch(sample.kind.legend))
                let well=sample.kind == .aquifer
                h.row(well ? "wellBoost":"yieldBonus",h.value(1+sample.grade*(well ? 1:0.8),2)+"×")
                if !well {
                    let chain=Product.allCases.filter{sample.kind.supplies($0)}.map{t($0.rawValue)}
                    Text(chain.joined(separator:" · ")).font(.caption).foregroundStyle(dim)
                }
            }else{Text(t("noDepositHere")).font(.caption).foregroundStyle(dim)}
        }
    }
    @ViewBuilder private func delivery(_ i:Int?)->some View {
        if let i,town.lots[i].trading || town.lots[i].housing>0 {
            let lot=town.lots[i]
            h.row("provisionRating",h.percent(town.provisionRating(at:i)),accent)
            if lot.housing>0 {
                h.row("homeOutlay",h.money(lot.settlement?.consumption ?? 0))
                if let district=town.exchange.posted?.districtSales?[lot.district] {
                    h.row("districtTrade",h.percent(district.capture))
                    h.row("foodRetention",h.percent(district.foodShare))
                }
                if let j=town.neighbourhoodShop(i) {
                    let shop=town.lots[j]
                    Button {
                        s.mapPin=shop.center;s.jumpTo(shop.center,range:312)
                    }label:{
                        HStack{
                            Image(systemName:"storefront")
                            Text("#\(shop.id) · "+t(shop.product.rawValue))
                            Spacer()
                            Text("\(shop.stock[shop.product] ?? 0)")
                            Image(systemName:"scope")
                        }.instrument(11.5).padding(6)
                    }.buttonStyle(TouchPoint(on:false,hue:accent)).help(t("inspectShelf"))
                }else {Text(t("shopNoAccess")).font(.caption).foregroundStyle(dim)}
            }
            if lot.trading {
                h.row("zoneProduct",t(lot.product.rawValue),accent)
                if let f=lot.enterprise {
                    h.row("ordersFilled","\(f.fulfilled) / \(f.orders)")
                    h.row("receivedStock",String(f.received ?? 0))
                    h.row("sentWholesale",String(f.dispatched ?? 0))
                    if lot.storefront || (f.counter ?? 0)>0 {
                        h.row("counterVolume","\(f.counter ?? 0) / \(f.missed ?? 0)")
                    }
                }
                if lot.provision && !lot.recipe.isEmpty {
                    Text(lot.recipe.map{t($0.rawValue)}.joined(separator:" + ")+" → "+t(lot.product.rawValue)).font(.caption)
                }
                h.row("shelfOnHand",String(lot.stock[lot.product] ?? 0))
            }
        }else{Text(t("findProduction")).font(.caption).foregroundStyle(dim)}
    }
    var body:some View {
        let p=s.mapPin ?? s.viewRig.camera.focus.plane
        let i=town.lot(at:p,range:14)
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Button{s.sampleMap.toggle()}label:{
                    Label(t(s.samplingMap ? "sampleActive":"pickSample"),systemImage:"scope").instrument(11.5)
                        .frame(minHeight:25).padding(.horizontal,8)
                }.buttonStyle(TouchPoint(on:s.samplingMap,hue:accent))
                Spacer()
                Text(i.map{"#\(town.lots[$0].id)"} ?? t("vacantParcel")).instrument(11.5).foregroundStyle(dim)
                if s.mapPin != nil {BadgeButton(symbol:"arrow.uturn.backward",title:t("releaseSample"),extent:23){s.mapPin=nil}}
            }
            switch s.information {
            case .parcelPrice:price(p,i)
            case .geology:resources(p)
            case .provision:delivery(i)
            default:
                let field=town.environment.local(p)
                h.row("soundPressure",h.value(field.soundLevel)+" dB")
                h.row("airPollutants",h.value(field.pollution.x,3))
                h.row("groundPollution",h.value(field.pollution.y,3))
                h.row("groundTaint",h.value(field.pollution.z,3))
            }
            Text(t(s.samplingMap ? "tapForPrice":"sampleIdle")).font(.caption).foregroundStyle(dim)
        }
    }
}

