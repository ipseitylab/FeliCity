import SwiftUI
import simd
import FelicityContracts

struct EngineerSelection:Sendable {
    var survey:CitySense?
    var business=false
    var climateFocus=BusinessFactor.law
    var area:Int?
    var band:UtilityBand = .electricity
    var assigned=false
    var tap=false
    var road:Int?
    var worker=false
    var person=0
    var query=""
    var observed:Int?
    var taxProduct:Product = .food
    var service:Use = .clinic
}
extension Studio {
    func operatePlant(_ change:(inout Engineering)->Void) {
        guard !busy,let i=siteIndex else{return}
        let before=city.town.lots[i]
        var after=before,p=before.engineer;change(&p)
        p.connectWater(before.kind,at:before.center,on:city.land)
        guard p.valid else{toast("capacity");return}
        after.plant=p
        guard before != after else{return}
        do {
            try history.push(Edit(sites:[before],after:[after],balanceChange:0))
            city.town.lots[i]=after
            canUndo=true;canRedo=false;dirty=true;version+=1
        }catch{toast(local(error))}
    }
    func pickTap(_ p:V2) {
        guard let i=siteIndex else {engineer.tap=false;return}
        let l=city.town.lots[i]
        guard distance(l.center,p)<=1200,city.land.territory.allows(p) else{toast("tapLocation");return}
        if city.land.depth(p)<0.08 {toast("tapLocation");return}
        operatePlant{$0.tap=p;$0.autoTap=false}
        engineer.tap=false
    }
    func pickConduits(_ p:V2) {
        guard let hit=city.plan.nearest(p,limit:44),let road=city.plan.roads.first(where:{$0.id==hit.road}) else{toast("pickRoad");return}
        engineer.road=road.id;roadID=road.id
    }

}
extension HUD {
    func choice<T>(_ key:String,_ values:T.AllCases,binding:Binding<T>)->some View
        where T:RawRepresentable & Hashable & CaseIterable,T.RawValue==String,T.AllCases:RandomAccessCollection {
        ChoiceField(s,t(key),selection:binding,choices:Array(values),card:cityOption)
    }
    func facility<T>(_ path:WritableKeyPath<Engineering,T>,_ l:Lot)->Binding<T> {
        Binding(get:{l.engineer[keyPath:path]},set:{v in s.operatePlant{$0[keyPath:path]=v}})
    }
    @ViewBuilder func plantPanel(_ l:Lot)->some View {
        let e=l.engineer
        let hydraulic=l.kind == .treatment || (l.kind == .waterworks && [.pump,.desalination].contains(e.intake))
        if [.power,.waterworks,.wind,.solar,.treatment,.heating,.telecom,.transformer,.garbage].contains(l.kind) {
            Divider()
            title("plantSettings","gauge.with.dots.needle.50percent")
            numeric("lineOutput",e.capacity,0...150,step:5,unit:"%"){v in s.operatePlant{$0.capacity=v}}
            if l.kind == .power || l.kind == .wind || l.kind == .solar {
                choice("generator",Generation.allCases,binding:facility(\.generator,l))
                if e.generator == .hydroelectric {row("hydroOutput",value(town.turbinePower?[l.id] ?? 0,0)+" kW")}
            }
            if l.kind == .power || l.kind == .transformer {
                numeric("transformer",e.transformer,0...150000,step:1000,unit:" kW"){v in s.operatePlant{$0.transformer=v}}
            }
            if l.kind == .waterworks {
                choice("intakeMode",Intake.allCases,binding:facility(\.intake,l))
                if e.intake == .storageTower {row("tankLevel",value(Float(l.delivery?.storage ?? 0)/1e6)+" m³")}
            }
            if l.kind == .treatment {choice("treatment",Treatment.allCases,binding:facility(\.treatment,l))}
            if l.kind == .heating {choice("heating",HeatingPlant.allCases,binding:facility(\.heating,l))}
            if l.kind == .telecom {radioPanel(l)}
            if l.kind == .garbage {choice("garbage",WasteFacility.allCases,binding:facility(\.waste,l))}
            if hydraulic || (e.generator == .oceanThermal && l.kind == .power) {
                chip(l.kind == .treatment ? "setOutfall":"setInlet",s.engineer.tap){s.engineer.tap.toggle()}
                if let p=e.tap {
                    row("intakePoint","\(Int(p.x)), \(Int(p.y)) m")
                    row("tapDepth",value(s.city.land.depth(p),2)+" m")
                    chip("followShore",e.automaticWater){s.operatePlant{$0.autoTap=true;$0.tap=nil}}
                }else{Text(t("noWetTap")).foregroundStyle(dim).font(.caption)}
            }
        }
        if let d=l.delivery {
            DisclosureGroup(t("networkHealth")){
                row("lowVoltage",percent(d.electric))
                row("potable",percent(d.water))
                row("waterPressure",percent(d.pressure))
                row("foulWater",percent(d.drain))
                row("districtHeat",percent(d.heat))
                if let kbps=d.fixedKbps,l.kind != .telecom {
                    let rate=kbps<1000 ? "\(kbps) kb/s":value(Float(kbps)/1000)+" Mb/s"
                    row("fixedService",rate+"  ·  "+percent(d.fixedAccess ?? 0))
                }
                if let net=d.network {connectionRows(net,power:d.electric)}
                else{row("networkCoverage",percent(d.signal))}
                let f=town.environment.local(l.center)
                row("soundPressure",value(f.soundLevel)+" dB")
                row("groundPollution",value(f.pollution.y,3))
                row("groundTaint",value(f.pollution.z,3))
                row("landPremium",value(town.lots.firstIndex(where:{$0.id==l.id}).map{town.price(at:$0).index} ?? f.amenity.x,2)+"×")
                row("temperature",value(f.climate.y)+" °C")
            }
        }
    }
    func exchange<T>(_ kp:WritableKeyPath<GridExchange,T>)->Binding<T> {
        Binding(get:{town.utilityContract[keyPath:kp]},set:{v in
            var current=town.utilityContract;current[keyPath:kp]=v
            s.city.town.treaties=current;s.version+=1;s.dirty=true
        })
    }
    var utilityPanel:some View{
        let selected=s.engineer.band
        let meter=town.reports ?? NetworkTotals()
        let report=meter[selected]
        let suffix=selected == .drinking || selected == .sewer ? " m³/h":selected == .telemetry ? " Mb/s":" kW"
        let contract=town.utilityContract
        func count(_ amount:Int64)->String {
            if selected == .telemetry && amount != 0 && abs(amount)<1000 {return "\(amount) kb/s"}
            return value(Float(Double(amount)/selected.unit),1)+suffix
        }
        return VStack(alignment:.leading,spacing:11){
            Picker(t("utility"),selection:$s.engineer.band){
                ForEach(UtilityBand.allCases,id:\.self){v in Text(t(v.title)).tag(v)}
            }.labelsHidden()
            GallerySources(s:s,band:selected)
            if selected == .telemetry,let net=meter.connectivity {cityConnections(net)}
            PanelRows {
                row("lineOutput",count(report.generated))
                row("systemDemand",count(report.requested))
                row("fulfilled",count(report.used),report.used<report.requested ? .orange:accent)
                row("losses",count(report.lost))
                row("inbound",count(report.imported))
                row("outbound",count(report.exported))
                if selected == .sewer {
                    row("stormCollection",count(meter.runoff ?? 0),StudioPalette.sky)
                    row("effluentRelease",count(meter.flushed))
                    row("tertiaryReuse",count(meter.reclaimed ?? 0),accent)
                }
            }
            PanelRows {
                row("bottlenecks",String(report.constrained))
                row("noFeed",String(report.unserved))
                row("residual",String(report.residual),report.residual != 0 ? .orange:accent)
            }
            Divider()
            title("integratedMains","point.topleft.down.to.point.bottomright.curvepath")
            let grid=s.built.streets.routing
            PanelRows {
                row("mainsLength",value(grid.trunkMetres/1000,2)+" km")
                row("mainsLinks",String(grid.links.count))
            }
            Text(t("autoMainsHint")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            if let id=s.engineer.road,let r=s.city.plan.roads.first(where:{$0.id==id}) {
                PanelRows {
                    row("roadID","#\(id)")
                    if let line=town.meters?.byRoad[id] {
                        row("peakLoading",percent(line.strain),line.strain>0.97 ? .orange:accent)
                        row("deliveredPeak",count([line.electric,line.drink,line.drain,line.heat,line.signal][selected.rawValue]))
                    }
                    let duct=r.section.pipes
                    row("gridHV",String(duct.high)+" kW")
                    row("lowVoltage",String(duct.low)+" kW")
                    row("waterBore","\(duct.diameter) mm")
                    row("sewerBore","\(duct.drain) mm")
                    row("districtHeat","\(duct.thermal) kW")
                    row("fibre","\(duct.fibre) Gb/s")
                }
            }
            Divider()
            title("interconnect","arrow.left.arrow.right")
            ChoiceField(s,t("borderRoad"),selection:exchange(\.road),
                        choices:[0]+self.s.built.streets.routing.exits.keys.sorted(),card:s.streetCard)
            if contract.road>0 {
                intSlider("buyPower",exchange(\.powerBuy),0...250000,1000," kW")
                intSlider("sellPower",exchange(\.powerSell),0...250000,1000," kW")
                intSlider("buyWater",exchange(\.waterBuy),0...5000,50," m³/h")
                intSlider("sellWaste",exchange(\.wasteExport),0...5000,50," m³/h")
            }
            Divider()
            title("basin","drop")
            PanelRows {
                row("pumpVolume",value(Float(meter.pumped)/1e6,3)+" m³")
                row("wellVolume",value(Float(meter.well)/1e6,3)+" m³")
                row("refill",value(Float(meter.infiltration)/1e6,3)+" m³")
                row("treated",value(Float(meter.processed)/1e6,3)+" m³")
                row("residual","\(meter.residual) mL")
            }
        }
    }
}
