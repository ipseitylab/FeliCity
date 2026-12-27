import Foundation
import simd

enum ServiceLayer:Int,Sendable,CaseIterable {
    case normal,police,fire,internet,calls,congestion,attainment,preschool,primary,junior,senior,bikeHire,parcelPrice,geology,cleanliness,provision
    case windField,airQuality,soilQuality,noiseLevel,waterQuality,waterFlow,groundwater,relief,supplier,customer,roadSurface,trafficLoad,parkingSpace,powerGrid,waterGrid,sewer,districtHeat,medical,burial,refuse,fireRisk,disaster,crime,welfare,transit,mail,leisure,tourism,outside,residential,commerce,industrial,offices,levels,profit,population,happiness,savings,vacancies,age,freight,knowledgeSites,creativeSites,smartDevices
    var economic:Bool {(12...15).contains(rawValue)}
    var survey:Bool {rawValue>=16}
    var environmental:Bool {(16...23).contains(rawValue)}
    var pollution:Bool {(16...21).contains(rawValue) || self == .cleanliness}
    var chain:Bool {self == .supplier || self == .customer}
    var roads:Bool {self == .congestion || self == .roadSurface || self == .trafficLoad}
    var needsGraph:Bool {roads || self == .freight || self == .outside || self == .transit}
    var wind:Bool {self == .windField || self == .airQuality}
    var intensity:Bool {
        switch self {
        case .population,.age,.savings,.levels,.vacancies,.trafficLoad,.relief,.groundwater,.freight,.outside,.tourism:return true
        default:return false
        }
    }
    static let groups:[(String,String,[Self])]=[
        ("civicMaps","square.grid.2x2.fill",basic),
        ("greenMaps","wind",[.windField,.airQuality,.soilQuality,.noiseLevel,.waterQuality,.waterFlow,.groundwater,.relief,.cleanliness,.geology]),
        ("mobilityMaps","truck.box.fill",[.supplier,.customer,.provision,.freight,.outside,.congestion,.trafficLoad,.roadSurface,.transit,.parkingSpace,.bikeHire]),
        ("publicMaps","bolt.fill",[.powerGrid,.waterGrid,.sewer,.districtHeat,.medical,.burial,.refuse,.fireRisk,.disaster,.crime,.police,.fire,.smartDevices]),
        ("socialMaps","person.3.fill",[.population,.age,.happiness,.savings,.welfare,.primary,.attainment,.leisure,.tourism,.internet,.calls,.mail]),
        ("economyMaps","building.2.fill",[.residential,.commerce,.knowledgeSites,.creativeSites,.industrial,.offices,.levels,.profit,.vacancies,.parcelPrice,.supplier,.customer])
    ]
    private static let labels:[(String,String)]=[
        ("windFieldMap","wind"),
        ("airQualityMap","aqi.medium"),
        ("soilQualityMap","leaf.fill"),
        ("noiseLevelMap","waveform"),
        ("waterQualityMap","drop.triangle.fill"),
        ("waterFlowMap","water.waves"),
        ("groundwaterMap","drop.fill"),
        ("reliefMap","mountain.2.fill"),
        ("supplierMap","shippingbox.fill"),
        ("customerMap","truck.box.fill"),
        ("roadSurfaceMap","road.lanes"),
        ("trafficLoadMap","car.2.fill"),
        ("parkingSpaceMap","parkingsign"),
        ("powerGridMap","bolt.fill"),
        ("waterGridMap","drop.fill"),
        ("sewerMap","pipe.and.drop.fill"),
        ("districtHeatMap","flame.fill"),
        ("medicalMap","cross.case.fill"),
        ("burialMap","cross.fill"),
        ("refuseMap","trash.fill"),
        ("fireRiskMap","flame.fill"),
        ("disasterMap","shield.fill"),
        ("crimeMap","exclamationmark.shield.fill"),
        ("welfareMap","building.columns.fill"),
        ("transitMap","tram.fill"),
        ("mailMap","envelope.fill"),
        ("leisureMap","tree.fill"),
        ("tourismMap","camera.fill"),
        ("outsideMap","arrow.left.arrow.right"),
        ("residentialMap","house.fill"),
        ("commerceMap","storefront.fill"),
        ("industrialMap","building.2.fill"),
        ("officesMap","briefcase.fill"),
        ("levelsMap","square.3.layers.3d"),
        ("profitMap","chart.line.uptrend.xyaxis"),
        ("populationMap","person.3.fill"),
        ("happinessMap","face.smiling"),
        ("savingsMap","banknote.fill"),
        ("vacanciesMap","person.crop.circle.badge.plus"),
        ("ageMap","person.2.fill"),
        ("freightMap","truck.box.fill"),
        ("knowledgeSector","lightbulb.fill"),
        ("creativeSector","paintpalette.fill"),
        ("smartMap","sensor.fill")
    ]
    static let basic:[Self]=[.police,.fire,.internet,.calls,.congestion,.attainment,.primary,.bikeHire,.parcelPrice,.geology,.cleanliness,.provision]
    static let classes:[Self]=[.preschool,.primary,.junior,.senior]
    var stage:TeachingStage? {Self.classes.contains(self) ? TeachingStage(rawValue:rawValue-7):nil}
    static func forSchool(_ kind:Use)->Self {
        switch kind {
        case .kindergarten:.preschool
        case .school:.primary
        case .middleSchool:.junior
        case .seniorHigh:.senior
        default:.normal
        }
    }
    var radio:Bool {self == .internet || self == .calls}
    var title:String {
        if survey {return Self.labels[rawValue-16].0}
        return ["normalDistrict","policeMap","fireMap","internetMap","callMap","congestionMap","attainmentMap","coverageMap","coverageMap","coverageMap","coverageMap","bikeMap","priceMap","geologyMap","emissionMap","provisionMap"][rawValue]
    }
    var icon:String {
        if survey {return Self.labels[rawValue-16].1}
        return ["map.fill","shield.lefthalf.filled","flame.fill","antenna.radiowaves.left.and.right","phone.fill","car.2.fill","graduationcap.fill","building.columns.fill","backpack.fill","book.closed.fill","books.vertical.fill","bicycle","chart.line.uptrend.xyaxis","mountain.2.fill","aqi.medium","shippingbox.fill"][rawValue]
    }
    func source(_ site:Lot)->Bool {
        if let stage {return site.teachingStage==stage}
        return switch self {
        case .police:site.responder == .police
        case .fire:site.responder == .fire
        case .internet:site.kind == .telecom && site.engineer.phone.data
        case .calls:site.kind == .telecom && site.engineer.phone.voice
        default:false
        }
    }
    /// Individual plots are authoritative. The smoothly interpolated
    /// background between plots represents potential service on open land.
    func quality(_ l:Lot,_ catchment:Catchment)->Float {
        if l.damaged {return 0}
        if self == .attainment {return l.settlement?.schooling?.attainment ?? 0}
        if let stage {
            let i=stage.rawValue
            let proximity=catchment.accessToSchools[i]
            guard let records=l.settlement?.schooling,records.eligible[i]>0 else{return proximity}
            let admitted=Float(records.admitted[i])/Float(records.eligible[i])
            return min(proximity,admitted)
        }
        let status=l.serviceRecord
        let ready=0.68+0.32*(status?.availability ?? 1)
        switch self {
        case .fire:
            return min(1,catchment.fire*1.47*ready)*max(0,1-(status?.fire ?? 0))
        case .police:
            return min(1,catchment.safety*1.47*ready)*max(0,1-(status?.crime ?? 0))
        case .internet:
            return l.delivery?.signal ?? 0
        case .calls:
            return l.delivery?.network?.speech ?? 0
        default:return 0
        }
    }
    func reach(_ l:Lot)->(radius:Float,health:Float)? {
        guard l.inService,source(l) else{return nil}
        if let stage {
            let scale=(0.86+0.14*Float(l.level))*l.efficiency
            let occupied=Float(l.settlement?.enrolled ?? 0)/Float(max(1,l.teachingSeats))
            return (stage.radius*min(1.45,sqrt(scale)),min(occupied>=1 ? 0.53:1,scale))
        }
        if radio {
            guard let m=l.transmitter,m.limit>0 else{return nil}
            let slots=min(1,Float(m.limit)/Float(max(1,m.requests)))
            let bandwidth=min(1,Float(m.budgetKbps ?? 1)/Float(max(1,m.demandKbps ?? 1)))
            let served=self == .calls ? slots:min(slots,bandwidth)
            let rate:Float=self == .calls ? 1:min(1,0.14+sqrt(m.rate/26))
            return (l.engineer.phone.profile.radius,m.coverage*m.backhaul*rate*served)
        }
        return (905,min(1,l.efficiency*(0.86+Float(l.level)*0.14)*l.responseStrength))
    }
}

