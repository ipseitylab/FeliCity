import Foundation
import simd

extension Exterior {
    /// The ceremonial axis stays open from the street to the entrance.
    /// Four framed murals stand in staggered pairs outside the stair landings.
    mutating func antiFascistHall() {
        slab(0,0,0.022,61.912,53.847,Finish.grass)
        block(0,1.171,0.106,58.423,49.328,0.101,Finish.slate,top:Finish.concrete)
        slab(0,17.128,0.138,13.172,19.682,Finish.pale)
        block(0,-8.744,0.527,56.644,27.651,0.437,Finish.charcoal,top:Finish.slate)
        block(0,-8.744,1.859,56.117,27.144,1.337,Finish.concrete)
        block(0,-8.744,2.043,56.477,27.454,0.221,Finish.limestone,top:Finish.pale)
        memorialStairs(0,12.866)
        for sign:Float in [-1,1] {
            memorialStairs(sign*19.22,5.419)
            stoneRail(sign*6.914,sign*16.051,4.663)
            stoneRail(sign*22.376,sign*27.721,4.663)
            for i in 0...2 {
                let x=sign*(8.286+Float(i)*3.144)
                block(x,4.891,1.522,2.706,0.136,0.693,Finish.slate)
                block(x,4.972,1.438,2.518,0.051,0.516,Finish.concrete)
            }
        }
        remembrancePortal()
        for side:Float in [-1,1] {remembranceWing(side)}
        victoryMedallion([0,10.34,1.53],2.84)
        notice("反法西斯纪念馆",at:[0,6.81,1.58],height:0.98,width:8.03)
        let panels:[V3]=[[-23.51,3.07,13.53],[-12.26,3.07,10.33],[12.26,3.07,10.33],[23.51,3.07,13.53]]
        for (index,p) in panels.enumerated() {
            let x=p.x,z=p.z-0.523
            block(x,z,0.45,10.976,1.986,0.357,Finish.slate,top:Finish.pale)
            block(x,z,0.879,10.701,1.547,0.431,Finish.concrete,top:Finish.charcoal)
            block(x,z,5.348,10.465,0.986,4.501,Finish.charcoal)
            block(x,z,5.479,10.567,1.087,0.154,Finish.slate,top:Finish.pale)
            for s:Float in [-1,1] {
                block(x+5.044*s,p.z,5.329,0.216,0.184,4.435,Finish.slate)
                block(x+4.901*s,p.z,5.136,0.041,0.079,4.118,Finish.brass)
                let px=x+s*3.349
                block(px,z+1.286,0.264,0.714,0.296,0.143,Finish.charcoal,top:Finish.beacon)
                glow(px,z+1.29,0.318)
            }
            for y:Float in [1.018,5.127] {block(x,p.z,y,9.823,0.091,0.047,Finish.brass)}
            tier=0
            victoryRelief(index,p)
        }
        tier=0
        memorialGrounds()
        datum=18.64
    }

    private mutating func memorialStairs(_ x:Float,_ span:Float) {
        let n=12
        let tread:Float=0.414,rise:Float=1.908/Float(n)
        for i in 0..<n {
            let z=4.982+(Float(i)+0.5)*tread
            let y=2.043-Float(i)*rise
            block(x,z,y,span,tread+0.003,y-0.112,Finish.concrete,top:Finish.pale,omit:1)
        }
        for sign:Float in [-1,1] {
            let p=x+sign*(span/2+0.186)
            let a=V3(p,2.289,4.791),b=V3(p,0.384,10.008)
            beam(a,b,0.417,Finish.limestone,0.394)
            tier=1
            for i in 0...4 {
                let q=lerp(a,b,Float(i)*0.25)
                block(q.x,q.z,q.y+0.764,0.216,0.216,0.862,Finish.pale)
                block(q.x,q.z,q.y+0.822,0.269,0.269,0.107,Finish.limestone)
            }
            let up=V3(0,0.681,0)
            beam(a+up,b+up,0.159,Finish.limestone,0.153)
            tier=0
        }
    }

    private mutating func stoneRail(_ x:Float,_ end:Float,_ z:Float) {
        tier=1
        let count=Int(ceil(abs(x-end)/1.741))
        for i in 0...count {
            let p=mixF(x,end,Float(i)/Float(count))
            block(p,z,3.136,0.231,0.24,1.107,Finish.pale)
            block(p,z,3.186,0.304,0.309,0.118,Finish.limestone)
            if i<count {
                let q=mixF(x,end,Float(i+1)/Float(count))
                block((p+q)/2,z,2.741,abs(p-q),0.152,0.543,Finish.concrete)
                block((p+q)/2,z,2.938,abs(p-q),0.184,0.143,Finish.limestone)
            }
        }
        tier=0
    }

