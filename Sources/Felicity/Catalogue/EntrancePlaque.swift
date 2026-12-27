import Foundation
import simd

/// Supply the street nameplate for a building which has no sign of its own.
/// Use the two shipped dictionaries, never an overlay or a mutable city name.
enum EntranceNames {
    struct Name:Sendable { let local,english:String }
    static let catalogue:[String:Name] = {
        guard let words=try? Words() else {return [:]}
        var result=[String:Name]()
        for asset in BuildingAsset.catalogue where asset.leisureSite != .commonwealthSquare {
            let key=asset.label
            let zh=words.text(key,true).components(separatedBy:" · ")[0]
            let en=words.text(key,false).folding(options:.diacriticInsensitive,locale:Locale(identifier:"en"))
                .uppercased().replacingOccurrences(of:"&",with:"AND")
            func clean(_ text:String)->String {
                let chars=text.map { c -> Character in
                    if c.isASCII && (c.isLetter || c.isNumber || c == "-") {return c}
                    if let v=c.unicodeScalars.first,(0x3400...0x9fff).contains(v.value) {return c}
                    return " "
                }
                return String(chars).split(separator:" ").joined(separator:" ")
            }
            result[key]=Name(local:clean(zh.uppercased()),english:clean(en))
        }
        return result
    }()
    static let glyphs = String(Set(catalogue.values.flatMap { $0.local.filter { !$0.isASCII } }).sorted())
}

extension Exterior {
    /// Place a low stone or metal marker off the central walk, in the
    /// widest clear interval at the kerb. Account for both actual gate cuts
    /// and the offset used by the preview model.
    mutating func entrancePlaque() {
        guard !hasFacadeName, spec.phase == 0, spec.drive == nil, spec.module == nil,
              spec.shell == nil, spec.terminus == nil, type != .offshoreBuoy,
              let title=EntranceNames.catalogue[asset.label] else{return}
        let drive=asset.makeLot().drivePlan
        var cuts=drive.gates.map { V2($0.x-$0.half-0.28,$0.x+$0.half+0.28) }
        if let actual=spec.clearFront, !drive.through {cuts.append(actual)}
        cuts.append([-1.27,1.27])
        let right=w-0.32
        var x = -right
        var gap=V2.zero
        for cut in cuts.sorted(by:{$0.x<$1.x}) + [V2(right,right)] {
            let end=min(right,cut.x)
            if end-x>gap.y-gap.x {gap=[x,end]}
            x=max(x,cut.y)
        }
        let width=min(gap.y-gap.x,w < 10 ? 2.18:w < 18 ? 3.12:5.1)
        guard width > 0.6 else {return}
        let cx=(gap.x+gap.y)*0.5, z=d-0.237
        let h=min(0.823,width*0.262)
        let crown:Float=w < 10 ? 1.27:1.668
        let old=tier
        tier=2
        defer {tier=old}
        let stone=asset.group == .landmarksGroup
        block(cx,z,crown,width,0.281,crown,stone ? Finish.slate:Finish.graphite,top:Finish.brass)
        block(cx,z,crown+0.047,width+0.038,0.304,0.047,stone ? Finish.brass:Finish.alloy)
        block(cx,z+0.146,crown-h-0.258,width*0.854,0.02,0.022,Finish.brass)
        bilingualSign(title.local,title.english,[cx,crown-h/2-0.129,z+0.165],[1,0],h,width*0.917,nil)
    }
}
