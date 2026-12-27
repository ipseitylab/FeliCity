import FelicityContracts
import Foundation
import simd

/// TRIP v2 keeps the irregular parts of a journey Codable. Its two dense
/// columns use explicit little-endian words, without SIMD padding, host
/// pointer sizes or any rounding of the saved positions.
struct TripPage: Codable, Sendable {
    private var state: Move
    private var points: Data
    private var roads: Data
    static let version: UInt16 = 2
    static let limit = 8192

    init(_ move: Move) throws {
        guard (2...Self.limit).contains(move.route.count), move.alignment.count <= Self.limit else {
            throw Violation("badFile")
        }
        state = move
        state.route = []
        state.alignment = []
        points = Data(count: move.route.count * 12)
        roads = Data(count: move.alignment.count * 4)
        points.withUnsafeMutableBytes { dst in
            for (i, point) in move.route.enumerated() {
                dst.storeBytes(of: point.x.bitPattern.littleEndian, toByteOffset: i * 12, as: UInt32.self)
                dst.storeBytes(of: point.y.bitPattern.littleEndian, toByteOffset: i * 12 + 4, as: UInt32.self)
                dst.storeBytes(of: point.z.bitPattern.littleEndian, toByteOffset: i * 12 + 8, as: UInt32.self)
            }
        }
        try roads.withUnsafeMutableBytes { dst in
            for (i, road) in move.alignment.enumerated() {
                guard let key = Int32(exactly: road) else { throw Violation("badFile") }
                dst.storeBytes(of: key.littleEndian, toByteOffset: i * 4, as: Int32.self)
            }
        }
    }

    private func movement() throws -> Move {
        guard state.route.isEmpty, state.alignment.isEmpty,
              points.count.isMultiple(of: 12), (2...Self.limit).contains(points.count / 12),
              roads.count.isMultiple(of: 4), roads.count / 4 <= Self.limit
        else { throw Violation("badFile") }
        var result = state
        result.route = points.withUnsafeBytes { bytes in
            func value(_ offset: Int) -> Float {
                Float(bitPattern: UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
            }
            return (0..<(bytes.count / 12)).map { i in
                V3(value(i * 12), value(i * 12 + 4), value(i * 12 + 8))
            }
        }
        result.alignment = roads.withUnsafeBytes { bytes in
            (0..<(bytes.count / 4)).map { i in
                Int(Int32(littleEndian: bytes.loadUnaligned(fromByteOffset: i * 4, as: Int32.self)))
            }
        }
        return result
    }

    static func read(_ part: Archive.Part, with decoder: PropertyListDecoder) throws -> Move {
        var move: Move
        switch part.version {
        case 1: move = try decoder.decode(Move.self, from: part.payload)
        case version: move = try decoder.decode(TripPage.self, from: part.payload).movement()
        default: throw Violation("badFile")
        }
        try move.validateArchive()
        if part.version == 1 { move.restoreLegacyStation() }
        move.restoreRoadCruise()
        return move
    }
}

extension Move {
    /// Readback may raise a legacy departure ceiling and recompute its
    /// braking curve. Everything else, including the sub-step distance
    /// remainder and the entire driver payload, must survive unchanged.
    func matchesSnapshot(_ source:Move)->Bool {
        var expected=source
        expected.restoreRoadCruise()
        guard kind==expected.kind,road==expected.road,origin==expected.origin,destination==expected.destination,
              line==expected.line,model==expected.model,livery==expected.livery,wait==expected.wait,
              stops==expected.stops,stopMetres==expected.stopMetres,length==expected.length,
              route==expected.route,alignment==expected.alignment,distance==expected.distance,
              distanceCarry==expected.distanceCarry,rate==expected.rate,cursor==expected.cursor,
              progress==expected.progress,cruise==expected.cruise,operation==expected.operation,
              look==expected.look,power==expected.power,guide==expected.guide,highway==expected.highway,
              driver?.savedPayload==expected.driver?.savedPayload else{return false}
        return true
    }

    /// Older trips stored the departure speed as the cruise speed. Update
    /// the ceiling without moving a vehicle, restarting a trip or changing
    /// the stops in an articulated vehicle's braking curve.
    fileprivate mutating func restoreRoadCruise() {
        guard cruise>0,let target=roadCruise,cruise<target,driver != nil,
              model != nil || guide != nil else{return}
        cruise=target
        if operation != nil,let model {
            let path=Journey(points:route,roads:[],seconds:0,segments:alignment,stops:stops,guide:guide)
            operation=OperatingCurve(path,stock:model,speed:target)
        }
    }

    /// Measure the reference point on the saved polyline. Do this once on
    /// load for legacy trips, never in the per-vehicle simulation loop.
    var routeStation: Float {
        var result: Float = 0
        for i in 1..<cursor { result += simd_distance(route[i-1], route[i]) }
        return result + progress * simd_distance(route[cursor-1], route[cursor])
    }

    /// Long stationary queues from older builds can have an odometer
    /// many metres behind the body's position, holding a signal for a
    /// vehicle behind them. Keep the pose, identity and outstanding stops.
    /// Only rebase journeys whose geometry uses the same distance scale.
    mutating func restoreLegacyStation() {
        guard let guide, let driver, driver.weave?.overlap == nil, driver.borrowed == nil,
              driver.footOffset == nil, abs(length - guide.distance) <= 0.1 else { return }
        let measured = routeStation
        guard abs(measured - distance) > 0.1, abs(route.metres - length) <= 0.1 else { return }
        if var pass = driver.weave {
            // A discretionary lane change is parameterised relative to
            // the odometer. Translate its start and end together so the
            // lateral pose and remaining return distance stay unchanged.
            // An overlap is tied to a separate curve in the original map.
            pass.enter += measured - distance
            pass.until += measured - distance
            guard pass.valid else { return }
            self.driver?.weave = pass
        }
        // As with a route refit, register a vehicle whose reference
        // point is now inside the intersection as an existing occupant.
        // Otherwise a car behind it can reserve the same approach and
        // neither can leave. A staged turn still obeys its second stop.
        if let gate = approach(), gate.link >= 0, gate.borrowLead == nil,
           driver.stageStop == nil, distance < gate.line, measured >= gate.line,
           measured < gate.exit {
            self.driver?.granted = true
        }
        distance = measured
        distanceCarry = nil
    }
}
