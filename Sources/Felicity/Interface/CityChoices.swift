import SwiftUI
import simd

extension Product {
    var shelfKey:String {
        if digital {return "serviceProducts"}
        if industrialOnly {return "processedMaterials"}
        return switch self {
        case .grain,.livestock,.vegetables,.cotton,.timber,.coal,.ore,.oil,.stone,.fish:"rawMaterials"
        case .petrochemical,.plastic,.metal,.steel,.paper,.concrete,.lumber,.minerals,.textiles,.chemicals,.autoParts,.batteryPack,.microchip,.flour:"processedMaterials"
        case .software,.media,.rooms,.connectivity,.banking,.recreation,.autoService:"serviceProducts"
        default:"consumerGoods"
        }
    }
    var shelfIcon:String {
        switch self {
        case .grain:"leaf.fill"
        case .livestock:"hare.fill"
        case .vegetables:"carrot.fill"
        case .cotton:"cloud.fill"
        case .timber:"tree.fill"
        case .coal,.ore,.stone:"mountain.2.fill"
        case .oil:"drop.fill"
        case .fish:"fish.fill"
        case .petrochemical,.chemicals:"flask.fill"
        case .plastic:"waterbottle.fill"
        case .metal,.steel:"wrench.and.screwdriver.fill"
        case .paper:"doc.fill"
        case .concrete:"building.2.fill"
        case .lumber:"rectangle.split.3x1.fill"
        case .minerals:"diamond.fill"
        case .textiles:"tshirt.fill"
        case .food:"fork.knife"
        case .snacks:"birthday.cake.fill"
        case .beverage:"cup.and.saucer.fill"
        case .furniture:"sofa.fill"
        case .airframe,.flightElectronics,.launchVehicle,.launchService,.orbitalSatellite:"antenna.radiowaves.left.and.right"
        case .hullBlock,.marineDrive,.marineSystems,.merchantShip:"ferry.fill"
        case .novelDrug,.biologicDrug,.medicalDevice:"cross.case.fill"
        case .displayPanel:"display"
        case .opticalSensor:"camera.aperture"
        case .interactiveArt,.creativeIP,.soundtrack:"paintpalette.fill"
        case .marketData,.researchReport,.consulting,.policyAdvice:"chart.bar.doc.horizontal"
        case .mobileSettlement:"creditcard.fill"
        case .cloudCompute:"cloud.fill"
        case .gpuBoard,.gpuDesign,.foundationModel,.dataService,.researchService,.aiService,.chipIP,.silicaWafer,.logicDie,.dramChip,.nandChip,.computeModule,.vehicleControl,.electronics,.microchip:"memorychip.fill"
        case .flour:"bag.fill"
        case .bread:"birthday.cake.fill"
        case .preparedMeals:"takeoutbag.and.cup.and.straw.fill"
        case .autoParts:"gearshape.2.fill"
        case .batteryPack:"battery.100.bolt"
        case .electricCar:"car.fill"
        case .smartphone:"iphone"
        case .autoService:"wrench.and.screwdriver.fill"
        case .vehicle:"car.fill"
        case .medicine:"pills.fill"
        case .software:"desktopcomputer"
        case .media:"newspaper.fill"
        case .rooms:"bed.double.fill"
        case .banking:"banknote.fill"
        case .connectivity:"antenna.radiowaves.left.and.right"
        case .recreation:"ticket.fill"
        }
    }
}

