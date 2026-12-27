import Foundation
import simd

extension Exterior {
    /// Paris Agreement forum. Broad planted terraces step back towards the
    /// photovoltaic garden, with a separate, triangulated winter garden.
    mutating func climateForum() {
        slab(0,0,0.026,73.7,57.73,Finish.grass)
        let plaza=Loop([0,2.31],[34.61,24.49],8.47)
        volume(plaza,0.016,0.188,Finish.slate,roof:Finish.limestone)
        let wing=Loop([12.3,-3.61],[9.82,5.18],2.777)
        volume(wing,0.173,4.738,Finish.glass)
        volume(wing.scaled(1.077),4.738,5.072,Finish.limestone,roof:Finish.planted,bottom:Finish.timber)
        for i in 0..<3 {
            let k=Float(i),base=0.169+5.07*k,top=base+5.07
            let c=V2(-11.018-1.403*k,-2.488-1.59*k)
            let span=V2(20.818-2.386*k,18.773-2.864*k)
            let facade=Loop(c,span,8.234,segments:6)
            let terrace=Loop(c,span+1.392,9.326,segments:6)
            volume(facade,base,top,Finish.jade)
            volume(terrace,top-0.578,top,Finish.ceramic,roof:Finish.deck,bottom:Finish.timber)
            let edge=terrace.scaled(0.981)
            gardenEdge(edge,top,ratio:0.929)
            fins(facade,from:base,to:top-0.581,spacing:1.847,width:0.144,depth:0.495,material:Finish.cedar,slant:0.234)
            tier=1
            edge.scaled(0.959).along(5.71) { p,_ in
                if i==2 || p.x>c.x+7.65 || p.y>c.y+7.31 {
                    tree(p.x,p.y,2.913+0.548*sin(p.x),top+0.34)
                    glow(p.x,p.y,top+0.797)
                }
            }
            tier=0
        }
        datum=15.379
        // Five sloping arrays shelter a roof walk. Open aisles separate
        // them, leaving the timber structure and the underside visible.
        for j in -2...2 {
            let z = -5.681+3.764*Float(j)
            let span:Float=11.661-0.583*abs(Float(j))
            for i in -5...5 {
                let x = -13.82+Float(i)*2*span/11
                let p=V3(x-span/11+0.037,datum+3.912,z-1.418)
                let q=V3(x+span/11-0.037,datum+2.671,z+1.418)
                let dx=V3(q.x-p.x,0,0)
                quad(p,p+dx,q,q-dx,Finish.solar)
                tier=2
                tube(p,q-dx,0.053,0.053,Finish.steel,sides:4)
                tier=0
            }
            tier=1
            let low=V3(-13.82-span,datum+2.643,z+1.418)
            let high=V3(low.x,datum+3.878,z-1.418)
            let width=V3(2*span,0,0)
            for edge in [low,high] {
                beam(edge,edge+width,0.136,Finish.alloy,0.16)
                for t:Float in [0.09,0.5,0.91] {
                    let p=edge+width*t
                    tube(xyz(p.plane,datum),p,0.129,0.129,Finish.cedar,sides:5)
                }
            }
            tier=0
        }
        let winterGarden=V2(20.34,-3.881)
        glassConservatory(winterGarden)
        let portico=Loop([-8.187,18.11],[7.031,2.487],1.64)
        volume(portico,4.011,4.934,SignPaint.jade.face,roof:Finish.planted,bottom:Finish.timber)
        door(-8.187,16.306,6.871,0.19)
        tier=1
        for s:Float in [-1,1] {
            post(-8.187+s*5.923,19.001,0.128,4.04,0.164,Finish.brass)
            glow(-8.187+s*5.923,19.001,3.834)
        }
        notice("PARIS 2015",at:[-8.187,4.437,20.618],height:0.71,paint:.jade)
        slab(-8.187,26.576,0.159,13.11,4.828,Finish.limestone)
        tier=0
        let pool=Loop([17.43,17.639],[12.498,6.263],5.91)
        volume(pool,0.164,0.442,Finish.white,roof:Finish.pool)
        volume(pool.scaled(0.97),0.438,0.477,Finish.slate,roof:Finish.pool)
        post(17.43,17.639,0.418,1.076,2.35,Finish.pale,sides:24)
        let center=V3(17.43,4.509,17.639)
        post(center.x,center.z,1.076,4.517,0.193,Finish.brass)
        for i in 0..<6 {
            let a=Float(i)*Float.pi/6
            let u=V3(cos(a),0,sin(a))*3.464
            let v=V3(0,3.464,0)
            for j in 0..<26 {
                let b=Float(j)*Float.pi/13,c=b+Float.pi/13
                let p=center+u*cos(b)+v*sin(b),q=center+u*cos(c)+v*sin(c)
                tube(p,q,0.098,0.098,i==1 ? Finish.brass:0x187d78,sides:4)
            }
        }
        tier=1
        for i in -2...2 {
            let y=Float(i)*1.136
            ring(center.x,center.z,center.y+y,sqrt(12-y*y),0.194,Finish.brass,sides:28)
        }
        tier=0
        for i in -5...5 {tree(Float(i)*6.547,-25.178,5.848+cos(Float(i)))}
        for i in -3...3 {tree(35.036,Float(i)*6.447,5.17)}
        for x:Float in [-31.2,-18.456,0.457,2.555,30.841] {tree(x,23.657,5.41)}
    }

