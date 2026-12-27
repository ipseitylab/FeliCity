import Foundation
import FelicityContracts
import QuartzCore

/// Everything that may fail or scale with the city's population is prepared
/// before touching the live session. Saves have already restored and audited
/// the native resident indexes. Loading them must not run another settlement.
struct PreparedCity: Sendable {
    var city: City
    let world: BuiltWorld

    init(_ layout: CityGenerator.Prepared) throws {
        try self.init(layout.city, world: layout.buildWorld())
    }

    init(_ candidate: City, world: BuiltWorld? = nil, restored: Bool = false) throws {
        let world = try world ?? BuiltWorld(candidate)
        var city = candidate
        let streets = world.streets
        try city.loadRadio(streets)
        try Task.checkCancellation()
        city.town.networkUpkeep = city.plan.upkeep
        // Saved freight journals contain both a physical route and an ETA.
        // prepareHighways invalidates the route if a repair changed the graph.
        if !restored { city.town.exchange.invalidatePaths() }
        // A saved outside link may intentionally have only a corridor.
        // Rebinding it to a nearby road would silently change trade capacity.
        if restored { city.town.connectLots(streets) }
        else { city.town.connect(streets) }
        city.checkBays(world, geometry: !restored)
        if !restored || city.people.count != city.town.population || city.census.settlement == nil {
            guard city.reconcilePeople(streets) else { throw Violation("populationDrift") }
        }
        guard city.people.count == city.town.population, city.census.net == city.people.count,
              city.traffic.bikeReservationsMatch(city.town.cycling) else { throw Violation("badFile") }
        // Geometry changes already refit displaced routes in prepareHighways.
        // Do not simulate a construction edit over an intact traffic snapshot.
        if !restored {
            city.traffic.reconcileClocks(streets.lanes)
            city.reviewTransit(streets, network: world.net)
        }
        if !restored || city.town.outlook == nil { city.town.recordOutlook(streets) }
        self.city = city
        self.world = world
    }
}

extension Studio {
    /// One publication path for new maps, examples and restored games. Clear
    /// all references into the old world, even if the new one is paused.
    func publishCity(_ next: City, world: BuiltWorld, fresh: Bool = false) {
        radioReceiver.stop()
        routePreparation?.cancel()
        stopMoving()
        cancel()
        cameraCadence = CameraCadence()
        capture = nil
        controlsImage = nil
        message = ""
        showInformation = false
        hiddenSuggestion = false
        information = .normal
        mapPin = nil
        sampleMap = false
        showAtlas = false
        aerialReturn = nil
        cameraPage = 0
        selectedStake = nil
        overrideCollision = false
        cabDetails = false
        garageFocus = nil
        proposedRules = nil
        detailing = DetailingOptions()
        director = TrafficSelection()
        engineer = EngineerSelection()
        merchants = TradeSelection()
        dispatcher = DispatcherSelection()
        transit = TransitControl()
        planning = PlanningSelection()
        hydraulics = HydraulicsSelection()
        bikeTool = BikeTool()
        marine = HarborControl()
        campus = CampusControl()
        airportConnections = nil
        districtCursor = DistrictDisplay()
        district = 0
        inspectedHolding = 0
        showDistrict = false
        paintDistrict = false
        fleetSite = nil
        siteID = nil
        orderID = nil
        roadID = nil
        exhibit = nil
        desk = nil
        optionBook = nil
        trip = nil
        groupIDs.removeAll()
        focusPoint = nil
        cursorScreen = nil
        meshID = 0
        modelOrigin = nil
        blueprint = nil
        watch = nil
        example = nil
        resumedTrial = false
        retainsExampleViews = false
        history = History()
        canUndo = false
        canRedo = false
        built = world
        city = next
        marks = next.rig.marks
        cameraMode = next.rig.camera.mode
        fov = next.rig.camera.fov
        revision &+= 1
        waterRevision &+= 1
        version &+= 1
        // A generation must never be reused while an old worker is pending.
        let generation = timeSteps.generation &+ 1
        timeSteps = FrameSchedule(generation: generation, version: modelEpoch, world: revision)
        playback = PlaybackClock()
        latestTiming = PassTimes()
        lastWorkerMS = 0
        completedHours = 0
        skippedEpochs = 0
        lastTick = city.tick
        lastVolumeTick = city.tick
        info.volume = city.land.volume
        wall = 0
        frames = 0
        frozen = nil
        failed = false
        autosave = CACurrentMediaTime()
        dirty = false
        savedProgress = progress
        showMaps = false
        if fresh { paused = false; speed = 1 }
        // Finder and Open can replace a running game without a menu. Never
        // carry a demolition tool into the new city. Calling inspectMap()
        // here would also replace the saved walking or free-flight camera.
        tool = .city
        action = .inspect
        if mode == .erase || mode == .replace { mode = .straight }
        panel = false
        builder = false
        if menuPage != nil { leaveMenu() }
        else { menuChange?() }
        primeCityRoutes()
    }

    func changeCity(_ candidate: City, prepared: BuiltWorld? = nil) throws {
        let session = try PreparedCity(candidate, world: prepared)
        publishCity(session.city, world: session.world)
    }

    func startCity(_ build: @escaping @Sendable () throws -> City) {
        startPreparedCity { try PreparedCity(build()) }
    }

    func startPreparedCity(generated: GeneratedExample? = nil, _ build: @escaping @Sendable () throws -> PreparedCity) {
        guard confirmReplace(resume: { self.startPreparedCity(generated: generated, build) }) else { return }
        loadContent("cityBuilding", work: build) { [self] session in
            var next = session.city
            if let generated { next.generatedExample = generated }
            publishCity(next, world: session.world, fresh: true)
            inspectMap()
        } failed: { [self] error in
            toast(local(error, "invalidSurvey"))
        }
    }
}
