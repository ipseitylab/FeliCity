import simd

/// A click fixes a terrain-relative offset. A snapped connection also fixes
/// the exact world height, including any shaping of the previous approach.
/// Only the resulting surveyed path needs to be saved.
struct RoadLevel:Equatable,Sendable {
    var offset:Float
    var tie:Float?

    func height(_ p:V2,_ s:Section,_ land:Land)->Float {
        if let tie {return tie}
        if s.profile == .quay {return max(1.4,land.surface(p)+1)+offset+0.32}
        if s.profile == .automatic || s.profile == .bridge,let stage=land.wetStage(p) {
            return stage+s.waterLift+max(0,offset)
        }
        let lift:Float=s.profile == .bridge && !(s.hasBRT && offset>2.8) ? 2.8:0
        return land.h(p)+0.32+offset+lift
    }
}

extension DrawMode {
    var usesRoadLevels:Bool {self == .straight || self == .arc || self == .spline || self == .parallel}
}

struct ElevationHold {
    let key:UInt16
    let up:Bool
    var fine:Bool
    var next:Double
}

extension Studio {
    var canAdjustElevation:Bool {
        tool == .road && !busy && !eyeLevelActive && !showAtlas && !showMaps && menuPage==nil &&
        desk==nil && optionBook==nil && exhibit==nil && rightBay==nil &&
        (mode.usesRoadLevels || mode == .grid || mode == .ramp || usingProfile || (mode == .replace && !keepProfile))
    }

    func repeatElevation(at now:Double) {
        guard let held=elevationHold else{return}
        guard canAdjustElevation else{elevationHold=nil;return}
        guard now>=held.next else{return}
        // Never replay a backlog of steps after a slow frame.
        elevationHold?.next=now+0.12
        adjustElevation(up:held.up,fine:held.fine)
    }

    func adjustElevation(up:Bool,fine:Bool=false) {
        guard canAdjustElevation else{return}
        let amount=fine ? (step>0.5 ? Float(0.5):0.1):step
        let delta=up ? amount:-amount
        if usingProfile {offsetStake(delta);return}
        let old=section.elevation
        var next=clamp(((old+delta)*10).rounded()/10,-36,60)
        if old*next<0 {next=0}
        if next != old {section.elevation=next}
    }

    func resetElevation() {
        guard canAdjustElevation else{return}
        elevationHold=nil
        if usingProfile {
            if let i=selectedStake,alignment.stakes.indices.contains(i) {
                let p=alignment.stakes[i].point
                offsetStake(city.land.h(p.plane)+0.32-p.y)
            }else{
                gradeInput.datum = .relativeTerrain;gradeInput.height=0;refreshNeeded=true
            }
        }else{section.elevation=0}
    }

    func cursorLevel(_ guide:Draft)->RoadLevel {
        var level=RoadLevel(offset:section.elevation)
        guard let lock=guide.lock,mode != .parallel else{return level}
        let p=lock.point
        // Starting on a deck or in a bore picks up that layer. Raising a
        // free end over a locked axis must still allow a separate crossing.
        if anchors.isEmpty && section.profile == .automatic && level.offset==0 {
            let rise=p.y-city.land.h(p.plane)-0.32
            if abs(rise)>1.5 {level.offset=clamp((rise*10).rounded()/10,-36,60)}
            level.tie=p.y
        }else if abs(level.height(p.plane,section,city.land)-p.y)<1.5 {
            level.tie=p.y
        }
        return level
    }

    func levels(for points:[V2],guide:Draft)->[RoadLevel] {
        guard mode.usesRoadLevels,!points.isEmpty,anchorLevels.count==anchors.count else{return []}
        if points.count==anchors.count {return anchorLevels}
        if points.count==anchors.count+1 {return anchorLevels+[cursorLevel(guide)]}
        return []
    }

    func anchorPosition(_ i:Int,_ p:V2)->V3 {
        guard anchorLevels.indices.contains(i) else{return xyz(p,Land.sample(built.geometry.floor,p)+0.5)}
        return xyz(p,anchorLevels[i].height(p,section,city.land))
    }

    func addRoadAnchor(_ p:V2) {
        if mode.usesRoadLevels {
            let level=cursorLevel(draft)
            if anchors.isEmpty && section.elevation != level.offset {section.elevation=level.offset}
            anchorLevels.append(level)
        }
        anchors.append(p)
    }

    func resumeRoad(at point:V2,level:Float,tie:Float?) {
        anchorLevels=[RoadLevel(offset:level,tie:tie)]
        anchors=[point]
    }

    func continueRoad(_ points:[V2],firstID:Int,level:Float) {
        guard mode == .straight || mode == .parallel,let end=points.last else{return}
        let tie=mode == .straight ? city.plan.roads.first(where:{$0.id==firstID})?.path.last?.y:nil
        resumeRoad(at:end,level:level,tie:tie)
    }
}
