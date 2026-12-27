import SwiftUI
import simd

enum Abatement:String,CaseIterable,Codable,Sendable {
    case stackScrubbers,soilContainment,effluentCleanup,noiseControl
    var layer:ServiceLayer {
        switch self {
        case .stackScrubbers:.airQuality
        case .soilContainment:.soilQuality
        case .effluentCleanup:.waterQuality
        case .noiseControl:.noiseLevel
        }
    }
    // Factors are game balance values applied to the remaining source
    // after on-site engineering and before transport between cells.
    var residual:Float {
        switch self {
        case .stackScrubbers:0.38
        case .soilContainment:0.34
        case .effluentCleanup:0.22
        case .noiseControl:0.41
        }
    }
    var daily:Int64 {
        switch self {
        case .stackScrubbers:480
        case .soilContainment:360
        case .effluentCleanup:520
        case .noiseControl:260
        }
    }
}

struct EnvironmentalPolicy:Sendable {
    let city:Set<Abatement>
    let districts:[Set<Abatement>]
    let coverage:DistrictMap?
    init(_ town:Town) {
        let all=town.council?.abatement ?? []
        city=all
        districts=town.districts.map{all.union($0.abatement ?? [])}
        coverage=town.coverage
    }
    init(){city=[];districts=[];coverage=nil}
    func measures(_ id:Int)->Set<Abatement> {
        districts.indices.contains(id) ? districts[id]:city
    }
    func factors(_ id:Int)->V4 {
        let set=measures(id)
        func residual(_ k:Abatement)->Float {set.contains(k) ? k.residual:1}
        return V4(residual(.stackScrubbers),residual(.soilContainment),residual(.noiseControl),residual(.effluentCleanup))
    }
    func at(_ p:V2)->V4 {
        if let id=coverage?.cells[DistrictMap.key(p)] {return factors(Int(id))}
        return factors(0)
    }
    func dailyCost(_ site:Lot)->Int64 {
        let rules=measures(site.district)
        guard !rules.isEmpty,site.active else{return 0}
        return rules.reduce(Int64.zero){$0+$1.daily}
    }
}

struct EnvironmentalOrdinances:View {
    @ObservedObject var s:Studio
    let id:Int?
    private var h:HUD {HUD(s:s)}
    private var town:Town {s.city.town}
    private var local:Set<Abatement> {
        if let id {return town.districts[id].abatement ?? []}
        return town.council?.abatement ?? []
    }
    private func setting(_ item:Abatement,_ inherited:Bool)->Binding<Bool> {
        Binding(get:{inherited || local.contains(item)},set:{on in
            var rules=local
            if on {rules.insert(item)}else{rules.remove(item)}
            s.adopt(.environment(id,local,rules))
        })
    }
    var body:some View {
        VStack(alignment:.leading,spacing:11) {
            h.title("environmentLaw","leaf.fill")
            Text(s.text("abatementGuide")).font(.caption).foregroundStyle(dim).fixedSize(horizontal:false,vertical:true)
            ForEach(Abatement.allCases,id:\.self){item in
                let inherited=id != nil && town.council?.abatement?.contains(item)==true
                VStack(alignment:.leading,spacing:6) {
                    h.feature(item.rawValue,setting(item,inherited)).disabled(inherited)
                    HStack{
                        Text("−"+h.percent(1-item.residual)+"   ·   ₣ "+h.value(Float(item.daily)/100,1))
                        Spacer()
                        if inherited {Text(s.text("cityMandate"))}
                        h.chip(item.layer.title,s.activeLayer==item.layer){s.pickInformation(item.layer)}
                    }.font(.caption).foregroundStyle(dim)
                }.padding(8).recess(10)
            }
            HStack{
                h.chip("windFieldMap",s.activeLayer == .windField){s.pickInformation(.windField)}
                h.chip("emissionMap",s.activeLayer == .cleanliness){s.pickInformation(.cleanliness)}
            }
        }
    }
}