    private mutating func glassConservatory(_ center:V2) {
        let n=28,rings=7
        let drum=Loop(count:n) { a in center+V2(cos(a),sin(a))*12.893 }
        volume(drum,0.169,3.532,Finish.curtain)
        volume(drum.scaled(1.021),3.414,3.729,Finish.ceramic,roof:Finish.pale)
        fins(drum,from:0.173,to:3.418,spacing:2.89,width:0.183,depth:0.299,material:Finish.white)
        func vertex(_ i:Int,_ j:Int)->V3 {
            let a=(Float(i)+0.5*Float(j%2))*2*Float.pi/Float(n)
            let b=Float(j)*Float.pi/Float(2*rings)
            let radius=12.879*cos(b)
            return xyz(center+V2(cos(a),sin(a))*radius,3.729+15.38*sin(b))
        }
        let apex=xyz(center,19.109)
        for j in 0..<rings {
            let offset=j%2
            for i in 0..<n {
                let a=vertex(i,j),b=vertex(i+1,j)
                let c=j==rings-1 ? apex:vertex(i+offset,j+1)
                tri(a,b,c,Finish.skylight)
                if j<rings-1 {
                    let d=vertex(i+1+offset,j+1)
                    tri(b,d,c,(i+j)%3==0 ? Finish.skylight:Finish.reflective)
                }
                tier=1
                tube(a,b,0.079,0.079,Finish.alloy,sides:4)
                tube(a,c,0.112,0.112,Finish.white,sides:4)
                if j<rings-1 {tube(b,c,0.111,0.111,Finish.white,sides:4)}
                tier=0
            }
        }
        for j in 0..<6 {
            let a=Float(j)*Float.pi/3
            let p=center+V2(cos(a),sin(a))*12.92
            glow(p.x,p.y,3.26)
        }
    }
}