    /// A deep opening is cut into the middle of the stone volume. Three
    /// receding metal reveals lead to a pair of recessed glazed vestibules.
    private mutating func remembrancePortal() {
        let bronze=0x55483a
        block(0,-11.431,18.46,22.946,20.427,16.437,Finish.concrete,top:Finish.slate)
        block(0,0.138,15.503,11.634,2.724,9.491,Finish.charcoal,top:Finish.slate,soffit:true)
        block(0,1.461,7.392,9.731,0.119,1.221,0x27282a)
        block(0,-8.891,18.64,23.132,25.838,3.12,Finish.limestone,top:Finish.roof,soffit:true)
        block(0,-8.891,18.731,23.179,25.886,0.137,Finish.steel,top:Finish.pale)
        screen(0,-8.891,18.731,23.096,25.371,0.313,Finish.limestone)
        // A flush skylight runs down the roof axis behind the parapet.
        block(0,-9.123,19.053,5.836,17.92,0.346,Finish.charcoal,top:Finish.skylight)
        tier=1
        for i in -5...5 {
            block(0,-9.123+Float(i)*1.757,19.128,5.877,0.072,0.118,Finish.steel)
        }
        for i in -5...5 {
            block(Float(i)*2.181,4.039,18.593,0.021,0.031,3.051,0x5b5a54)
        }
        block(0,4.036,17.041,23.076,0.033,0.027,0x5f605b)
        tier=0
        for s:Float in [-1,1] {
            // Full-depth corner piers carry the suspended lintel. A narrow
            // shadow joint separates the jamb from the outer return.
            let x=s*9.316
            block(x,1.355,15.521,4.328,5.348,13.501,Finish.limestone)
            block(s*6.776,1.18,15.543,0.752,4.867,13.514,Finish.charcoal)
            block(s*6.093,0.863,15.537,0.621,4.21,13.507,bronze)
            block(s*5.366,0.134,6.084,0.94,2.77,4.048,Finish.slate)
            block(s*4.727,-0.124,6.091,0.404,2.199,4.061,bronze)
            block(s*2.265,-1.126,5.967,4.537,0.214,3.928,Finish.lobby)
            for i in 0...3 {
                let dx=s*(0.053+Float(i)*1.489)
                block(dx,-0.976,5.979,0.087,0.117,3.941,bronze)
            }
            block(s*2.265,-0.967,5.31,4.513,0.109,0.124,bronze)
            for j:Float in [-1,1] {
                block(s*2.981+0.132*j,-0.862,3.819,0.044,0.104,1.103,Finish.steel)
            }
            tier=1
            for i in 1..<10 {
                let y=2.039+Float(i)*1.351
                block(x,4.035,y,4.32,0.023,0.023,0x62635f)
                block(s*11.487,1.355,y,0.023,5.336,0.023,0x62635f)
                block(s*7.145,3.813,y,0.021,0.423,0.023,0x62635f)
            }
            block(x,4.035,15.511,0.022,0.023,13.47,0x62635f)
            for i in 0..<6 {
                let px=s*(5.866+Float(i)*0.209)
                let z:Float=i<3 ? 3.027:3.668
                block(px,z,15.492,0.084,0.166,13.402,0x302c29)
            }
            block(s*5.755,2.588,15.011,0.042,0.045,12.463,Finish.beacon)
            block(s*4.435,1.519,13.156,0.026,0.034,5.613,bronze)
            for y:Float in [3.411,11.528,14.986] {glow(s*5.683,2.442,y)}
            tier=0
        }
        block(0,0.157,6.132,10.114,2.852,0.242,bronze,top:Finish.slate,soffit:true)
        block(0,1.329,15.533,14.295,5.133,0.191,Finish.charcoal,soffit:true)
        tier=1
        for i in 0..<12 {
            let z=1.601+Float(i)*0.204
            block(0,z,15.357,11.547,0.109,0.11,bronze,soffit:true)
        }
        for z:Float in [1.779,3.633] {
            block(0,z,15.267,11.144,0.059,0.057,Finish.beacon,soffit:true)
        }
        for i in -14...14 {
            block(Float(i)*0.31,0.214,5.897,0.083,2.469,0.114,bronze,soffit:true)
        }
        for z:Float in [-0.533,1.176] {
            block(0,z,5.84,8.723,0.056,0.048,Finish.beacon,soffit:true)
        }
        glow(0,1.337,5.747)
        tier=0
    }

