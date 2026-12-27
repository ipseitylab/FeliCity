import Testing
import Foundation
import simd
import CivicCore
@testable import Felicity

struct PlatformQueueTests {
    @Test func queueFollowsActiveDirectionStopsAndBoardings()throws {
        var line=Line(id:41,mode:.bus,stops:[[0,0],[100,0],[200,0],[300,0]])
        line.fleet=LineFleet(skipped:[1],dwell:20,offset:0)
        line.dispatches=line.timetable(Railway(),8)
        let tab=try #require(line.dispatches)
        let record=StationCall(FelCall(start:28800,line:41,back:1,stop:1,boarded:12,alighted:0,aboard:12,
                                       changing:0,waited:720,earned:200,spare:0))
        var post=StopPost(road:1,side:1,origin:[0,3,0],front:[1,0],canopy:true,
                          services:[.init(line:41,ordinal:3,paint:0)])
        var queue=PlatformQueue()
        queue.refresh([record],hour:8,lines:[41:line])
        let due=28800+Double(tab.journey-tab.arrivals[1])
        #expect(queue.count(post,at:due)==0)
        post.services[0].inbound=true
        #expect(queue.count(post,at:due-125)==0)
        #expect(queue.count(post,at:due-60)==6)
        #expect(queue.count(post,at:due)==12)
        #expect(queue.count(post,at:due+10)==6)
        #expect(queue.count(post,at:due+21)==0)
        post.services[0].ordinal=2
        #expect(queue.count(post,at:due)==0)
        post.services[0].ordinal=3
        queue.refresh([],hour:8,lines:[41:line])
        #expect(queue.count(post,at:due)==0)
    }
    @Test func directionAndCanopyFixtures()throws {
        let p=StopPost(road:1,side:-1,origin:[0,2,0],front:[-1,0],canopy:true,services:[],grade:0.021)
        var q=p
        q.origin.y=12
        q.rapid=RapidPlatform(raised:true,left:true,width:3.15,reach:9)
        let table=LightCensus.clusters([[30,8,11]],shelters:[p,q])
        #expect(table[1].y==9)
        #expect(table.suffix(9).filter{$0.w==2 && $0.z>0 && $0.y>14}.count==6)
        #expect(table.suffix(9).filter{$0.w==2 && $0.z<0 && $0.y<5}.count==2)
        for (post,n) in [(p,5),(q,22)] {
            var visitors=[V3]()
            let sign:Float=post.rapid==nil ? -1:1
            for k in 0..<n {
                let v=PlatformVisitor(post,k)
                #expect(v.feet.z*sign>0.15 && dot(v.direction,V2(0,-sign))>0.5)
                #expect(visitors.allSatisfy{distance_squared(v.feet,$0)>0.25})
                visitors.append(v.feet)
            }
        }
    }
}