/// Presets use these identifiers in both the editor and the player.
/// Release builds strip reflection names, so implicit enum descriptions
/// cannot be used to round-trip a saved map layer.
extension ServiceLayer:CustomStringConvertible {
    var description:String {
        switch self {
        case .normal:"normal"
        case .police:"police"
        case .fire:"fire"
        case .internet:"internet"
        case .calls:"calls"
        case .congestion:"congestion"
        case .attainment:"attainment"
        case .preschool:"preschool"
        case .primary:"primary"
        case .junior:"junior"
        case .senior:"senior"
        case .bikeHire:"bikeHire"
        case .parcelPrice:"parcelPrice"
        case .geology:"geology"
        case .cleanliness:"cleanliness"
        case .provision:"provision"
        case .windField:"windField"
        case .airQuality:"airQuality"
        case .soilQuality:"soilQuality"
        case .noiseLevel:"noiseLevel"
        case .waterQuality:"waterQuality"
        case .waterFlow:"waterFlow"
        case .groundwater:"groundwater"
        case .relief:"relief"
        case .supplier:"supplier"
        case .customer:"customer"
        case .roadSurface:"roadSurface"
        case .trafficLoad:"trafficLoad"
        case .parkingSpace:"parkingSpace"
        case .powerGrid:"powerGrid"
        case .waterGrid:"waterGrid"
        case .sewer:"sewer"
        case .districtHeat:"districtHeat"
        case .medical:"medical"
        case .burial:"burial"
        case .refuse:"refuse"
        case .fireRisk:"fireRisk"
        case .disaster:"disaster"
        case .crime:"crime"
        case .welfare:"welfare"
        case .transit:"transit"
        case .mail:"mail"
        case .leisure:"leisure"
        case .tourism:"tourism"
        case .outside:"outside"
        case .residential:"residential"
        case .commerce:"commerce"
        case .industrial:"industrial"
        case .offices:"offices"
        case .levels:"levels"
        case .profit:"profit"
        case .population:"population"
        case .happiness:"happiness"
        case .savings:"savings"
        case .vacancies:"vacancies"
        case .age:"age"
        case .freight:"freight"
        case .knowledgeSites:"knowledgeSites"
        case .creativeSites:"creativeSites"
        case .smartDevices:"smartDevices"
        }
    }
}