    private mutating func remembranceWing(_ side:Float) {
        let x=19.366*side
        let metal=0x423d36
        block(x,-11.321,10.232,15.894,18.871,8.208,Finish.charcoal)
        block(x,-1.776,10.288,15.497,0.243,8.121,Finish.reflective)
        block(x,-10.228,13.176,16.075,21.566,3.088,Finish.pale,top:Finish.roof,soffit:true)
        block(x,-10.228,13.227,16.178,21.667,0.124,Finish.steel,top:Finish.slate)
        screen(x,-10.228,13.223,16.054,21.526,0.317,Finish.pale)
        // Broad stone returns protect the ends of the bronze screens.
        block(side*26.453,-10.211,10.123,1.887,21.509,8.103,Finish.pale)
        block(side*12.267,-0.667,10.127,1.562,2.413,8.098,Finish.pale)
        block(side*19.279,-0.736,2.517,12.561,2.167,0.476,Finish.charcoal)
        block(side*19.279,-0.677,9.997,12.531,2.068,0.216,metal,soffit:true)
        for i in 0..<23 {
            let px=side*(13.214+Float(i)*0.551)
            block(px,-0.969,9.821,0.127,1.034,7.364,metal)
            tier=1
            block(px,-0.446,9.82,0.069,0.036,7.316,0x806d53)
            if i%5==1 {
                block(px,-0.21,9.781,0.061,0.109,0.051,Finish.beacon,soffit:true)
                glow(px,-0.103,9.614)
            }
            tier=0
        }
        tier=1
        for i in 0...7 {
            let px=side*(11.553+Float(i)*2.253)
            block(px,0.559,13.138,0.019,0.022,3.034,0x585957)
        }
        for i in 1...8 {
            let y=2.041+Float(i)*1.334
            block(27.402*side,-10.216,y,0.022,21.502,0.022,0x575954)
            if i<7 {block(side*26.453,0.551,y,1.849,0.022,0.022,0x575954)}
        }
        for i in 1...9 {
            let z=0.514-Float(i)*2.133
            block(side*27.401,z,13.137,0.021,0.022,11.087,0x575954)
        }
        block(x,0.558,11.639,16.039,0.021,0.024,0x575954)
        block(side*19.279,0.095,9.948,12.376,0.067,0.034,Finish.beacon,soffit:true)
        for i in 0..<5 {
            let z = -17.611+Float(i)*3.716
            block(x,z,13.59,11.757,1.606,0.369,Finish.steel,top:Finish.skylight)
            for j in -3...3 {block(x+Float(j)*1.666,z,13.652,0.065,1.728,0.099,metal)}
        }
        tier=0
    }

    private mutating func memorialGrounds() {
        for side:Float in [-1,1] {
            let x=side*18.788
            slab(x,17.928,0.146,20.794,4.361,Finish.limestone)
            for offset:Float in [9.431,13.921,18.411,26.872] {
                let px=side*offset
                let z:Float=20.74
                let bed=Loop([px,z],[2.237,1.804],0.386,segments:2)
                volume(bed,0.117,0.457,Finish.slate,roof:Finish.planted)
                tier=1
                block(px,z,0.833,4.068,2.947,0.398,Finish.canopy)
                block(px,z,0.934,3.734,2.543,0.141,Finish.planted)
                // Keep the forecourt planting below the murals. White
                // flowers in the low hedge remain visible from the stairs.
                tier=2
                for j in 0..<15 {
                    let p=V3(px+Float(j%5-2)*0.704,0.966,z+Float(j/5-1)*0.709)
                    let u=V3(0.178,0,0),v=V3(0,0,0.178)
                    let top=p+V3(0,0.081,0)
                    tri(p-u-v,p+u-v,top,Finish.white)
                    tri(p+u-v,p+u+v,top,Finish.ceramic)
                    tri(p+u+v,p-u+v,top,Finish.white)
                    tri(p-u+v,p-u-v,top,Finish.ceramic)
                }
                tier=0
            }
            for i in 0...5 {
                hallCypress(side*29.393,Float(i)*5.017-18.498,6.17+Float(i%2))
            }
            tier=1
            for i in 0...4 {
                let z=11.638+Float(i)*3.236
                block(side*6.318,z,0.642,0.387,0.387,0.526,Finish.slate)
                block(side*6.318,z,0.833,0.336,0.336,0.204,Finish.beacon)
                block(side*6.318,z,0.937,0.466,0.466,0.126,Finish.charcoal)
                glow(side*6.318,z,0.807)
            }
            slab(side*5.982,18.486,0.154,0.094,16.871,Finish.brass)
            for i in 0..<11 {
                slab(side*3.116,10.782+Float(i)*1.473,0.149,6.046,0.028,0x9b988c)
            }
            tier=0
        }
    }

    private mutating func hallCypress(_ x:Float,_ z:Float,_ h:Float) {
        tier=1
        post(x,z,0.023,1.831,0.151,Finish.cedar,sides:5)
        for j in 0..<3 {
            let t=Float(j)
            let a=V3(x,0.881+t*h*0.232,z)
            let b=V3(x,0.856+h*(0.574+t*0.216),z)
            tube(a,b,1.084-t*0.186,0.123,0x2a5142,sides:8,cap:Finish.canopy)
        }
        tier=0
    }
}
