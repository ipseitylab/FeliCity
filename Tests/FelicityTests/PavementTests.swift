import Foundation
import Testing
import Metal
import simd
@testable import Felicity

@Test func clustersFollowArticulationAndIgnoreParkedBeacons()throws{
    let d=try #require(MTLCreateSystemDefaultDevice())
    let lights=try PavementLights(d)
    #expect(MemoryLayout<PavementEmitter>.stride==48)
    #expect(MemoryLayout<PavementLights.Cell>.stride==32)
    #expect(PavementLights.bytes<256*1024)
    for model in [VehicleModel.link16,.tractorTrailer] {
        let v=AutoInstance(model,[37,7,-251],dir:[0,1],slope:0.092,velocity:14,paint:.parcelService,bend:-0.501)
        lights.begin(focus:v.origin.xyz3,daylight:0)
        lights.project(model,v,driving:true)
        #expect(lights.count==2)
        let a=lights.frame(0),b=lights.frame(1)
        let pivot=a.center.xyz3-xyz(a.heading,a.axis.z)*a.axis.w
        let trailer=b.center.xyz3+xyz(b.heading,b.axis.z)*b.axis.w
        #expect(length(pivot-trailer)<0.001)
        #expect(a.lamps==1 && b.lamps==2)
        #expect(abs(dot(a.heading,b.heading)-cos(0.501))<0.00001)
        #expect(lights.occupants(pivot.plane)[0]==2)
    }
    let truck=AutoInstance(.ambulance,[12600,12,0],paint:.healthService)
    lights.begin(focus:truck.origin.xyz3,daylight:0)
    lights.project(.ambulance,truck,driving:false)
    #expect(lights.count==1 && lights.frame(0).lamps==0)
    #expect(lights.occupants(.zero)[0]==0)
    lights.begin(focus:truck.origin.xyz3,daylight:0)
    lights.project(.ambulance,truck,driving:true)
    #expect(lights.frame(0).lamps==11)
    lights.begin(focus:truck.origin.xyz3,daylight:1)
    lights.project(.ambulance,truck,driving:true)
    #expect(lights.frame(0).lamps==0)
}
@Test func vehicleLightingSeparatesBridgeAndLowerDeckOnGPU()throws {
    let d=try #require(MTLCreateSystemDefaultDevice())
    let pipeline=try GPU.library(d).compute("samplePavement")
    let lights=try PavementLights(d)
    let model=VehicleModel.cirrus
    let pose=AutoInstance(model,[0,11,0],dir:[0,1],slope:0.13,velocity:9)
    lights.begin(focus:pose.origin.xyz3,daylight:0)
    lights.project(model,pose,driving:true)
    let p=lights.frame(0)
    let tyre=V4(p.wheels.z,p.height(at:[0,p.wheels.x]),p.wheels.x,0)
    let y=p.height(at:[0,6])
    let samples:[V4]=[tyre,tyre-V4(0,8,0,0),V4(0.74,y,6,0),V4(0.74,y-6,6,0),V4(0.74,y,6,1),V4(0.74,10.6,-3.1,0),V4(360,y,6,1)]
    let buffer=try #require(d.makeBuffer(length:samples.count*16,options:.storageModeShared))
    let output=try #require(d.makeBuffer(length:buffer.length,options:.storageModeShared))
    buffer.put(samples)
    let inputs=[lights.buffer,buffer,output]
    let queue=try Queue4(d,resources:inputs)
    func read()throws->[V4] {
        try queue.run(pipeline,[inputs],MTLSize(width:samples.count,height:1,depth:1),MTLSize(width:8,height:1,depth:1))
        return output.array(V4.self,count:samples.count)
    }
    let results=try read()
    #expect(results[0].w<0.07 && results[1].w==1)
    #expect(results[2].z>0.31 && results[2].z>results[2].x)
    #expect(results[3]==V4(0,0,0,1) && results[4].z>results[2].z)
    #expect(results[5].x>0.15 && results[5].x>results[5].y*9)
    #expect(results[6]==V4(0,0,0,1))
    lights.begin(focus:.zero,daylight:0)
    let clear=try read()
    #expect(clear.allSatisfy{$0==V4(0,0,0,1)})
    // Many beams may traverse the same cell. Contacts in the cell win.
    for _ in 0..<40 {
        lights.project(model,AutoInstance(model,[0,11,-16]),driving:true)
    }
    lights.project(model,pose,driving:true)
    #expect(lights.occupants(tyre.xyz3.plane)[0]==15)
    #expect(try read()[0].w<0.07)
}