extension Studio {
    func boulevard(_ kit:BoulevardKit)->GameOption {
        let road=kit.section
        let width=String(format:"%.1f m",road.half*2)
        let hint=text(kit.rawValue+"Idea")
        return GameOption(text(kit.rawValue),"road.lanes",hint,hue:StudioPalette.amber,
                          badge:width,search:kit.rawValue,road:road)
    }
    func roadChoices() {
        let all=BoulevardKit.allCases
        optionBook=ChoiceBook(text("cadKits"),hint:text("cadKitHelp"),items:all.map(boulevard),
                              current:all.firstIndex{$0.section==section}){[weak self] i in
            self?.closeOptions();self?.acceptSection(all[i].section)
        }
    }
    func useCard(_ u:Use,edition:BuildingEdition = .district)->GameOption {
        let asset=BuildingAsset(u,edition),group=u.group
        let size=asset.footprint
        let detail=text(asset.label)+" · \(Int(size.x)) × \(Int(size.y)) m"
        return GameOption(text(u.rawValue),group.symbol,detail,art:asset.id,group:text(group.label),
                          hue:swatch(group.color),search:u.rawValue)
    }
    func modelCard(_ v:VehicleModel)->GameOption {
        let key=StudioLight.portraitKey(v,v.portraitPaint)
        return GameOption(text(v.label),"car.fill",text(v.power.rawValue)+"  ·  "+String(format:"%.1f m",v.long),
                          art:key,group:text(v.group.rawValue),hue:StudioPalette.sky,badge:"\(Int(v.topSpeed)) km/h",search:String(describing:v))
    }
    func departmentCard(_ field:Specialty)->GameOption {
        let icon:String
        switch field {
        case .generalCare:icon="stethoscope"
        case .emergencyCare:icon="cross.case.fill"
        case .cardiology:icon="heart.fill"
        case .paediatrics:icon="figure.child"
        case .orthopaedics:icon="figure.walk"
        case .neuroscience:icon="brain.head.profile"
        case .oncology:icon="cross.vial.fill"
        case .obstetrics:icon="figure.2.and.child.holdinghands"
        case .surgicalCare:icon="bandage.fill"
        case .rehabilitation:icon="figure.roll"
        }
        return GameOption(text(field.rawValue),icon,text("startingTariff")+"  "+HUD(s:self).money(field.tariff),
                          hue:StudioPalette.aqua,search:field.code)
    }
    func facultyCard(_ subject:Subject)->GameOption {
        let icon:String
        switch subject {
        case .engineeringCourse:icon="gearshape.2.fill"
        case .lifeSciences:icon="leaf.fill"
        case .computing:icon="desktopcomputer"
        case .designStudio:icon="pencil.and.ruler.fill"
        case .humanities:icon="book.fill"
        case .urbanStudies:icon="building.2.crop.circle.fill"
        case .businessSchool:icon="chart.line.uptrend.xyaxis"
        case .performingArts:icon="theatermasks.fill"
        }
        let current=activeEstate?.kind ?? campus.kind
        return GameOption(text(subject.rawValue),icon,text("subjectAffinity"),hue:StudioPalette.lavender,
                          badge:"\(subject.affinity(current))%")
    }
    func marketCard(_ p:Product)->GameOption {
        let price=city.town.exchange.quotes?[p]?.price ?? p.value
        let inputs=p.ingredient
        let purpose=inputs.isEmpty ? text(p.shelfKey):inputs.map{text($0.rawValue)}.joined(separator:" + ")+" → "+text(p.rawValue)
        let hue:Color=switch p.shelfKey {
        case "rawMaterials":StudioPalette.meadow
        case "processedMaterials":StudioPalette.amber
        case "consumerGoods":StudioPalette.sky
        default:StudioPalette.lavender
        }
        return GameOption(text(p.rawValue),p.shelfIcon,purpose,group:text(p.shelfKey),hue:hue,
                          badge:HUD(s:self).money(price),search:p.rawValue)
    }
    func streetCard(_ id:Int)->GameOption {
        guard let street=built.streets.styles[id] else{return GameOption(text("disconnected"),"xmark.circle")}
        return GameOption(text(street.kind.key)+" #\(id)","road.lanes",String(format:"%.1f m",street.half*2),
                          hue:StudioPalette.amber,badge:"\(street.count) "+text("lanes"),road:street)
    }
}

extension HUD {
    func cityOption<T:RawRepresentable>(_ selected:T)->GameOption where T.RawValue==String {
        if let p=selected as? Product {return s.marketCard(p)}
        let raw=selected.rawValue
        let icon:String=switch raw {
        case "gasTurbine","boiler","oilPlant","geothermalHeat":"flame.fill"
        case "coalPlant","incineration","incinerator":"smoke.fill"
        case "nuclearPlant":"atom"
        case "windFarm","updraft":"wind"
        case "photovoltaic":"sun.max.fill"
        case "hydroelectric","oceanThermal","tideGate","desalination","spillway":"water.waves"
        case "geothermal","heatPump":"thermometer.medium"
        case "landfill","collectionDepot","pollutingOutlet":"trash.fill"
        case "recovery","sorting","ecoFilter":"arrow.3.trianglepath"
        case "transferStation","highwayGate":"truck.box.fill"
        case "freightTerminal","passengerRail":"tram.fill"
        case "airCorridor":"airplane"
        case "trashBoat","seaLane":"ferry.fill"
        case "powerTie":"bolt.fill"
        default:"drop.fill"
        }
        var detail="",badge=""
        if let generation=selected as? Generation {
            detail=generation.feed.map{t("inputFuel")+" · "+t($0.rawValue)} ?? t("generationConditions")
        } else if let route=selected as? ExternalMode {
            detail=t(route.goods ? "transportGoods":"gateType");badge=String(route.throughput)
        }
        return GameOption(t(raw),icon,detail,hue:selected is Generation ? StudioPalette.amber:StudioPalette.sky,badge:badge,search:raw)
    }
}
