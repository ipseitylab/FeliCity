import Foundation
import SwiftUI

extension Studio {
    // Reordering a preset turns translated labels into saved names.
    // Language packs allow longer, multi-line strings than the camera rig.
    private static func savedViewName(_ name: String) -> String {
        let cleaned = name.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var title = ""
        for character in cleaned.prefix(40) {
            if title.utf8.count + character.utf8.count > 192 { break }
            title.append(character)
        }
        return title
    }

    func labelView(_ index: Int, _ name: String) {
        guard marks.indices.contains(index) else { return }
        var names = viewRig.viewNames ?? Array(repeating: "", count: marks.count)
        let title = Self.savedViewName(name)
        guard names[index] != title else { return }
        names[index] = title
        viewRig.viewNames = names.allSatisfy(\.isEmpty) ? nil : names
        dirty = true
        version &+= 1
    }

    func replaceView(_ index: Int) {
        guard marks.indices.contains(index) else { return }
        var pose = viewRig.camera
        pose.takeControl()
        guard pose.valid else { return }
        stopTour()
        marks[index] = pose
        viewRig.marks = marks
        dirty = true
    }

    /// Keep the names attached to the pictures, including the localized
    /// default views in bundled practice cities whose order is being changed.
    func editView(_ index: Int, moveBy step: Int?) {
        guard marks.indices.contains(index) else { return }
        if let step, ![-1, 1].contains(step) || !marks.indices.contains(index + step) { return }
        stopTour()
        var rig = viewRig
        var names = rig.viewNames ?? Array(repeating: "", count: marks.count)
        if let example, retainsExampleViews {
            let prefix = example.views
            for i in prefix.indices where names.indices.contains(i) && names[i].isEmpty {
                names[i] = Self.savedViewName(text(prefix[i]))
            }
            retainsExampleViews = false
            rig.presetViews = false
        }
        if let step {
            marks.swapAt(index, index + step)
            names.swapAt(index, index + step)
        } else {
            marks.remove(at: index)
            names.remove(at: index)
        }
        rig.marks = marks
        rig.viewNames = names.allSatisfy(\.isEmpty) ? nil : names
        viewRig = rig
        dirty = true
        version &+= 1
    }

    func stopTour() {
        guard cameraMode == .rail || cameraMode == .ride else { return }
        stopMoving()
        var camera = viewRig.camera
        camera.takeControl()
        publishCamera(camera)
        version &+= 1
    }
}