extension Exterior {
    /// The elevated exhibition bridge links two curved end galleries. Above
    /// it two continuous ribbons surround the daylight slots in the roof.
    mutating func genomeGallery() {
        let promenade=Loop([0,-1.619],[31.331,21.36],9.42)
        volume(promenade,0,0.219,Finish.limestone,roof:Finish.pale)
        let basin=Loop([0,-1.489],[12.533,19.183],6.318)
        volume(basin,0.204,0.431,Finish.steel,roof:Finish.pool)
        let bridge=Loop([0,-3.61],[29.149,6.511],5.278)
        let balcony=bridge.scaled(1.087)
        volume(balcony,9.126,9.698,Finish.white,roof:Finish.deck,bottom:Finish.alloy)
        volume(bridge,9.682,13.376,Finish.curtain)
        volume(balcony,13.372,13.887,Finish.ceramic,roof:Finish.pearl,bottom:Finish.pale)
        fins(bridge,from:9.695,to:13.371,spacing:1.591,width:0.116,depth:0.522,material:Finish.alloy)
        for side:Float in [-1,1] {
            let zone=V2(20.834*side,-3.61)
            let gallery=Loop(zone,[8.621,15.158],7.098)
            let rim=gallery.scaled(1.064)
            volume(gallery,0.186,9.127,Finish.reflective)
            volume(rim,4.238,4.673,Finish.ceramic,roof:Finish.white,bottom:Finish.pale)
            volume(rim,8.969,9.528,Finish.pearl,roof:Finish.planted,bottom:Finish.pale)
            fins(gallery,from:0.239,to:8.984,spacing:2.041,width:0.182,depth:0.657,material:Finish.white,slant:0.438*side)
            let end=Loop([zone.x,6.162],[5.358,3.178],2.896)
            volume(end,9.523,9.866,Finish.steel,roof:Finish.skylight)
            door(zone.x,11.566,4.463,0.226)
            for i in 0...1 {
                let z=Float(i)*9.92-8.574
                let pedestal=V3(side*10.942,0.327,z)
                for j:Float in [-1,1] {
                    tube(pedestal,[pedestal.x+3.93*j,9.13,z],0.421,0.356,Finish.white)
                }
            }
            for i in -4...4 {
                let x=Float(i)*4.956
                block(x,-3.61+side*4.67,14.079,4.481,1.173,0.199,Finish.steel,top:Finish.skylight)
            }
            for i in -1...1 {tree(side*30.748,Float(i)*12.217,5.41)}
        }
        // A shallow public stair rises across the reflecting court. Its
        // centre landing projects below the bridge and out towards the street.
        let entry=Loop([0,1.265],[8.784,6.477],3.634)
        volume(entry,0.414,8.674,Finish.lobby)
        volume(entry.scaled(1.118),8.594,9.139,Finish.pearl,roof:Finish.planted,bottom:Finish.timber)
        fins(entry,from:0.446,to:8.58,spacing:2.784,width:0.166,depth:0.381,material:Finish.brass)
        let canopy=Loop([0,10.157],[8.057,3.581],1.971)
        volume(canopy,4.217,5.246,SignPaint.marine.face,roof:Finish.skylight,bottom:Finish.white)
        block(0,10.566,0.717,13.443,12.522,0.489,Finish.pale,top:Finish.deck)
        for i in 0..<4 {
            let y:Float=0.717-Float(i)*0.156
            block(0,17.162+Float(i)*0.688,y,13.449,0.693,y,Finish.limestone)
        }
        for side:Float in [-1,1] {
            post(side*6.431,12.524,0.644,4.258,0.179,Finish.steel)
            glow(side*6.431,12.524,3.987)
            for i in 0..<3 {tree(side*(11.423+Float(i)*7.526),21.083,4.912)}
        }
        door(0,7.769,6.862,0.716)
        tier=1
        notice("HGP 2003",at:[0,4.691,13.772],height:0.849,paint:.marine)
        tier=0
        datum=13.887
        genomeCanopy()
    }

    private mutating func genomeCanopy() {
        let n=96
        func axis(_ i:Int)->V3 {
            [Float(i)/Float(n)*49.343-24.6715,19.843,-3.61]
        }
        func radial(_ i:Int)->V3 {
            let a=Float(i)*3.548*Float.pi/Float(n)+0.527
            return [0,sin(a),cos(a)]
        }
        for side:Float in [-1,1] {
            let enamel=side<0 ? 0xd96537:0x0d8995
            let extent:Float=5.188*side
            for i in 0..<n {
                let a=radial(i),b=radial(i+1)
                let p=axis(i)+a*extent,q=axis(i+1)+b*extent
                tube(p,q,0.717,0.717,enamel,sides:8,cap:i==n-1 ? Finish.alloy:nil)
                if i==0 {
                    let v=normalize(q-p)
                    tube(p,p-v*0.092,0.717,0.719,Finish.alloy,sides:8,cap:Finish.alloy)
                }
                tier=1
                let inner:Float=side*0.704
                tube(p+a*inner,q+b*inner,0.097,0.097,Finish.beacon,sides:4)
                if i%3==0 {
                    let mid=axis(i),end=mid+a*side*0.077
                    tube(end,p,0.223,0.223,(i%2==0) == (side>0) ? Finish.brass:Finish.white,sides:6)
                    if side>0 {tube(end,mid-a*0.077,0.234,0.234,Finish.alloy,sides:6)}
                }
                if i%12==0 {
                    let x=axis(i).x
                    if side>0 {glow(x,-3.61,14.249)}
                    let foot=V3(x,13.858,p.z)
                    tube(foot,p,0.149,0.112,Finish.steel,sides:5)
                }
                tier=2
                if i%3==0 {
                    tube(p,q,0.744,0.744,Finish.white,sides:8)
                }
                tier=0
            }
        }
    }
}

