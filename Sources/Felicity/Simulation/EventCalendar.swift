import Foundation

/// Only the first slot can have journeys in progress. Leave the dismissal
/// tick to the departing crowd before inviting the next one.
struct EventSlot: Codable, Equatable, Sendable {
    static let limit = 7
    let start: Int
    let show: TicketOffice
    var end: Int { start + show.kind.duration }
    var freeFrom: Int { end + 4 }
    var untouched: Bool {
        show.reserved.isEmpty && show.attendance == 0 && show.visitorGateClosed != true && show.launched != true
    }
    func movable(at hour: Int) -> Bool { start - hour > 3 && untouched && show.kind.host != nil }
}

extension Market {
    var programme: [EventSlot] {
        guard let start = festival, let show = performance else { return [] }
        return [EventSlot(start: start, show: show)] + (laterShows ?? [])
    }

    var validProgramme: Bool {
        guard let laterShows, !laterShows.isEmpty else { return true }
        guard laterShows.count < EventSlot.limit, let start = festival, let show = performance else { return false }
        var earliest = EventSlot(start: start, show: show).freeFrom
        for slot in laterShows {
            guard (0...51_000_000).contains(slot.start), slot.start >= earliest,
                  slot.show.kind.host != nil, slot.show.valid, slot.untouched,
                  slot.show.preparation != nil else { return false }
            earliest = slot.freeFrom
        }
        return true
    }

    func accepts(_ kind: EventKind, start: Int, replacing original: Int? = nil) -> Bool {
        guard festival == nil || performance != nil else { return false }
        let pending = programme.filter { $0.start != original }
        guard pending.count < EventSlot.limit else { return false }
        if kind == .orbitalLaunch { return pending.isEmpty }
        return pending.allSatisfy { slot in
            start >= slot.freeFrom ||
            (slot.show.kind.host != nil && slot.untouched && start + kind.duration + 4 <= slot.start)
        }
    }

    func nextOpening(_ kind: EventKind, from first: Int, through last: Int, replacing original: Int? = nil) -> Int? {
        guard first <= last else { return nil }
        // A conflict can only end at a scheduled show's release time.
        return ([first] + programme.map(\.freeFrom)).first {
            $0 >= first && $0 <= last && accepts(kind, start: $0, replacing: original)
        }
    }

    mutating func replaceProgramme(_ slots: [EventSlot]) {
        let ordered = slots.sorted { $0.start < $1.start }
        festival = ordered.first?.start
        performance = ordered.first?.show
        attendance = performance?.attendance ?? 0
        laterShows = ordered.count > 1 ? Array(ordered.dropFirst()) : nil
    }

    mutating func archive(_ slot: EventSlot, _ outcome: EventOutcome) {
        let show = slot.show
        guard show.kind.host != nil else { return }
        let result = EventResult(kind: show.kind, outcome: outcome, venue: show.venue, start: slot.start,
                                 capacity: show.capacity, attendance: show.attendance, price: show.price,
                                 preparation: show.preparation ?? 0, visitors: show.visitors)
        eventHistory = [result] + (eventHistory ?? []).prefix(EventResult.limit - 1)
    }
}

extension Town {
    @discardableResult
    mutating func moveEvent(start: Int, to newStart: Int) -> Bool {
        var slots = market.programme
        guard (hour + 4...hour + 168).contains(newStart),
              let i = slots.firstIndex(where: { $0.start == start }), slots[i].movable(at: hour),
              eventVenue(slots[i].show) != nil,
              market.accepts(slots[i].show.kind, start: newStart, replacing: start) else { return false }
        slots[i] = EventSlot(start: newStart, show: slots[i].show)
        market.replaceProgramme(slots)
        return true
    }

    @discardableResult
    mutating func cancelEvent(start: Int? = nil) -> Bool {
        var slots = market.programme
        guard let i = slots.firstIndex(where: { $0.start == (start ?? market.festival) }),
              slots[i].movable(at: hour) else { return false }
        market.archive(slots.remove(at: i), .eventWithdrawn)
        market.replaceProgramme(slots)
        return true
    }
}
