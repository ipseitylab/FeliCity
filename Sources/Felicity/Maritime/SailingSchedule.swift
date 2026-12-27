import Foundation
import simd
import FelicityContracts

extension Sailing {
    mutating func arrive(){
        stage=stage == .sailingOut ? .seaWork:.alongside
        distance=stage == .seaWork ? course.length:0
        elapsed=0;speed=0;hold=nil;deliveredHere=false
        if stage == .alongside {
            if hull == .oceanCarrier {apron=0}
            voyages+=1;condition=max(0,condition-0.055-course.length/480000)
        }
    }
    mutating func leave(){
        stage=stage == .alongside ? .sailingOut:.sailingIn
        elapsed=0;speed=0;hold=nil;deliveredHere=false
    }
    func overlaps(_ other:Sailing)->Bool{
        let margin=(hull.beam+other.hull.beam)*0.55+3
        let a=course.points,b=other.course.points
        for i in 1..<a.count {
            for j in 1..<b.count where TailClearance.overlap(a[i-1],a[i],b[j-1],b[j],radius:margin) {return true}
        }
        return false
    }
    func request(_ span:OpeningBridge,land:Land?=nil)->(call:Bool,inside:Bool){
        guard stage == .sailingIn || stage == .sailingOut else{return (false,false)}
        let bow=hull.length*0.5+2
        var near=false
        for p in course.passages where p.road==span.id {
            if let land,!p.obstructs(course,hull,land) && !span.red {continue}
            let start=p.start-bow,finish=p.finish+bow
            if distance>start && distance<finish {return (true,true)}
            let ahead=stage == .sailingOut ? start-distance:distance-finish
            if ahead>=0 && ahead<max(70,hull.speed*15) {near=true}
        }
        return (near,false)
    }
    mutating func navigate(_ dt:Float,_ spans:[OpeningBridge],land:Land,weather:Environment) {
        previous=xyz(position,level)
        elapsed=min(99999,elapsed+dt)
        level=mixF(level,land.surface(position),1-exp(-dt*1.8))
        if apronStep(dt) {return}
        guard stage == .sailingIn || stage == .sailingOut else{return}
        hold=course.blocked
        let forward=stage == .sailingOut
        let sign:Float=forward ? 1:-1
        let remaining=forward ? course.length-distance:distance
        let brake:Float=hull.freight ? 0.6:1.1
        var limit=remaining
        // A high fixed crossing can become impassable after a surge.
        // Hold before the deck and resume as soon as headroom recovers.
        for crossing in course.fixed ?? [] {
            let head=((forward ? crossing.start:crossing.finish)-distance)*sign-hull.length*0.5-2
            guard head >= -0.1,head<205,crossing.obstructs(course,hull,land) else{continue}
            limit=min(limit,max(0,head-2.5))
            if limit<0.33 {hold = .channelBridge}
        }
        for crossing in course.passages {
            if !crossing.obstructs(course,hull,land){continue}
            let start=forward ? crossing.start:crossing.finish
            let head=(start-distance)*sign-hull.length*0.5-2
            guard head > -0.1,head<180,let span=spans.first(where:{$0.id==crossing.road}) else{continue}
            if !span.clear && head-1.8<limit {
                limit=max(0,head-1.8)
                if limit<0.36 {hold = .spanHold}
            }
        }
        let surf=land.fluid(position)
        var target=hull.speed*max(0.52,1-weather.wet*0.25-weather.velocity*0.007)
        if surf.x>0.1 {
            let current=V2(surf.y,surf.z)/surf.x
            target+=clamp(dot(current,direction),-1.86,1.42)
        }
        if weather.state == .mist {target*=0.68}
        if course.blocked != nil {limit=0}
        let look=min(remaining,hull.length*0.46+speed*speed/(2*brake)+1.2)
        let next=clamp(distance+look*sign,0,course.length)
        let available=ShippingLane.sounding(course.at(next),course.heading(next),hull:hull,land:land)
        if available<hull.minimumDepth {
            limit=min(limit,max(0,look-hull.length*0.46-1.1))
            if limit<0.2 || speed<=0.3 {hold = .shallowChannel;limit=0}
        }
        let bend=1-dot(direction,course.heading(next)*sign)
        if bend>0.008 {target=min(target,hull.speed/(1+2.6*bend))}
        if min(distance,course.length-distance)<hull.length {target=min(4.7,target)}
        let wanted=min(max(0,target),sqrt(2*brake*limit))
        speed=clamp(wanted,speed-dt*brake,speed+dt*(hull.freight ? 0.36:0.76))
        speed=min(speed,limit/dt)
        distance=clamp(distance+sign*speed*dt,0,course.length)
        if remaining-speed*dt<0.035 && hold==nil {arrive()}
    }
}

