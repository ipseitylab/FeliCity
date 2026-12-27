import Foundation
import Testing
import simd
@testable import Felicity

struct KeyBindingTests {
    @Test func allFunctionsHaveOneGroupAndReassignmentsDoNotStealKeys() {
        let listed=KeyGroup.allCases.flatMap(\.keys)
        #expect(Set(listed)==Set(GameKey.allCases) && listed.count==GameKey.allCases.count)
        var b=KeyBindings()
        #expect(b.valid)
        #expect(b.action(KeyStroke(76)) == .finish)
        #expect(b.action(KeyStroke(35)) == .campus)
        #expect(b.action(KeyStroke(35,shift:true)) == .takeShot)
        #expect(b.action(KeyStroke(13,shift:true)) == .moveForward)
        let rejected=b.assign(KeyStroke(13),to:.firstPerson)
        #expect(!rejected && b[.firstPerson]==KeyStroke(3))
        let swapped=b.assign(KeyStroke(13),to:.firstPerson,swap:true)
        #expect(swapped && b[.moveForward]==KeyStroke(3))
        let cleared=b.assign(nil,to:.moveForward)
        #expect(cleared && b.action(KeyStroke(3))==nil)
        let extra=b.assign(KeyStroke(3,shift:true),to:.lookUp)
        #expect(extra && b[.lookUp]?.label=="⇧ F")
        let escape=b.assign(KeyStroke(53),to:.finish)
        #expect(!escape && b.valid)
    }

    @Test func bindingsFollowTheDeviceAndCorruptRangesAreDiscarded()throws {
        let name="test.felicity."+UUID().uuidString
        let defaults=try #require(UserDefaults(suiteName:name))
        defer{defaults.removePersistentDomain(forName:name)}
        var b=KeyBindings()
        b.angularSpeed=56;b.walkSpeed=29;b.reversedLook=true
        b.assign(KeyStroke(39),to:.firstPerson);b.assign(nil,to:.ascend)
        var prefs=GamePreferences()
        prefs.controls=b;prefs.chinese=false
        prefs.store(defaults)
        let loaded=GamePreferences.read(defaults)
        #expect(loaded.controls==b && loaded.controls?[.ascend]==nil)
        b.angularSpeed=0
        prefs.controls=b;prefs.store(defaults)
        let repaired=GamePreferences.read(defaults)
        #expect(repaired.controls==nil && !repaired.chinese)
    }

    @Test func aNewDefaultRespectsAnExistingCustomBinding()throws {
        let saved=Data(#"{"custom":{"firstPerson":{"code":35,"shifted":false}},"unbound":[],"angularSpeed":72,"walkSpeed":35,"reversedLook":false}"#.utf8)
        var controls=try JSONDecoder().decode(KeyBindings.self,from:saved)
        #expect(!controls.valid)
        controls.preserveAssignments()
        #expect(controls.valid && controls.action(KeyStroke(35)) == .firstPerson)
        #expect(controls[.campus]==nil && controls.action(KeyStroke(35,shift:true)) == .takeShot)
    }

    @Test func bridgeUnderpassAndTunnelSelectTheSameSurfaceAcrossFrames()throws {
        let land=flatLab(),floor=GroundSurface(land)
        var net=try Network(Plan())
        let bed=floor.height(.zero)
        for (index,level) in [bed-10,bed+0.3,bed+12].enumerated() {
            let a=V3(0,level,-18),b=V3(0,level,18)
            net.cells[Network.key([0,0]),default:[]].append(.init(road:index+1,i:0,a:a,b:b,half:14,covered:index==0))
        }
        let rig=EyeLevel(net:net,floor:floor)
        for level in [bed-10,bed+0.3,bed+12] {
            var position=V3(10,level+EyeLevel.height,-11)
            for _ in 0..<240 {position=rig.step(from:position,by:[0,0,0.09])}
            #expect(abs(position.z-10.6)<0.001 && abs(position.y-level-EyeLevel.height)<0.001)
        }
        let feet=rig.start(at:[0,bed+3,0])
        #expect(abs(feet.y-bed-0.3-EyeLevel.height)<0.001)
        let upper=rig.start(at:[0,bed+12,0])
        #expect(abs(upper.y-bed-12-EyeLevel.height)<0.001)
        let edge=V3(13.99,bed+12+EyeLevel.height,0)
        #expect(rig.step(from:edge,by:[0.3,0,0])==edge)
    }

    @Test func traverseRampAndStopAtBuilding()throws {
        let lab=try MotorLab([.office])
        let land=lab.city.land,floor=GroundSurface(land)
        var net=try Network(Plan())
        let y=floor.height(.zero)
        for i in 0..<24 {
            let x=Float(i)*5
            let a=V3(x,y+x*0.085,-2)
            net.cells[Network.key(a.plane),default:[]].append(.init(road:1,i:i,a:a,b:a+V3(5,0.425,0),half:9))
        }
        let plots=lab.city.town.lots
        let rig=EyeLevel(net:net,floor:floor,parcels:ParcelIndex(plots),plots:plots)
        var eye=V3(1,y+EyeLevel.height,-2)
        for _ in 0..<950 {eye=rig.step(from:eye,by:[0.1,0,0])}
        #expect(abs(eye.y-y-8.16-EyeLevel.height)<0.01)
        let office=plots[0]
        var approaching=xyz(office.center-[0,office.footprint.y/2+6],y+EyeLevel.height)
        let origin=approaching
        for _ in 0..<350 {approaching=rig.step(from:approaching,by:[0,0,0.1])}
        #expect(approaching.z-origin.z>6 && approaching.z-origin.z<9.1)
    }
}