extension Exterior {
    /// The Montreal Protocol hall. Three broad arcs sweep over a solid
    /// enamel globe. They land at different depths on the roof promenade.
    mutating func ozoneHall() {
        let square=Loop([0,-1],[30.865,23.787],11.068)
        volume(square,0.01,0.197,Finish.limestone,roof:Finish.pale)
        let center=V2(0,-2.471)
        for i in 0...1 {
            let y=Float(i)*4.453+0.191
            let body=Loop(center,[27.831-1.71*Float(i),16.458-1.689*Float(i)],12.03,segments:7)
            let walk=body.scaled(1.083)
            volume(body,y,y+4.188,Finish.curtain)
            volume(walk,y+4.013,y+4.453,Finish.ceramic,roof:Finish.deck,bottom:Finish.white)
            fins(body,from:y,to:y+4.014,spacing:2.477,width:0.125,depth:0.471,material:Finish.white,slant:i==0 ? 0.612:-0.612)
            tier=1
            let rim=walk.scaled(0.988)
            volume(rim,y+4.453,y+5.412,Finish.guardGlass)
            volume(rim,y+5.412,y+5.517,Finish.alloy)
            tier=0
        }
        datum=9.097
        let drum=Loop(count:44) { a in center+V2(cos(a),sin(a))*10.581 }
        volume(drum,datum,datum+0.523,Finish.white,roof:Finish.pool)
        post(0,center.y,9.61,10.785,3.174,Finish.brass,sides:24)
        ring(0,center.y,9.642,7.107,0.177,Finish.beacon)
        ozoneGlobe(xyz(center,17.632))
        let colours=[0x364eae,0x217bbf,0x3ebfc8]
        for layer in 0..<3 {
            let t=Float(layer)
            let rx:Float=25.506-2.412*t,ry:Float=25.935-2.811*t
            let rise:Float=8.101-1.125*t
            func arch(_ i:Int,_ r:Float,_ z:Float)->V3 {
                let a=Float(i)*Float.pi/40
                let depth = -8.451+5.854*t+sin(a)*(6.996-6.741*t)
                return [(rx+r)*cos(a),rise+(ry+r)*sin(a),depth+z]
            }
            for i in 0..<40 {
                let a=arch(i,0,1.367),b=arch(i+1,0,1.367)
                let c=arch(i,1.225,1.367),e=arch(i+1,1.225,1.367)
                let offset=V3(0,0,2.734)
                let enamel=i<9 || i>31 ? colours[layer]:i<17 || i>23 ? [0x584fbd,0x3d82d2,0x40ced1][layer]:[0x7e5ad1,0x55a2e7,0x6ce4df][layer]
                quad(a,b,e,c,enamel)
                quad(a-offset,b-offset,e-offset,c-offset,enamel)
                quad(c,e,e-offset,c-offset,enamel)
                quad(a,b,b-offset,a-offset,Finish.alloy)
                tier=1
                tube(a,b,0.089,0.089,Finish.beacon,sides:4)
                tube(c-offset,e-offset,0.097,0.097,Finish.white,sides:4)
                tier=2
                if i%2==0 {
                    tube(a,a-offset,0.149,0.149,Finish.steel,sides:4)
                    if i%8==0 {glow(a.x,a.z-1.343,a.y-0.191)}
                }
                tier=0
            }
        }
        let gate=Loop([0,15.816],[9.009,3.462],2.244)
        volume(gate,3.597,4.479,SignPaint.cobalt.face,roof:Finish.pearl,bottom:Finish.ceramic)
        door(0,14.025,7.93,0.217)
        slab(0,22.486,0.138,16.572,7.001,Finish.pale)
        tier=1
        notice("MONTREAL 1987",at:[0,4.064,19.313],height:0.72,paint:.cobalt)
        for side:Float in [-1,1] {
            post(side*7.186,18.224,0.176,3.638,0.248,Finish.alloy)
            glow(side*7.186,18.224,3.291)
            let bed=Loop([side*17.77,18.846],[6.179,2.542],2.379)
            volume(bed,0.172,0.657,Finish.limestone,roof:Finish.planted)
            for i in -1...1 {tree(side*17.77+Float(i)*3.919,18.846,4.551,0.629)}
            for i in -2...2 {tree(30.377*side,Float(i)*6.691,4.551)}
        }
        tier=0
    }

