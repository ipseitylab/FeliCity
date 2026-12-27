import simd
import Foundation

extension Exterior {
    /// An outpatient pavilion, a terraced medical block and a connected
    /// two-wing campus share the same raised entry and ambulance forecourt.
    mutating func medicalCentre() {
        let hospital=type == .hospital
        let tall=edition == .regional
        let podium:Float=hospital ? 7.82:4.7
        let back = -d*0.156
        let mass=Loop([0,back],[w*0.908,d*0.724],w*0.335,segments:7)
        let lobby=mass.scaled(0.901)
        volume(lobby,0,podium-0.46,Finish.curtain)
        colonnade(mass.scaled(0.963),podium-0.39,tall ? 5.45:3.69)
        fins(lobby,from:0.15,to:podium-0.51,spacing:1.61,width:0.085,depth:0.32,material:Finish.steel)
        // Thin, bright reveals. A bronze soffit turns up at the rounded edge.
        let roof=mass.scaled(1.019)
        volume(roof,podium-0.51,podium,Finish.white,roof:Finish.roof)
        frame(roof,lobby,podium-0.63,podium-0.51,Finish.pale,top:Finish.white,bottom:Finish.timber)
        if hospital {
            frame(mass.scaled(0.985),lobby,3.98,4.36,Finish.white,top:Finish.pale,bottom:Finish.timber)
            volume(mass.scaled(0.978),4.32,5.16,Finish.jade)
        }
        gardenEdge(roof.scaled(0.968),podium,ratio:0.905,trees:tall)
        let face=back+d*0.724*0.901
        let height=podium+Float(max(1,spec.floors-(hospital ? 2:1)))*3.56
        medicalWards(podium:podium,back:back,height:height,hospital:hospital)
        datum=height+0.48
        ambulanceCourt(podium:podium,face:face)
    }
    private mutating func medicalWards(podium:Float,back:Float,height:Float,hospital:Bool) {
        switch edition {
        case .local:
            let v=Loop([0,back-0.79],[w*0.702,d*0.515],w*0.33,rotation:-0.093)
            ward(v,podium,height,glaze:Finish.jade,fin:Finish.white,group:1)
            if !hospital {panels([0,-2],height+0.46,3)}
        case .district:
            let q=V2(-w*0.058,back-d*0.047)
            let major=Loop(q,[w*0.764,d*0.503],d*0.304,rotation:0.089)
            let split=podium+3.56*Float(hospital ? 3:1)
            ward(major,podium,split,glaze:Finish.curtain,fin:Finish.white,group:1,terrace:true)
            if height>split+0.64 {
                let next=Loop(q+V2(w*0.10,-0.42),[w*0.594,d*0.38],d*0.311,rotation:-0.055)
                ward(next,split+0.20,height,glaze:Finish.glass,fin:Finish.pale,group:2)
            }
            let tower=Loop([w*0.527,back-0.4],[w*0.163,d*0.41],1.17)
            volume(tower,podium,height+1.17,Finish.louvers,roof:Finish.alloy)
            fins(tower,from:podium,to:height+1.18,spacing:0.86,width:0.255,material:Finish.white)
        case .regional:
            let left=Loop([-w*0.378,back-0.76],[w*0.37,d*0.544],min(d*0.284,w*0.28),rotation:-0.129)
            let right=Loop([w*0.384,back-1.11],[w*0.304,d*0.49],w*0.19,rotation:0.156)
            let lower=max(podium+3.56,height-(hospital ? 10.68:3.56))
            ward(left,podium,height,glaze:Finish.curtain,fin:Finish.white,group:2)
            ward(right,podium,lower,glaze:Finish.jade,fin:Finish.white,group:1,terrace:true)
            // The atrium extends above the podium. A planted, cantilevered
            // bridge connects the two wards with no extra enclosed floors.
            let lanternTop=podium+(lower-podium)*0.6
            lantern([w*0.042,back-0.93],podium,lanternTop,[w*0.208,d*0.22])
            if lower>podium+6.2 {
                let bridge=Loop([w*0.016,back+d*0.23],[w*0.21,d*0.081],1.06)
                volume(bridge,lower-4.71,lower-1.48,Finish.jade,roof:Finish.planted,bottom:Finish.timber)
                for y in [lower-4.71,lower-1.55] {volume(bridge.scaled(1.03),y,y+0.25,Finish.white)}
            }
            let end=Loop([-w*0.42,back-1.08],[w*0.23,d*0.246],w*0.12)
            volume(end,height+0.34,height+3.1,Finish.louvers,roof:Finish.roof)
            fins(end,from:height+0.4,to:height+3.03,spacing:0.87,depth:0.32,material:Finish.pale)
            panels([-w*0.43,back-1.1],height+3.1,max(2,Int(w*0.19)),rows:2)
        }
    }
    private mutating func ambulanceCourt(podium:Float,face:Float) {
        // Public entrance and separate pull-in. Signage is human scale.
        let entrance = -w*0.172
        door(entrance,face+0.032,min(w*0.67,5.16))
        slab(0,face+(d-face)*0.5,0.09,2*w-0.94,d-face,Finish.concrete)
        let zone=d-face
        let pathz=face+zone*0.697
        slab(0,pathz,0.113,2*w-1.16,zone*0.463,Finish.asphalt)
        let edge=Loop([entrance,face+zone*0.244],[w*0.58,zone*0.397],min(2.85,zone*0.3))
        volume(edge,3.73,4.08,Finish.white,roof:Finish.deck,bottom:Finish.timber)
        volume(edge.scaled(1.01),3.77,3.86,accent)
        for sign:Float in [-1,1]{
            let root=V2(entrance+sign*w*0.38,face+zone*0.503)
            for ray:Float in [-1,1] {
                tube(xyz(root,0.08),xyz(root+V2(ray*1.07,0.04),3.77),0.111,0.128,Finish.white)
            }
            glow(root.x,root.y,3.67)
            tier=1
            if w>13 {
                let ex=(w-0.91)*sign
                block(ex,face+0.72,0.52,1.26,1.19,0.5,Finish.white,top:Finish.planted)
                tree(ex,face+0.72,3.13,0.47)
            }
            tier=0
        }
        let marker=w*0.595
        let mast=Loop([marker,face+0.823],[1.49,0.61],0.49)
        volume(mast,0,podium+2.15,accent,roof:Finish.steel)
        rescueMark(marker,face+1.46,podium+0.27,1.06)
        tier=2
        for j in -3...3 {slab(entrance+Float(j)*0.451,pathz,0.138,0.25,zone*0.43,0xd9d8ce)}
        for k in 0..<4 {
            block(marker,face+1.478,podium-1.54-Float(k)*0.325,k==0 ? 1.96:1.24,0.044,0.143,Finish.white)
        }
        tier=0
    }

