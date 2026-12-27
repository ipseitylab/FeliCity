import SwiftUI
import simd
import FelicityContracts

struct HydraulicsSelection {
    var placing=false
    var id:Int?
    var type:WaterControl = .spring
    var rate:Float=420
    var crest:Float=4
    var gate:Float=0.55
    var power:Int?
    var active=true
}
extension Studio {
    func waterGesture(_ a:V2,_ b:V2) {
        if hydraulics.type == .spillway && !(12...650).contains(distance(a,b)) {toast("dikeHint");return}
        let sites=city.land.devices
        let identity=hydraulics.id ?? ((sites.map(\.id).max() ?? 0)+1)
        let work=WaterWorks(id:identity,type:hydraulics.type,start:a,end:hydraulics.type == .spillway ? b:a,radius:radius,
                            rate:hydraulics.rate,crest:hydraulics.crest,opening:hydraulics.gate,energy:hydraulics.power,operating:hydraulics.active)
        changeWater(work)
    }
    func selectWater(_ item:WaterWorks?) {
        hydraulics.id=item?.id
        if let site=item {
            hydraulics.type=site.type;hydraulics.rate=site.rate;hydraulics.crest=site.crest
            hydraulics.power=site.energy;hydraulics.gate=site.opening;hydraulics.active=site.operating;radius=site.radius
        }
    }
    func changeWater(_ placement:WaterWorks?){
        var candidate=city
        let old=city.land.devices
        let prior=old.first{$0.id==hydraulics.id}
        if let id=hydraulics.id {candidate.land.devices.removeAll{$0.id==id}}
        if let next=placement {
            guard next.valid,candidate.land.devices.count<512 else{toast("capacity");return}
            guard candidate.land.territory.owns(from:next.start,to:next.end,margin:next.radius),
                  next.type != .spillway || (city.land.territory.owns(next.forebay,margin:next.radius) && city.land.territory.owns(next.tailrace,margin:next.radius)) else{toast("tileBoundary");return}
            candidate.land.devices.append(next)
        }
        do {
            var bill:Int64=0
            if let structure=placement,prior == nil || prior?.start != structure.start || prior?.end != structure.end {
                bill=Int64(150000+distance(structure.start,structure.end)*19000+structure.rate*1.4)
            }
            try candidate.town.pay(bill)
            let updated=try Geometry(candidate,net:built.net)
            let edit=Edit(hydraulics:(old,candidate.land.devices),delta:candidate.town.balance-city.town.balance)
            try history.push(edit)
            city=candidate;built.geometry=updated;edited();selectWater(placement)
        }catch{toast(local(error))}
    }
}
extension HUD {
    var hydraulicPanel:some View {
        let h=s.hydraulics
        let list=s.city.land.devices
        let selected=list.first{$0.id==h.id}
        return VStack(alignment:.leading,spacing:11){
            Picker(t("installation"),selection:Binding(get:{h.id ?? 0},set:{id in s.selectWater(list.first{$0.id==id})})){
                Text(t("addHydraulic")).tag(0)
                ForEach(list,id:\.id){v in Text("#\(v.id) · "+t(v.type.rawValue)).tag(v.id)}
            }.labelsHidden()
            choice("installation",WaterControl.allCases,binding:$s.hydraulics.type)
            slider("radius",$s.radius,5...160,1)
            let spill=h.type == .spillway
            let extent:Float=spill ? 1_000_000:50_000
            slider("cubicRate",$s.hydraulics.rate,0...extent,spill ? 1000:20," m³/h")
            if spill || h.type == .spring || h.type == .tideGate {
                slider("crestHeight",$s.hydraulics.crest,-10...150,0.25)
            }
            if spill || h.type == .tideGate {
                slider("gateOpen",$s.hydraulics.gate,0...1,0.05,"")
            }
            if spill {
                Picker(t("turbineConnect"),selection:$s.hydraulics.power){
                    Text(t("disconnected")).tag(Int?.none)
                    ForEach(town.lots.filter{$0.kind == .power && $0.engineer.generator == .hydroelectric},id:\.id){l in
                        Text(t("power")+" #\(l.id)").tag(Optional(l.id))
                    }
                }
            }
            feature("operatePump",$s.hydraulics.active)
            Text(t(spill ? "dikeHint":"waterAddHint")).font(.caption).foregroundStyle(dim)
            if let v=selected {
                row("netWater",value(Float(v.lastVolume),3)+" m³")
                if v.type == .spillway {row("hydroOutput",value(v.lastOutput,2)+" kW")}
                HStack{
                    chip("updateHydraulic",true){s.waterGesture(v.start,v.end)}
                    chip("locateTap",false){s.jumpTo(v.midpoint,range:380)}
                    chip("erase",false){s.changeWater(nil)}
                }
            }
        }
    }
}
