import Foundation
import FelicityContracts

/// Immutable sandbox worlds. The menu always opens a fresh copy and never
/// writes progress to the bundle, the normal autosave, or a different demo.
enum PlayableCity:String,Sendable,CaseIterable,Codable {
    case southbank="Southbank"
    case skyport="Skyport",expressway="Expressway",interchange="Interchange",turnout="Turnout"
    case academy="Academy",station="Confluence",signals="Signals",parking="Courtyard",harbor="EastShoal"
    case junction="Junction",turbine="Turbine",busway="BRT",skyBRT="SkyBRT"
    case courts="Courts",street="Street",hubAirport="Airport",diamond="Diamond"

    /// Stable save names are independent of a player's language and our
    /// presentation order. Only these eight archives live in Practice.
    static let workshops:[Self]=[.junction,.turbine,.busway,.skyBRT,.courts,.street,.hubAirport,.diamond]
    static let tours=allCases.filter{!workshops.contains($0)}
    var workshopFile:String? {
        guard let i=Self.workshops.firstIndex(of:self) else{return nil}
        return String(format:"%02d-",i+1)+rawValue
    }
    var title:String {
        switch self {case .southbank:"schoolRunDemo";case .skyport:"skyportDemo";case .expressway:"stackTitle";case .interchange:"crossTitle";case .turnout:"fireExercise";case .academy:"academyDemo";case .station:"hubDemo";case .signals:"signalDemo";case .parking:"parkingDemo";case .harbor:"harborDemo"
        default:"practice"+rawValue
        }
    }
    var views:[String] {
        switch self {
        case .southbank:["bikePlanner","school","seniorHigh","schoolRunView","wideView","kindergarten","middleSchool","courthouse"]
        case .skyport:["airOverview","airsideView","airCargoApron","jetRunway","satelliteEarth","airCity","medicalPark","daySchools","universityPark"]
        case .expressway:["deckOverview","deckWeave","deckLower","deckUpper","deckPier","deckReturn","deckGrade"]
        case .interchange:["crossPlanView","crossFraming","crossLayered","crossSweep","crossExit","crossJoin"]
        case .turnout:["alarmWide","alarmFacade","alarmLadder","alarmAir","alarmStation"]
        case .academy:["medicalPark","daySchools","universityPark","airPortCity","airsideView"]
        case .station:["wideView","sharedView","highView","platformView"]
        case .signals:["pocketView","topView","signalView","gantryView"]
        case .harbor:["oceanTerminal","sevenBerths","shipCrane","fishingDock","doubleBascule"]
        case .parking:["stallView","spiralEntry","spiralRoof","basementView","urgentCentre","dockView"]
        case .junction,.turbine:["practicePlan","practiceMerge"]
        case .busway,.skyBRT:["practicePlatform","practiceRoute"]
        case .courts:["practiceCourt","practiceGate","practicePlan"]
        case .street:["practiceStreetView","practiceRoof","practiceFront"]
        case .hubAirport:["practiceAir","practicePlan","airsideView","practiceTerminal"]
        case .diamond:["practicePlan","practiceCrossing"]
        }
    }
    func read()throws->City {try layout().city}

    /// The regional approach and municipal sites need the same network
    /// that will be rendered and used by the simulation.
    func layout()throws->CityGenerator.Prepared {
        let archive=workshopFile
        let folder=archive == nil ? "Resources/Examples":"Resources/Practice"
        guard let file=Bundle.module.url(forResource:archive ?? rawValue,withExtension:"fel",subdirectory:folder) else{throw Violation("badFile")}
        var city=try WorldFile.read(file)
        if archive != nil && city.workshop != self {throw Violation("badFile")}
        if archive == nil {
            guard city.workshop==nil,city.tour==nil || city.tour==self else{throw Violation("badFile")}
            city.tour=self
        }
        city.rig.presetViews=true
        try Task.checkCancellation()
        let links=try city.prepareNewCity()
        guard try city.town.treasury.regime == .sandbox,city.rig.marks.count==views.count else{throw Violation("badFile")}
        return .init(city:city,network:links.network,graph:links.graph)
    }
}
/// These scenes are generated from scratch. Their automatic saves belong
/// to Explore just like the bundled tours, never to the player's Auto.fel.
enum GeneratedExample:String,CaseIterable,Sendable,Codable {
    case alder="Alder", valley="Valley", regional="Regional", metropolis="Metropolis"

    var title:String {
        switch self {
        case .alder: "menuAlder"
        case .valley: "sample"
        case .regional: "regionalTown"
        case .metropolis: "grandCity"
        }
    }
}

extension Studio {
    func pickGenerated(_ choice:GeneratedExample) {
        switch choice {
        case .alder,.valley:
            startPreparedCity(generated:choice) {
                try PreparedCity(choice == .alder ? City.introductionLayout():City.startingLayout(sample:true))
            }
        case .regional,.metropolis:
            guard confirmReplace(resume:{self.pickGenerated(choice)}) else{return}
            loadContent("cityBuilding"){
                var session=try MetropolitanSession(blocks:choice == .regional ? 13:42)
                session.city.generatedExample=choice
                return session
            }apply:{[self] session in
                install(session)
            }failed:{[self] error in toast(local(error))}
        }
    }

    var autosaveLeaf:String {
        let build=BuildOrigin.version
        if let slug=example?.rawValue ?? generatedExample?.rawValue{return "Trial-"+build+"-"+slug+".fel"}
        return resumedTrial ? "Trial-"+build+".fel":"Auto.fel"
    }
    func viewLabel(_ i:Int)->String {
        if let names=viewRig.viewNames,names.indices.contains(i),!names[i].isEmpty {
            return "\(i+1)  ·  "+names[i]
        }
        if retainsExampleViews,let keys=example?.views,keys.indices.contains(i){
            return "\(i+1)  ·  "+text(keys[i])
        }
        return text("view")+" \(i+1)"
    }
    func pickExample(_ option:PlayableCity){
        guard confirmReplace(resume:{self.pickExample(option)}) else{return}
        loadContent("cityLoading"){
            try PreparedCity(option.layout())
        }apply:{[self] prepared in
            publishCity(prepared.city,world:prepared.world)
            configureExample(option)
        }failed:{[self] error in toast(local(error,"badFile"))}
    }
    func enterExample(_ option:PlayableCity,_ state:City,prepared:BuiltWorld?=nil)throws {
        try changeCity(state,prepared:prepared)
        configureExample(option)
    }
    private func configureExample(_ option:PlayableCity) {
        example=option;retainsExampleViews=true
        inspectMap()
        paused=option.workshopFile != nil || option == .expressway || option == .turnout;speed=1
        toast("exampleAutosave")
    }
}