    mutating func ward(_ plan:Loop,_ base:Float,_ height:Float,glaze:Int,fin:Int,group:Int,terrace:Bool=false) {
        let n=max(1,Int(((height-base)/3.56).rounded()))
        let level=(height-base)/Float(n)
        volume(plan,base,height,glaze,roof:Finish.roof)
        let exterior=plan.scaled(1.063)
        for i in 0..<n {
            let y=base+Float(i)*level
            let major=i%group==0
            let edge=major ? exterior:plan.scaled(1.036)
            tier=major ? 0:1
            frame(edge,plan.scaled(0.998),y,y+(major ? 0.66:0.29),fin,top:Finish.pale,bottom:Finish.white)
            if major {
                tier=1
                volume(edge.scaled(1.0017),y+0.097,y+0.157,Finish.charcoal)
            }
        }
        tier=0
        let top=plan.scaled(1.08)
        volume(top,height-0.16,height+0.36,fin,roof:terrace ? Finish.planted:Finish.roof)
        frame(top,plan,height+0.36,height+0.73,Finish.white,top:Finish.steel)
        fins(plan,from:base+0.2,to:height-0.1,spacing:group==1 ? 1.87:1.54,width:0.115,depth:0.37,material:fin,slant:0.075)
        if terrace {gardenEdge(plan.scaled(0.91),height+0.36,ratio:0.82,trees:true)}
        else if edition != .regional {chiller(plan.center.x,plan.center.y-1.72,height+0.38)}
        tier=0
    }
}
