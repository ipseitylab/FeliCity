import simd
import Testing
@testable import Felicity

struct TransportArchitectureTests {
    private func inspect(_ model:Exterior,_ name:String) {
        var outside=0,invalid=0
        for mesh in [model.envelope,model.features,model.trim] {
            #expect(!mesh.isEmpty && mesh.count.isMultiple(of:3))
            for i in stride(from:0,to:mesh.count,by:3) {
                let a=mesh[i].xyz3,b=mesh[i+1].xyz3,c=mesh[i+2].xyz3
                let area=length_squared(cross(b-a,c-a))
                if !area.isFinite || area==0 {invalid+=1}
                let limit=simd_max(abs(a.plane),simd_max(abs(b.plane),abs(c.plane)))
                if simd_reduce_max(limit-model.half)>0.01 {outside+=1}
            }
        }
        #expect(invalid==0,"\(name) degenerate triangles")
        #expect(outside==0,"\(name) parcel boundary")
        #expect(!model.lamps.isEmpty)
        #expect(model.lamps.allSatisfy{$0.y<=model.height && simd_reduce_max(abs($0.plane)-model.half)<=0})
        #expect(model.vertices.contains{$0.w==Float(Finish.skylight)})
    }

    @Test func catalogueAndAirfieldHalls() {
        for edition in BuildingEdition.allCases {
            for use in [Use.station,.airport,.taxiStand] {
                let asset=BuildingAsset(use,edition)
                let hall=Exterior(BuildingForm(asset))
                inspect(hall,asset.id)
                if use == .station {
                    #expect(hall.envelope.count/3<=360)
                    #expect((hall.envelope.count+hall.features.count)/3<=1500)
                    #expect(hall.count/3<=4500)
                }
                if use != .taxiStand && edition == .regional {
                    #expect(hall.vertices.contains{$0.w==Float(SignPaint.cobalt.face)})
                    #expect(hall.vertices.contains{$0.w==Float(SignPaint.jade.face)})
                }
            }
        }
        for part in [CampusUnit.railLink,.passengerTerminal,.hubTerminal,.hubGallery] {
            let hall=Exterior(BuildingForm(part))
            inspect(hall,part.rawValue)
            #expect(hall.half==part.dimensions/2)
            #expect(hall.count/3<=48000)
            if part == .hubTerminal || part == .railLink {
                #expect(hall.vertices.contains{$0.w==Float(SignPaint.cobalt.face)})
                #expect(hall.vertices.contains{$0.w==Float(SignPaint.jade.face)})
            }
        }
    }

    @Test func lineBuildingsAndTransferClearance() {
        func make(_ type:RailEnvelope)->Exterior {
            var spec=BuildingForm(BuildingAsset(.station,.regional))
            spec.terminus=type
            return Exterior(spec)
        }
        for type in [RailEnvelope.entrance,.pavilion,.atrium] {
            inspect(make(type),String(describing:type))
        }
        for raised in [false,true] {
            let plain=make(.express(raised:raised,metro:false))
            let linked=make(.express(raised:raised,metro:true))
            inspect(plain,"express")
            inspect(linked,"transfer")
            #expect(linked.half==PlatformType.highSpeedHall.footprint/2)
            #expect(linked.count/3<=48000)
            let markers=linked.vertices.filter{$0.w==Float(SignPaint.jade.face)}
            #expect(!plain.vertices.contains{$0.w==Float(SignPaint.jade.face)})
            #expect(markers.contains{$0.z>28} && markers.contains{$0.z < -28})
            let low:Float=raised ? -10.48:-0.55
            let entrances=markers.filter{abs($0.z)>28}
            #expect(entrances.allSatisfy{$0.y>=low-0.001 && $0.y<low+6})
            #expect(linked.envelope.count/3<=3800)
            #expect((linked.envelope.count+linked.features.count)/3<=16000)
            #expect(plain.vertices.filter{abs($0.z)<11}==linked.vertices.filter{abs($0.z)<11})
        }
    }
}
