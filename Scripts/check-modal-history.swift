import AppKit
import FelicityContracts
import Metal
@testable import Felicity

// Keep the AppKit menu and first responder in a separate, windowless test
// process. Exercise the same actions as the Edit menu on a small city so
// an asynchronous rebuild cannot hide a history change.
_ = NSApplication.shared
guard Studio.runningCheck, let device = MTLCreateSystemDefaultDevice() else {
    throw Violation("Expected --check-install and a Metal device")
}
let desktop = try Desktop(device)
let studio = desktop.studio
try studio.changeCity(City(land: studio.city.land, plan: Plan()))
studio.menuPage = nil
studio.desk = nil
studio.showAtlas = false
studio.showMaps = false
studio.exhibit = nil
studio.optionBook = nil
try studio.history.push(Edit(studio.city.plan, studio.city.plan))

@MainActor func check(_ name: String, toggle: (Bool) -> Void) throws {
    toggle(true)
    desktop.undo()
    guard studio.history.cursor == 1, !studio.busy else { throw Violation("Undo escaped " + name) }
    toggle(false)
    desktop.undo()
    guard studio.history.cursor == 0, !studio.busy else { throw Violation("Undo blocked after " + name) }
    toggle(true)
    desktop.redo()
    guard studio.history.cursor == 0, !studio.busy else { throw Violation("Redo escaped " + name) }
    toggle(false)
    desktop.redo()
    guard studio.history.cursor == 1, !studio.busy else { throw Violation("Redo blocked after " + name) }
    print(name + " — modal history blocked, normal undo/redo verified")
}

try check("showMaps") { studio.showMaps = $0 }
try check("showAtlas") { studio.showAtlas = $0 }
try check("exhibit") { studio.exhibit = $0 ? .vehicle(.cirrus, .privateUse) : nil }
try check("optionBook") { studio.optionBook = $0 ? ChoiceBook("Test", items: [], current: nil) { _ in } : nil }