    private mutating func ozoneGlobe(_ center:V3) {
        // A low-relief map, with local +z at 34° E. Subdivide the inlays
        // on the sphere itself so that they never sink below the shell.
        func direction(_ degrees:V2)->V3 {
            let a=(degrees.x-34)*Float.pi/180,b=degrees.y*Float.pi/180
            return [cos(b)*sin(a),sin(b),cos(b)*cos(a)]
        }
        let r:Float=7.496
        for i in 0..<32 {
            for j in -7...7 {
                let a=Float(i)*11.25,b=Float(j)*12
                let p=center+direction([a,b])*r,q=center+direction([a+11.25,b])*r
                if j == -7 {tri(p,q,center-V3(0,r,0),Finish.pearl)}
                if j == 7 {tri(p,q,center+V3(0,r,0),Finish.pearl)}
                else {
                    let u=center+direction([a,b+12])*r,v=center+direction([a+11.25,b+12])*r
                    quad(p,q,v,u,j == -7 || j==6 ? 0x9bcfdc:0x246b9a)
                }
            }
        }
        let islands:[(V2,[V2])]=[
            ([18,9],[[-17,15],[-8,34],[13,37],[32,31],[44,12],[51,11],[41,-3],[36,-22],[19,-35],[9,-17],[9,5],[-8,5]]),
            ([82,48],[[2,44],[-8,36],[11,55],[28,70],[46,67],[86,73],[110,74],[139,66],[170,64],[177,56],[135,48],[121,26],[108,21],[105,8],[94,22],[88,22],[77,8],[67,23],[52,24],[45,16],[33,31],[26,40]]),
            ([135,-26],[[114,-23],[127,-14],[140,-17],[145,-11],[154,-26],[149,-38],[134,-33],[115,-35]]),
            ([-60,-13],[[-78,8],[-63,11],[-50,0],[-36,-9],[-52,-32],[-68,-56],[-76,-19]]),
            ([-106,47],[[-165,67],[-115,70],[-78,60],[-60,51],[-79,31],[-84,17],[-101,22],[-123,42],[-138,57],[-162,58]]),
            ([-42,73],[[-60,77],[-28,83],[-19,72],[-45,61]]),
            ([121,-5],[[98,5],[122,1],[143,-7],[116,-9]]),
            ([139,37],[[130,32],[141,43],[144,42],[139,35]])]
        let skin=r+0.14
        for (index,land) in islands.enumerated() {
            let (middle,edge)=land
            let pigment=index==5 ? Finish.white:0x62b894
            for k in edge.indices {
                let m=direction(middle),a=direction(edge[k]),b=direction(edge[(k+1)%edge.count])
                func point(_ x:Int,_ y:Int)->V3 {
                    let u=Float(x)*0.25,v=Float(y)*0.25
                    return center+normalize(m+(a-m)*u+(b-m)*v)*skin
                }
                for u in 0..<4 {
                    for v in 0..<(4-u) {
                        let p=point(u,v),q=point(u+1,v),s=point(u,v+1)
                        tri(p,q,s,pigment)
                        if u+v<3 {tri(s,q,point(u+1,v+1),pigment)}
                    }
                    tier=1
                    let left=point(u,4-u),right=point(u+1,3-u)
                    quad(left,right,lerp(center,right,0.941),lerp(center,left,0.941),0x36795c)
                    tier=0
                }
            }
        }
    }
}
