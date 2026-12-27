import Testing
import Foundation
import simd
@testable import Felicity

struct GaitTests {
    @Test func gluedFeetAndSmoothToeOff(){
        var maxSlip:Float=0,prev:Float?,gap:Float=0
        var swing:Float=0
        for i in 0...1000 {
            let t=Float(i)/1000
            let f=FootPlant(phase:t,span:1.284,effort:1)
            if let prev {gap=max(gap,abs(f.forward-prev))}
            prev=f.forward
            if f.stance {maxSlip=max(maxSlip,abs(f.forward+t*1.284-1.284*0.29))}
            else{swing=max(f.sole,swing)}
            let contact=f.sole-0.079*cos(f.angle)-max(0.181*sin(f.angle),-0.087*sin(f.angle))
            if i%29==0 {#expect(contact > -0.0001)}
        }
        #expect(maxSlip<0.0001 && gap<0.005 && swing>0.145)
        let rest=FootPlant(phase:0.384,span:1.284,effort:0)
        #expect(rest.forward==0 && rest.angle==0 && rest.sole==0.079)
    }
    @Test func skinFitsAcrossLevels() {
        var mesh=PersonMesh()
        var counts=[Int]()
        for i in 0...3 {
            counts.removeAll(keepingCapacity:true)
            for j in 0...3 {
                let start=mesh.indices.count
                mesh.body(i,j);counts.append(mesh.indices.count-start)
            }
            #expect(counts[0]>counts[1] && counts[1]>counts[2] && counts[2]>counts[3])
        }
        #expect(mesh.indices.allSatisfy{Int($0)<mesh.vertices.count})
        #expect(mesh.vertices.allSatisfy{v in
            let n=Int(v.n.w)
            return v.p.x.isFinite && abs(v.p.y)<1.85 && abs(length(v.n.xyz3)-1)<0.03 &&
                   (n&31)<WalkPose.bones && ((n>>5)&31)<WalkPose.bones
        })
        let bytes=mesh.vertices.count*MemoryLayout<WalkVertex>.stride+mesh.indices.count*MemoryLayout<UInt32>.stride
        print("Four pedestrian skins · \(bytes) bytes · \(mesh.indices.count/3) faces")
        #expect(bytes<3_000_000)
        #expect(MemoryLayout<WalkVertex>.stride==32 && WalkPose.rows==50)
    }
    @Test func walkOnSlopesAndPausedIdleAreStable(){
        let route=[V3(0,2,-14),V3(0,3,0),V3(1,3.2,3),V3(8,3.6,5)]
        var v=Move(route:route,road:7,rate:1.47,kind:4,length:24,destination:3,origin:2)
        v.guide=Itinerary(user:.pedestrian,distance:24)
        var rows=[V4](repeating:.zero,count:WalkPose.rows)
        for i in 0..<158 {
            _=v.advance(0.1)
            let gait=WalkPose(v,blend:0.8,id:193,clock:Float(i)/10)
            rows.withUnsafeMutableBufferPointer{gait.write(v,blend:0.8,into:$0)}
            #expect(rows.allSatisfy{r in r.x.isFinite && r.y.isFinite && r.z.isFinite && r.w.isFinite})
            func mapped(_ bone:Int,_ p:V3)->V3 {
                let x=rows[bone*3],y=rows[bone*3+1],z=rows[bone*3+2]
                let q=x.xyz3*p.x+y.xyz3*p.y+z.xyz3*p.z
                return q+V3(x.w,y.w,z.w)
            }
            let foot=mapped(5,WalkPose.ankle(-1))
            let end=mapped(4,WalkPose.ankle(-1))
            #expect(distance(foot,end)<0.005)
        }
        v.rate=0
        let idle=WalkPose(v,blend:1,id:193,clock:17.1)
        rows.withUnsafeMutableBufferPointer{idle.write(v,blend:1,into:$0)}
        let held=rows
        rows.withUnsafeMutableBufferPointer{idle.write(v,blend:1,into:$0)}
        #expect(rows==held)
    }
}
