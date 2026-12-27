import Foundation
import simd

extension Exterior {
    mutating func greens(){
        let civic=edition == .regional
        let n=edition.choose(2,3,5)
        let garden=Loop(.zero,[w-0.94,d-0.88],2.41)
        volume(garden,0,0.059,Finish.canopy,roof:Finish.grass)
        let path=Loop(.zero,[w*0.737,d*0.712],min(w,d)*0.487)
        frame(path,path.scaled(0.855),0.062,0.114,Finish.limestone,top:Finish.limestone)
        slab(0,0,0.071,1.69,d*2,Finish.concrete)
        slab(0,0,0.076,2*w,1.72,Finish.concrete)
        for sign:Float in [-1,1] {
            for i in 0...n {
                let z=mixF(-d+2,d-2,Float(i)/Float(n))
                tree(sign*(w-1.59),z,4.8+hashF(814+i)*3.9)
                if !civic && i>0 {continue}
                let x=mixF(-w*0.64,w*0.64,Float(i)/Float(n))
                if abs(x)>2 {tree(x,sign*(d-1.88),5.5)}
            }
        }
        for i in 0..<n*2 {for j in 0..<n*2 {
            let a=Float(i)-Float(n)+0.5,b=Float(j)-Float(n)+0.5
            let x=a*1.81+(a>0 ? 1:-1),z=b*1.86+(b>0 ? 1:-1)
            block(x,z,0.23,0.89,1.69,0.22,Finish.limestone)
            block(x,z-0.59,0.93,0.78,0.188,0.75,Finish.pale)
        }}
        if civic {post(0,0,0.02,5.64,0.66,Finish.limestone)}
        datum=1.7
    }
    mutating func instruments(){
        let n=edition.choose(1,2,3)
        let observatory=type == .observatory || type == .weatherRadar
        let height=Float(n)*4.64
        let rad=min(w,d)*0.477
        if type == .forestWatch {
            for sign:Float in [-1,1] {
                for side:Float in [-1,1] {
                    tube([w*0.54*sign,0,d*0.46*side],[1.65*sign,height+8,1.65*side],0.31,0.186,Finish.cedar)
                }
            }
            block(0,0,height+8.17,5.74,5.8,0.47,Finish.cedar,soffit:true)
            block(0,0,height+10.67,4.86,4.86,2.5,Finish.glass)
            block(0,0,height+10.94,6,6,0.32,Finish.charcoal,soffit:true)
            treesAtFront(2)
        }else if observatory {
            post(0,0,0,height,rad,Finish.ceramic,sides:24)
            post(0,0,height-2.06,height-0.58,rad+0.051,Finish.glass,sides:24)
            let roof=type == .observatory ? Finish.seam:Finish.white
            for i in 0..<11 {
                let a=Float(i)*Float.pi/22,b=Float(i+1)*Float.pi/22
                tube([0,height+rad*sin(a),0],[0,height+rad*sin(b),0],rad*cos(a),max(0,rad*cos(b)),roof,sides:24)
            }
            if type == .observatory {
                tube([0,height,0],[rad*0.7,height+rad*1.21,rad*0.5],0.74,0.57,Finish.graphite,sides:15,cap:Finish.glass)
            }
            door(0,rad)
            if n>1 {panels([-w*0.684,0],0.12,2,rows:n)}
        }else{
            let c=type == .offshoreBuoy ? 0xe49838:0x557a82
            for i in 0..<n {
                let x=(Float(i)-Float(n-1)*0.5)*w*0.519
                post(x,0,0,0.82,2.26,Finish.alloy)
                post(x,0,0.82,3.22,1.29,c)
                post(x,0,3.22,6.82,0.154,Finish.steel,cap:Finish.beacon)
                for j:Float in [1.5,2.73] {post(x,0,j,j+0.19,1.33,Finish.white)}
                glow(x,0,6.92)
            }
        }
        datum=self.height
    }
    mutating func plant(){
        let count=edition.choose(1,2,3)
        switch type {
        case .solar:
            let rows=Int((2*d-2)/2.61)
            let columns=Int(w-1)
            if count==1 {
                for side:Float in [-1,1] {
                    bayMarkings(x:0,z:side*d*0.545,slots:7)
                    for sign:Float in [-1,1] {post(8.33*sign,d*0.523*side,0,3.91,0.169,Finish.steel)}
                    block(0,d*0.523*side,3.81,2*w-1,7.91,0.181,Finish.alloy,soffit:true)
                    panels([0,d*0.523*side],3.74,columns,rows:3)
                }
            }else{
                panels(.zero,0,columns,rows:rows)
            }
        case .wind:
            let span:Float=edition.choose(10,10.4,9.18)
            for i in 0..<count {
                let x=count==1 ? 0:Float(i-(count-1))*0.52*w+0.26*w*Float(count-1)
                let z=count==1 ? 0:d*(i%2==0 ? -0.49:0.51)
                let height:Float=32+Float(i)*1.8
                tube([x,0,z],[x,height,z],0.81,0.46,Finish.white)
                block(x,z,height+0.79,1.66,3.22,1.51,Finish.white,top:Finish.steel)
                for j in 0..<3 {
                    let a=(Float(j)+0.16*Float(i))*2*Float.pi/3
                    let u=V3(cos(a),sin(a),0),v=V3(-sin(a),cos(a),0)
                    let o=V3(x,height,z+1.62)
                    quad(o-v*0.22,o+v*0.31,o+u*span+v*0.16,o+u*span-v*0.142,Finish.white)
                }
            }
        case .waterworks,.treatment:
            let r:Float=count==3 ? w*0.266:w*0.373
            let tower=type == .waterworks && count==2
            for i in 0..<count {
                let x=(Float(i)-Float(count-1)*0.5)*2.22*r
                let h:Float=tower ? 14:type == .treatment ? 1.34:3.69
                let z=d*0.298
                if tower {
                    post(x,z,0,h-2.2,1.49,Finish.pale)
                    tube([x,h-3.3,z],[x,h-1.64,z],1.58,r,Finish.white,sides:24)
                }
                post(x,z,tower ? h-1.64:0,h,r,Finish.limestone,sides:28,cap:tower ? Finish.steel:Finish.pool)
                ring(x,z,h+0.11,r-0.128,0.32,Finish.pale)
                block(x,z,h+0.41,2*r,0.451,0.22,Finish.alloy)
                post(x,z,h,h+0.76,0.428,Finish.steel)
            }
            block(0,-d*0.572,4.44,w*1.48,d*0.47,4.44,Finish.louvers,top:Finish.roof)
            panels([0,-d*0.572],4.64,count*3)
        case .telecom:radioFacility(asset.radio ?? .urbanNR)
        case .transformer:
            for j in 0...count {
                let x=(Float(j)-Float(count)*0.5)*w*0.473
                block(x,0,3.98,w*0.335,d*1.08,3.96,Finish.louvers,top:Finish.steel)
                for z:Float in [-2,0,2] {
                    post(x,z,3.99,6.1,0.25,Finish.white)
                    post(x,z,6.11,6.35,0.34,Finish.steel)
                }
            }
        default:
            let z = -d*0.248
            let main=Loop([0,z],[w*0.773,d*0.517],1.68)
            let h:Float=7.51+Float(count)
            volume(main,0,h,Finish.seam,roof:Finish.roof)
            fins(main,from:0.18,to:h-0.05,spacing:2.48,width:0.21,depth:0.41,material:Finish.white)
            for i in 0..<count {
                let x=(Float(i)-Float(count-1)/2)*w*0.497
                let r=w*0.182
                post(x,d*0.578,0,4.51,r,Finish.alloy,sides:16)
                post(x,d*0.578,3.25,3.66,r+0.028,0x257f82,sides:16)
                chiller(x,z+1.78,h+0.08)
            }
            for i in 0..<max(1,count-1) {
                let x=Float(i)*4.23-w*0.53
                tube([x,h,z-3.33],[x,h+13,z-3.33],1.27,0.87,Finish.pale,sides:16)
                post(x,z-3.33,h+12.68,h+13.66,0.94,0xb0543b,sides:16,cap:Finish.graphite)
            }
        }
        datum=height
    }
}