extension OpeningBridge {
    /// Travel to the first deck edge along the current vessel heading.
    func ferry(_ p:V3,heading:V2)->Float? {
        let d=local(p),crossing=dot(heading,perp(axis))
        guard abs(crossing)>0.28,abs(d.y)<230 else{return nil}
        let along = -d.y/crossing
        let beam=SeaHull.passengerCat
        if along < -beam.length-halfWidth || abs(d.x+dot(heading,axis)*along)>radius {return nil}
        if p.y+beam.mast+1.9<center.y {return nil}
        return along-halfWidth/abs(crossing)-beam.length*0.5-2
    }
    func update(_ dt:Float,ships:[Sailing],traffic:[Move],land:Land?=nil)->Self {
        var demand=0,queue=0
        var inside=false,busy=false
        for ship in ships {
            let watch=ship.request(self,land:land)
            if watch.call {demand+=1}
            if watch.inside {inside=true}
        }
        for m in traffic where m.kind==5 {
            if let d=ferry(m.position,heading:m.dir),d<138 {
                demand+=1
                if d<0 {inside=true}
            }
        }
        if demand==0 && state == .roadOpen && order != .waterPriority {
            var b=self;b.elapsed=min(99999,b.elapsed+dt);b.waiting=0;b.requests=0;return b
        }
        for m in traffic where m.travelsOnRoad && m.road==id {
            if deckOccupied(m){busy=true}
            if m.wait>0.5 && abs(local(m.position).x)<stopLine+130 {queue+=1}
        }
        var b=self
        b.tick(dt,requests:demand,shipInside:inside,deckBusy:busy,queue:queue)
        return b
    }
}
extension Town {
    mutating func sail(_ dt:Float,land:Land?,traffic:[Move]){
        guard var harbor=self.harbor else{return}
        self.harbor=nil
        for i in harbor.bridges.indices {
            let b=harbor.bridges[i].update(dt,ships:harbor.services,traffic:traffic,land:land)
            harbor.bridges[i]=b
            if b.red {lift[b.id]=true}else{lift[b.id]=nil}
        }
        if let land {
            for i in harbor.services.indices {
                let before=harbor.services[i].elapsed
                harbor.services[i].navigate(dt,harbor.bridges,land:land,weather:environment)
                let s=harbor.services[i]
                guard s.stage == .alongside || s.stage == .seaWork else{continue}
                if before==0 || s.elapsed<before || Int(s.elapsed) != Int(before) || s.elapsed>=99999 {
                    harbor.turnaround(i,town:&self,land:land)
                }
            }
        }
        self.harbor=harbor
    }
    func boomLimit(_ move:Move,brake:Float)->Float?{
        guard let harbor,!harbor.bridges.isEmpty else{return nil}
        if move.kind==5 {
            var best:Float?
            for span in harbor.bridges where !span.clear {
                if let gap=span.ferry(move.position,heading:move.dir),gap >= -0.2 {
                    best=min(best ?? .infinity,max(0,gap-1))
                }
            }
            return best
        }
        guard move.travelsOnRoad,let span=harbor.span(move.road) else{return nil}
        return span.limit(move.position,heading:move.dir,extent:move.dimensions.x*0.5,speed:move.rate,brake:brake)
    }
}
