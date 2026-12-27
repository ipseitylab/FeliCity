#if !FELICITY_PLAYER
import Foundation
import MetalKit
import FelicityContracts

extension FieldCamera {
    /// The Explore tiles are direct game renders of the corresponding
    /// archives. Generate them before copying the curated files into Resources.
    static func workshopCards(_ device:MTLDevice,_ args:[String])throws {
        let lens=try FieldCamera(device,args,width:512,height:400)
        for sample in PlayableCity.workshops {
            try autoreleasepool {
                guard let stem=sample.workshopFile else{throw Violation("badFile")}
                let city=try WorldFile.read(lens.root.appendingPathComponent(stem+".fel"))
                guard city.workshop==sample,city.rig.marks.count==sample.views.count else{throw Violation("badFile")}
                let world=try BuiltWorld(city)
                var eye=city.rig.camera
                switch sample {
                case .junction:eye.range=935
                case .turbine:eye.range=850
                case .diamond:eye.range=778
                case .busway:eye.range=90;eye.yaw = -0.65
                case .skyBRT:eye.range=124;eye.pitch=0.35
                case .courts:eye=city.rig.marks[1]
                case .hubAirport:eye=city.rig.marks[2]
                default:break
                }
                lens.revision+=1
                try lens.take(stem,city,world,eye,sun:2.36)
            }
        }
    }
}
#endif
