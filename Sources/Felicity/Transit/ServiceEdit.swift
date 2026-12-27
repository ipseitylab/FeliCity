import FelicityContracts
import simd

/// A service edit changes one route. Schedules and vehicles are live state
/// and must never be copied back from the time of construction.
indirect enum ServiceEdit: Sendable {
    case open(Line, at: Int)
    case close(Line, at: Int)
    case relocate(id: Int, before: Stops, after: Stops)

    struct Stops: Sendable {
        let points: [V2]
        let calls: [BusCall]?
        init(_ line: Line) { points = line.stops; calls = line.callsAt }
    }

    var id: Int {
        switch self {
        case .open(let line, _), .close(let line, _): line.id
        case .relocate(let id, _, _): id
        }
    }
    var memory: Int {
        // At most 32 stops, each with two entrances. No passenger ledger.
        switch self {
        case .relocate: 24 << 10
        default: 16 << 10
        }
    }

    /// Capture any subsequent rename, livery and fare choices when a line
    /// leaves the network so that redo can restore the player's settings.
    func recording(_ town: Town, reverse: Bool) -> Self {
        guard let index = town.lines.firstIndex(where: { $0.id == id }) else { return self }
        var line = town.lines[index]
        line.clearSchedule()
        switch self {
        case .open where reverse: return .open(line, at: index)
        case .close where !reverse: return .close(line, at: index)
        default: return self
        }
    }

    @discardableResult
    func apply(to city: inout City, reverse: Bool) -> Bool {
        let index = city.town.lines.firstIndex { $0.id == id }
        switch self {
        case .open(let line, let slot) where !reverse, .close(let line, let slot) where reverse:
            guard index == nil, city.town.lines.count < 128, line.valid, line.id < 999_999_999 else { return false }
            if let route = line.route, !city.town.rapid.validates(route) { return false }
            var restored = line
            restored.clearSchedule()
            city.town.lines.insert(restored, at: min(slot, city.town.lines.count))
            city.town.lineID = max(city.town.lineID, line.id + 1)
        case .relocate(_, let before, let after):
            let target = reverse ? before : after
            guard let index, city.town.lines[index].mode.usesStopPost,
                  city.town.lines[index].stops.count == target.points.count else { return false }
            city.town.lines[index].stops = target.points
            city.town.lines[index].callsAt = target.calls
            city.town.lines[index].clearSchedule()
        default:
            guard let index else { return false }
            city.town.lines.remove(at: index)
        }
        city.town.calls?.removeAll { $0.line == id }
        city.traffic.withdrawService([id])
        return true
    }
}

extension Studio {
    func commitService(_ edit: ServiceEdit) throws {
        guard !busy else { throw Violation("busy") }
        let record = edit.recording(city.town, reverse: false)
        var next = city
        guard record.apply(to: &next, reverse: false) else { throw Violation("lineRestoreIssue") }
        var command = Edit(sites: [], after: [], balanceChange: 0)
        command.lots = nil
        command.service = record
        try history.push(command)
        city = next
        refreshService(record)
    }

    func refreshService(_ edit: ServiceEdit) {
        let id = edit.id
        let line = city.town.lines.first { $0.id == id }
        if line?.callsAt != nil {
            city.reviewTransit(built.streets, network: built.net, only: id)
        } else {
            city.town.prepareTransit(graph: built.streets)
        }
        if line != nil { city.dispatch(built.streets, only: id) }
        if line?.mode.usesStopPost == true || built.geometry.roadside.stops.contains(where: {
            $0.services.contains(where: { $0.line == id })
        }) { updateStopPosts() }
        if let line, line.mode == lineType {
            transit.selected = id
            transit.station = min(transit.station, line.stops.count - 1)
        } else if transit.selected == id {
            transit.selected = nil
            transit.station = 0
        }
        transit.relocating = nil
        canUndo = history.canUndo
        canRedo = history.canRedo
        dirty = true
        version &+= 1
    }
}
